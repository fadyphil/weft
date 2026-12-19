package main

import (
	"database/sql"
	"encoding/json"
	"net/http"
	"time"

	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/promhttp"
)

type relayServer struct {
	cfg      config
	store    *store // nil only in health-only unit tests
	hub      *hub
	met      *metrics
	registry *prometheus.Registry
	start    time.Time
}

func newRelayServer(cfg config, db *sql.DB) *relayServer {
	registry := prometheus.NewRegistry()
	m := newMetrics(registry)
	s := &relayServer{
		cfg:      cfg,
		hub:      newHub(m),
		met:      m,
		registry: registry,
		start:    time.Now(),
	}
	if db != nil {
		s.store = &store{db: db}
	}
	return s
}

func (s *relayServer) routes() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", s.handleHealth)
	mux.HandleFunc("GET /ws", s.handleWS)
	mux.HandleFunc("GET /join/{roomCode}", s.handleJoin)
	mux.Handle("GET /metrics", promhttp.HandlerFor(s.registry, promhttp.HandlerOpts{}))
	return mux
}

type healthResponse struct {
	Status  string `json:"status"`
	Version string `json:"version"`
	Uptime  int64  `json:"uptime"`
}

func (s *relayServer) handleHealth(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, healthResponse{
		Status:  "ok",
		Version: version,
		Uptime:  int64(time.Since(s.start).Seconds()),
	})
}

func (s *relayServer) handleJoin(w http.ResponseWriter, r *http.Request) {
	if s.store == nil {
		writeJSON(w, http.StatusInternalServerError, errorMessage{
			Type: "error", Code: "bad_schema", Message: "relay storage unavailable",
		})
		return
	}
	docID, found, err := s.store.documentByRoomCode(r.Context(), r.PathValue("roomCode"))
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, errorMessage{
			Type: "error", Code: "bad_schema", Message: "document lookup failed",
		})
		return
	}
	if !found {
		writeJSON(w, http.StatusNotFound, errorMessage{
			Type: "error", Code: "bad_code", Message: "unknown room code",
		})
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"docId": docID.String()})
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}
