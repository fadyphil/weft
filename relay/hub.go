package main

import (
	"context"
	"encoding/json"
	"sync"
	"time"

	"github.com/coder/websocket"
)

// conn is one device's socket plus its delivery state. Until the hello
// backlog has been sent (ready), live broadcasts queue in order so a
// connecting device never sees newer seqs before its backlog.
type conn struct {
	ws       *websocket.Conn
	deviceID string
	met      *metrics

	sendMu sync.Mutex
	mu     sync.Mutex
	ready  bool
	queue  [][]byte
}

func (c *conn) deliver(ctx context.Context, payload []byte) {
	c.mu.Lock()
	if !c.ready {
		c.queue = append(c.queue, payload)
		c.mu.Unlock()
		return
	}
	c.mu.Unlock()
	c.write(ctx, payload)
}

func (c *conn) setReady(ctx context.Context) {
	c.mu.Lock()
	c.ready = true
	pending := c.queue
	c.queue = nil
	c.mu.Unlock()
	for _, payload := range pending {
		c.write(ctx, payload)
	}
}

func (c *conn) write(ctx context.Context, payload []byte) {
	c.sendMu.Lock()
	defer c.sendMu.Unlock()
	writeCtx, cancel := context.WithTimeout(ctx, 10*time.Second)
	defer cancel()
	if err := c.ws.Write(writeCtx, websocket.MessageText, payload); err != nil {
		_ = c.ws.CloseNow()
	}
}

// hub tracks live connections by document.
type hub struct {
	mu    sync.Mutex
	conns map[string]map[*conn]struct{}
	met   *metrics
}

func newHub(m *metrics) *hub {
	return &hub{conns: make(map[string]map[*conn]struct{}), met: m}
}

func (h *hub) register(c *conn, docID string) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.conns[docID] == nil {
		h.conns[docID] = make(map[*conn]struct{})
	}
	h.conns[docID][c] = struct{}{}
	h.met.connectedDevices.Inc()
}

func (h *hub) unregister(c *conn, docID string) {
	h.mu.Lock()
	defer h.mu.Unlock()
	set, ok := h.conns[docID]
	if !ok {
		return
	}
	if _, present := set[c]; present {
		delete(set, c)
		h.met.connectedDevices.Dec()
	}
	if len(set) == 0 {
		delete(h.conns, docID)
	}
}

// broadcast delivers payload to every connection of the document except
// the sender, returning the recipient count.
func (h *hub) broadcast(ctx context.Context, docID string, from *conn, payload []byte) int {
	h.mu.Lock()
	targets := make([]*conn, 0, len(h.conns[docID]))
	for c := range h.conns[docID] {
		if c != from {
			targets = append(targets, c)
		}
	}
	h.mu.Unlock()
	for _, c := range targets {
		c.deliver(ctx, payload)
	}
	return len(targets)
}

func marshalMessage(v any) []byte {
	data, _ := json.Marshal(v)
	return data
}
