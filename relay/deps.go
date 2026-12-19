package main

// Blank imports pinning the remaining STACK.md relay modules ahead of #4
// (ops protocol). The drift gate compares go.mod's direct requirements
// against the STACK relay block exactly, and #3 must not build WebSocket
// transport yet. Each import becomes a real use in #4.
import (
	_ "github.com/coder/websocket"
	_ "github.com/prometheus/client_golang/prometheus"
	_ "golang.org/x/sync/errgroup"
	_ "golang.org/x/time/rate"
)
