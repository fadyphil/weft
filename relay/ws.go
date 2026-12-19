package main

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"time"

	"github.com/coder/websocket"
	"github.com/google/uuid"
	"golang.org/x/time/rate"
)

type envelope struct {
	Type     string            `json:"type"`
	DocID    string            `json:"docId"`
	DeviceID string            `json:"deviceId"`
	RoomCode string            `json:"roomCode"`
	LastSeq  *int64            `json:"lastSeq"`
	Ops      []json.RawMessage `json:"ops"`
}

type wireOp struct {
	Seq int64           `json:"seq"`
	Op  json.RawMessage `json:"op"`
}

type opsMessage struct {
	Type   string   `json:"type"`
	SeqMax int64    `json:"seqMax"`
	Ops    []wireOp `json:"ops"`
}

type ackMessage struct {
	Type   string   `json:"type"`
	OpIDs  []string `json:"opIds"`
	SeqMax int64    `json:"seqMax"`
}

type errorMessage struct {
	Type    string `json:"type"`
	Code    string `json:"code"`
	Message string `json:"message"`
}

func (s *relayServer) handleWS(w http.ResponseWriter, r *http.Request) {
	ws, err := websocket.Accept(w, r, &websocket.AcceptOptions{
		OriginPatterns: []string{"*"},
	})
	if err != nil {
		return
	}
	defer func() { _ = ws.CloseNow() }()
	ws.SetReadLimit(s.cfg.maxFrameBytes)

	ctx := r.Context()
	c := &conn{ws: ws, met: s.met}
	limiter := rate.NewLimiter(rate.Limit(s.cfg.batchRatePerSec), s.cfg.batchBurst)

	var docID uuid.UUID
	var docIDStr string
	helloDone := false
	defer func() {
		if helloDone {
			s.hub.unregister(c, docIDStr)
		}
	}()

	for {
		_, data, err := ws.Read(ctx)
		if err != nil {
			return
		}
		if int64(len(data)) > s.cfg.maxFrameBytes {
			s.sendError(c, ctx, "too_large", "frame exceeds maximum size")
			return
		}

		var env envelope
		if err := json.Unmarshal(data, &env); err != nil {
			s.sendError(c, ctx, "bad_schema", "message is not valid JSON")
			continue
		}

		switch env.Type {
		case "hello":
			if helloDone {
				s.sendError(c, ctx, "bad_schema", "hello already completed")
				continue
			}
			id, code, ok := s.handleHello(c, ctx, env)
			if !ok {
				s.sendError(c, ctx, code, "hello rejected")
				return
			}
			docID, docIDStr, helloDone = id, id.String(), true
			c.deviceID = env.DeviceID
		case "ops":
			if !helloDone {
				s.sendError(c, ctx, "bad_schema", "ops before hello")
				continue
			}
			if !limiter.Allow() {
				s.sendError(c, ctx, "rate_limited", "ops batch rate exceeded")
				continue
			}
			s.handleOps(c, ctx, docID, docIDStr, env)
		case "cursor":
			if !helloDone {
				s.sendError(c, ctx, "bad_schema", "cursor before hello")
				continue
			}
			s.handleCursor(c, ctx, docID, env)
		case "ping":
			c.write(ctx, marshalMessage(map[string]string{"type": "pong"}))
		default:
			s.sendError(c, ctx, "bad_schema", "unknown message type")
		}
	}
}

// handleHello verifies/creates the document, registers the connection,
// and streams the backlog after lastSeq in bounded batches. The returned
// code is a protocol error code when ok is false.
func (s *relayServer) handleHello(c *conn, ctx context.Context, env envelope) (uuid.UUID, string, bool) {
	docID, err := uuid.Parse(env.DocID)
	if err != nil || env.DeviceID == "" || env.LastSeq == nil || *env.LastSeq < 0 {
		return uuid.Nil, "bad_schema", false
	}
	if err := s.store.ensureDocument(ctx, docID, env.RoomCode); err != nil {
		if errors.Is(err, errBadCode) {
			return uuid.Nil, "bad_code", false
		}
		slog.Error("ensure document failed", "error", err)
		return uuid.Nil, "bad_schema", false
	}

	// Register before the backlog query: live broadcasts queue behind it.
	s.hub.register(c, docID.String())

	backlog, err := s.store.backlog(ctx, docID, *env.LastSeq)
	if err != nil {
		slog.Error("backlog query failed", "error", err)
		s.hub.unregister(c, docID.String())
		return uuid.Nil, "bad_schema", false
	}
	s.sendBacklog(c, ctx, backlog)
	c.setReady(ctx)
	return docID, "", true
}

func (s *relayServer) sendBacklog(c *conn, ctx context.Context, backlog []storedOp) {
	var batch []wireOp
	batchBytes := 0
	flush := func() {
		if len(batch) == 0 {
			return
		}
		msg := opsMessage{Type: "ops", SeqMax: batch[len(batch)-1].Seq, Ops: batch}
		c.write(ctx, marshalMessage(msg))
		s.met.opsOut.Add(float64(len(batch)))
		batch = nil
		batchBytes = 0
	}
	for _, op := range backlog {
		size := len(op.payload) + 48
		if len(batch) > 0 && (len(batch) >= s.cfg.maxBatchOps || batchBytes+size > backlogBatchBytes) {
			flush()
		}
		batch = append(batch, wireOp{Seq: op.seq, Op: op.payload})
		batchBytes += size
	}
	flush()
}

func (s *relayServer) handleOps(c *conn, ctx context.Context, docID uuid.UUID, docIDStr string, env envelope) {
	if len(env.Ops) == 0 {
		s.sendError(c, ctx, "bad_schema", "ops batch is empty")
		return
	}
	if len(env.Ops) > s.cfg.maxBatchOps {
		s.sendError(c, ctx, "too_large", "ops batch exceeds maximum op count")
		return
	}
	totalBytes := 0
	for _, payload := range env.Ops {
		totalBytes += len(payload)
		if _, err := extractOpID(payload); err != nil {
			s.sendError(c, ctx, "bad_schema", "every op needs a string opId")
			return
		}
	}
	if totalBytes > backlogBatchBytes {
		s.sendError(c, ctx, "too_large", "ops batch exceeds maximum byte size")
		return
	}

	s.met.opsIn.Add(float64(len(env.Ops)))
	started := time.Now()
	results, err := s.store.insertOps(ctx, docID, env.Ops)
	if err != nil {
		if errors.Is(err, errBadSchema) {
			s.sendError(c, ctx, "bad_schema", "opId belongs to another document")
			return
		}
		slog.Error("insert ops failed", "error", err)
		s.sendError(c, ctx, "bad_schema", "ops could not be stored")
		return
	}

	var stored []wireOp
	opIDs := make([]string, 0, len(results))
	var seqMax int64
	for _, result := range results {
		opIDs = append(opIDs, result.opID)
		if result.seq > seqMax {
			seqMax = result.seq
		}
		if result.stored {
			stored = append(stored, wireOp{Seq: result.seq, Op: result.payload})
		}
	}
	s.met.dedupHits.Add(float64(len(results) - len(stored)))

	if len(stored) > 0 {
		msg := opsMessage{Type: "ops", SeqMax: stored[len(stored)-1].Seq, Ops: stored}
		recipients := s.hub.broadcast(ctx, docIDStr, c, marshalMessage(msg))
		s.met.opsOut.Add(float64(recipients * len(stored)))
		s.met.forwardLatency.Observe(time.Since(started).Seconds())
	}

	c.write(ctx, marshalMessage(ackMessage{Type: "ack", OpIDs: opIDs, SeqMax: seqMax}))
}

func (s *relayServer) handleCursor(c *conn, ctx context.Context, docID uuid.UUID, env envelope) {
	if env.LastSeq == nil || *env.LastSeq < 0 {
		s.sendError(c, ctx, "bad_schema", "cursor needs a non-negative lastSeq")
		return
	}
	if err := s.store.upsertCursor(ctx, docID, c.deviceID, *env.LastSeq); err != nil {
		slog.Error("cursor upsert failed", "error", err)
		s.sendError(c, ctx, "bad_schema", "cursor could not be stored")
	}
}

func (s *relayServer) sendError(c *conn, ctx context.Context, code, message string) {
	c.write(ctx, marshalMessage(errorMessage{Type: "error", Code: code, Message: message}))
}
