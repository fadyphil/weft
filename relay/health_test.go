package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestHealthReturnsStatusVersionUptime(t *testing.T) {
	previous := version
	version = "9.9.9-test"
	defer func() { version = previous }()

	server := httptest.NewServer(newRelayServer(defaultConfig(), nil).routes())
	defer server.Close()

	resp, err := http.Get(server.URL + "/health") //nolint:bodyclose // closed below
	require.NoError(t, err)
	defer func() { _ = resp.Body.Close() }()

	assert.Equal(t, http.StatusOK, resp.StatusCode)
	assert.Equal(t, "application/json", resp.Header.Get("Content-Type"))

	var body healthResponse
	require.NoError(t, json.NewDecoder(resp.Body).Decode(&body))
	assert.Equal(t, "ok", body.Status)
	assert.Equal(t, "9.9.9-test", body.Version)
	assert.GreaterOrEqual(t, body.Uptime, int64(0))
}

func TestHealthRejectsNonGet(t *testing.T) {
	server := httptest.NewServer(newRelayServer(defaultConfig(), nil).routes())
	defer server.Close()

	resp, err := http.Post(server.URL+"/health", "application/json", nil) //nolint:bodyclose
	require.NoError(t, err)
	defer func() { _ = resp.Body.Close() }()

	assert.Equal(t, http.StatusMethodNotAllowed, resp.StatusCode)
}
