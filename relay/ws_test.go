package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/sync/errgroup"
)

type wsEnv struct {
	db       *sql.DB
	server   *httptest.Server
	docID    uuid.UUID
	roomCode string
}

func setupWS(t *testing.T, mutate func(*config)) *wsEnv {
	t.Helper()
	databaseURL := os.Getenv("TEST_DATABASE_URL")
	if databaseURL == "" {
		databaseURL = os.Getenv("DATABASE_URL")
	}
	if databaseURL == "" {
		t.Skip("TEST_DATABASE_URL and DATABASE_URL unset — no database for protocol tests")
	}
	ctx := context.Background()
	db, err := openDB(ctx, databaseURL)
	require.NoError(t, err)
	require.NoError(t, migrate(ctx, db))

	cfg := defaultConfig()
	if mutate != nil {
		mutate(&cfg)
	}
	srv := httptest.NewServer(newRelayServer(cfg, db).routes())
	env := &wsEnv{
		db:       db,
		server:   srv,
		docID:    uuid.New(),
		roomCode: "CODE-" + uuid.NewString()[:8],
	}
	t.Cleanup(func() {
		srv.Close()
		_, _ = db.ExecContext(ctx, `DELETE FROM documents WHERE doc_id = $1`, env.docID)
		_ = db.Close()
	})
	return env
}

func (e *wsEnv) dial(t *testing.T) *websocket.Conn {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	url := "ws" + strings.TrimPrefix(e.server.URL, "http") + "/ws"
	conn, resp, err := websocket.Dial(ctx, url, nil)
	if resp != nil && resp.Body != nil {
		_ = resp.Body.Close()
	}
	require.NoError(t, err)
	t.Cleanup(func() { _ = conn.Close(websocket.StatusNormalClosure, "") })
	return conn
}

func (e *wsEnv) hello(t *testing.T, conn *websocket.Conn, deviceID string, lastSeq int64) {
	t.Helper()
	writeWS(t, conn, map[string]any{
		"type": "hello", "docId": e.docID.String(), "deviceId": deviceID,
		"roomCode": e.roomCode, "lastSeq": lastSeq,
	})
}

func writeWS(t *testing.T, conn *websocket.Conn, value any) {
	t.Helper()
	data, err := json.Marshal(value)
	require.NoError(t, err)
	writeWSRaw(t, conn, data)
}

func writeWSRaw(t *testing.T, conn *websocket.Conn, data []byte) {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	require.NoError(t, conn.Write(ctx, websocket.MessageText, data))
}

func readWS(t *testing.T, conn *websocket.Conn) map[string]any {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_, data, err := conn.Read(ctx)
	require.NoError(t, err)
	var msg map[string]any
	require.NoError(t, json.Unmarshal(data, &msg))
	return msg
}

func opsItems(t *testing.T, msg map[string]any) []map[string]any {
	t.Helper()
	require.Equal(t, "ops", msg["type"])
	raw, ok := msg["ops"].([]any)
	require.True(t, ok, "ops is not a list")
	items := make([]map[string]any, 0, len(raw))
	for _, entry := range raw {
		item, ok := entry.(map[string]any)
		require.True(t, ok)
		items = append(items, item)
	}
	return items
}

func opItemSeqs(items []map[string]any) []int64 {
	seqs := make([]int64, 0, len(items))
	for _, item := range items {
		seq, _ := item["seq"].(float64)
		seqs = append(seqs, int64(seq))
	}
	return seqs
}

func makeOp(id string) map[string]any {
	return map[string]any{
		"opId":  id,
		"kind":  "ins",
		"value": "x",
		"blob":  "opaque-" + id,
	}
}

func (e *wsEnv) sendOpsAndAck(t *testing.T, conn *websocket.Conn, ops []map[string]any) map[string]any {
	t.Helper()
	writeWS(t, conn, map[string]any{"type": "ops", "ops": ops})
	ack := readWS(t, conn)
	require.Equal(t, "ack", ack["type"], "expected ack, got %v", ack)
	return ack
}

func TestLiveForwardDedupAckAndMetrics(t *testing.T) {
	env := setupWS(t, nil)
	op1 := makeOp("op1-" + env.docID.String())
	op2 := makeOp("op2-" + env.docID.String())

	a := env.dial(t)
	env.hello(t, a, "device-a", 0)

	ack := env.sendOpsAndAck(t, a, []map[string]any{op1})
	assert.Equal(t, float64(1), ack["seqMax"])
	assert.Equal(t, []any{op1["opId"]}, ack["opIds"])

	// Duplicate delivery: same opId, original seq, still one row.
	ack = env.sendOpsAndAck(t, a, []map[string]any{op1})
	assert.Equal(t, float64(1), ack["seqMax"])

	ctx := context.Background()
	var count int
	var payloadText string
	err := env.db.QueryRowContext(ctx,
		`SELECT count(*), max(payload::text) FROM ops WHERE op_id = $1`, op1["opId"],
	).Scan(&count, &payloadText)
	require.NoError(t, err)
	assert.Equal(t, 1, count)
	assert.Contains(t, payloadText, "opaque-")

	b := env.dial(t)
	env.hello(t, b, "device-b", 0)
	backlog := readWS(t, b)
	assert.Equal(t, []int64{1}, opItemSeqs(opsItems(t, backlog)))

	ack = env.sendOpsAndAck(t, b, []map[string]any{op2})
	assert.Equal(t, float64(2), ack["seqMax"])

	live := readWS(t, a)
	assert.Equal(t, []int64{2}, opItemSeqs(opsItems(t, live)))

	// Metrics: names exist and the dedup counter moved exactly once.
	assert.Eventually(t, func() bool {
		resp, err := http.Get(env.server.URL + "/metrics") //nolint:bodyclose
		if err != nil {
			return false
		}
		defer func() { _ = resp.Body.Close() }()
		body, err := io.ReadAll(resp.Body)
		if err != nil {
			return false
		}
		text := string(body)
		return strings.Contains(text, "weft_dedup_hits_total 1") &&
			strings.Contains(text, "weft_ops_in_total 3") &&
			strings.Contains(text, "weft_ops_out_total 2") &&
			strings.Contains(text, "weft_connected_devices 2")
	}, 3*time.Second, 50*time.Millisecond)
}

func TestBacklogAfterSeqAndCursorUpsert(t *testing.T) {
	env := setupWS(t, nil)
	a := env.dial(t)
	env.hello(t, a, "device-a", 0)
	for i := 1; i <= 3; i++ {
		op := makeOp(fmt.Sprintf("op%d-%s", i, env.docID.String()))
		ack := env.sendOpsAndAck(t, a, []map[string]any{op})
		assert.Equal(t, float64(i), ack["seqMax"])
	}

	writeWS(t, a, map[string]any{"type": "cursor", "lastSeq": 3})

	ctx := context.Background()
	// The cursor write is asynchronous from the client's point of view:
	// poll until the relay has upserted it.
	assert.Eventually(t, func() bool {
		var lastSeq int64
		err := env.db.QueryRowContext(ctx,
			`SELECT last_seq FROM cursors WHERE doc_id = $1 AND device_id = 'device-a'`, env.docID,
		).Scan(&lastSeq)
		return err == nil && lastSeq == 3
	}, 3*time.Second, 20*time.Millisecond)

	// "Restart": a brand-new server instance on the same database still
	// sees the cursor row, and a reconnecting device at lastSeq=1 gets
	// exactly seqs 2 and 3.
	env.server.Close()
	env.server = httptest.NewServer(newRelayServer(defaultConfig(), env.db).routes())
	t.Cleanup(env.server.Close)

	c := env.dial(t)
	env.hello(t, c, "device-c", 1)
	backlog := readWS(t, c)
	assert.Equal(t, float64(3), backlog["seqMax"])
	assert.Equal(t, []int64{2, 3}, opItemSeqs(opsItems(t, backlog)))
}

func TestJoinResolvesRoomCodeHash(t *testing.T) {
	env := setupWS(t, nil)
	a := env.dial(t)
	env.hello(t, a, "device-a", 0)
	sendAck := env.sendOpsAndAck(t, a, []map[string]any{makeOp("join-op-" + env.docID.String())})
	require.Equal(t, float64(1), sendAck["seqMax"])

	resp, err := http.Get(env.server.URL + "/join/" + env.roomCode) //nolint:bodyclose
	require.NoError(t, err)
	defer func() { _ = resp.Body.Close() }()
	require.Equal(t, http.StatusOK, resp.StatusCode)
	var body map[string]string
	require.NoError(t, json.NewDecoder(resp.Body).Decode(&body))
	assert.Equal(t, env.docID.String(), body["docId"])

	resp2, err := http.Get(env.server.URL + "/join/NO-SUCH-CODE") //nolint:bodyclose
	require.NoError(t, err)
	defer func() { _ = resp2.Body.Close() }()
	assert.Equal(t, http.StatusNotFound, resp2.StatusCode)

	ctx := context.Background()
	var storedHash string
	err = env.db.QueryRowContext(ctx,
		`SELECT room_code_hash FROM documents WHERE doc_id = $1`, env.docID,
	).Scan(&storedHash)
	require.NoError(t, err)
	assert.Equal(t, roomCodeHash(env.roomCode), storedHash)
	assert.NotEqual(t, env.roomCode, storedHash)
}

func TestProtocolErrors(t *testing.T) {
	env := setupWS(t, func(cfg *config) {
		cfg.maxBatchOps = 2
		cfg.batchRatePerSec = 0.1
		cfg.batchBurst = 2
	})
	a := env.dial(t)
	env.hello(t, a, "device-a", 0)

	writeWSRaw(t, a, []byte("not-json{{{"))
	msg := readWS(t, a)
	assert.Equal(t, "error", msg["type"])
	assert.Equal(t, "bad_schema", msg["code"])

	writeWS(t, a, map[string]any{"type": "ops", "ops": []map[string]any{
		makeOp("e1-" + env.docID.String()),
		makeOp("e2-" + env.docID.String()),
		makeOp("e3-" + env.docID.String()),
	}})
	msg = readWS(t, a)
	assert.Equal(t, "too_large", msg["code"])

	// Connection survives validation errors; a valid batch still acks.
	ack := env.sendOpsAndAck(t, a, []map[string]any{makeOp("e4-" + env.docID.String())})
	assert.Equal(t, float64(1), ack["seqMax"])

	// Burst exhausted (2 tokens: too_large batch + valid batch).
	writeWS(t, a, map[string]any{"type": "ops", "ops": []map[string]any{
		makeOp("e5-" + env.docID.String()),
	}})
	msg = readWS(t, a)
	assert.Equal(t, "rate_limited", msg["code"])
}

func TestConcurrentSeqAssignment(t *testing.T) {
	env := setupWS(t, nil)
	const clients = 8
	const perClient = 5

	conns := make([]*websocket.Conn, clients)
	for i := range conns {
		conns[i] = env.dial(t)
		env.hello(t, conns[i], fmt.Sprintf("device-%d", i), 0)
	}

	group, _ := errgroup.WithContext(context.Background())
	for i, conn := range conns {
		group.Go(func() error {
			ops := make([]map[string]any, perClient)
			for j := range ops {
				ops[j] = makeOp(fmt.Sprintf("c%d-op%d-%s", i, j, env.docID.String()))
			}
			data, err := json.Marshal(map[string]any{"type": "ops", "ops": ops})
			if err != nil {
				return err
			}
			ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
			defer cancel()
			if err := conn.Write(ctx, websocket.MessageText, data); err != nil {
				return err
			}
			// Live forwards from other clients interleave: read until ack.
			for {
				_, raw, err := conn.Read(ctx)
				if err != nil {
					return err
				}
				var msg map[string]any
				if err := json.Unmarshal(raw, &msg); err != nil {
					return err
				}
				if msg["type"] == "ack" {
					return nil
				}
			}
		})
	}
	require.NoError(t, group.Wait())

	ctx := context.Background()
	rows, err := env.db.QueryContext(ctx,
		`SELECT seq FROM ops WHERE doc_id = $1 ORDER BY seq ASC`, env.docID)
	require.NoError(t, err)
	defer func() { _ = rows.Close() }()
	var seqs []int64
	for rows.Next() {
		var seq int64
		require.NoError(t, rows.Scan(&seq))
		seqs = append(seqs, seq)
	}
	require.NoError(t, rows.Err())
	expected := make([]int64, clients*perClient)
	for i := range expected {
		expected[i] = int64(i + 1)
	}
	assert.Equal(t, expected, seqs)
}
