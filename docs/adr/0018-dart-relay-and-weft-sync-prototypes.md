# ADR-0018: Dart relay and weft_sync prototypes

- Status: accepted (outcome appended 2026-12-20)
- Date: 2026-12-16
- Deciders: Fady Philip

## Context

PRD §08/§11 specify a Go relay (`relay/`, Postgres, opaque store-and-forward)
and PRD §10 a batched sync protocol. Neither exists yet (#3/#4 open). To prove
the end-to-end seam early — two clients converging through a relay — a
throwaway Dart relay and a small `weft_sync` package were built ahead of the
Go relay, and used to validate the editor UI (diff, caret guard, live status)
on a laptop + phone over LAN.

## Decision

Accept `apps/relay/` (in-memory Dart WebSocket relay) and
`packages/weft_sync/` (single-op frames, `hello {cursor}`, in-memory pending
queue) as **prototypes only**. They prove convergence and the UI seam; they do
not satisfy M0 exit criteria. The Go relay (#3/#4) and the PRD §10 protocol
(batched ops, `ack`, persisted cursor, room-code hashing) replace both.

## Alternatives considered

- Skip straight to Go relay — rejected for now: the diff/caret/UI risk was
  cheaper to retire against a relay that already worked.
- Keep the Dart relay long-term — rejected: contradicts PRD §11 (Go, Postgres
  durability, dedup/seq under lock) and the M0 exit criteria.

## Consequences

- `just drift`/`architecture` pass with `weft_sync` declared in STACK.md, but
  the prototype wire format is not the §10 protocol — do not build on it.
- Relay restart loses the whole op log (in-memory). Acceptable for a LAN
  prototype; unacceptable for the live relay.
- We owe: Go relay (#3/#4), protocol swap in the app (#6), then deletion of
  `apps/relay/`.

## Evidence

- `apps/relay/bin/demo.dart` — two `SyncClient`s converge through the relay.
- App verified laptop↔phone over LAN (diff, remote refresh, offline queue).
- `just ci` green on this branch (core 97 tests, app 19 tests at time of writing).

## Outcome (#6, 2026-12-20)

Owed items discharged: Go relay shipped (#3/#4, PRD §10 wire shapes in
`relay/ws.go`); `weft_sync` rewritten as `SyncService` implementing §10
(hello/backlog/ack/cursor, room codes, OFFLINE→SYNCING→SYNCED gate,
backoff); `apps/relay` prototype deleted. Status: accepted.
