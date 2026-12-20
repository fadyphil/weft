# weft_sync

Sync client for the PRD §10 protocol: binds a `FugueDoc` to a relay hub
(the Go relay in `relay/`), owning the socket, offline queue, delivery
cursor, and reconnect backoff. Replaced the pre-#6 prototype client
(ADR-0018); the wire format is the shipped §10 one — see `relay/ws.go`.

## API

```dart
enum SyncStatus { offline, syncing, synced }

final service = SyncService(
  doc: FugueDoc('phoneA'),              // replica ID must differ per device
  url: 'ws://192.168.1.12:8080/ws',
  docId: '<uuid>',                      // new docs: generate + send code in hello
  deviceId: 'phoneA',
  roomCode: 'ABCD239X',                 // 8-char Crockford, see below
  onChanged: () { /* remote merge happened: re-read doc.render() */ },
  onStateChanged: (status, pending) { /* badge + pending count */ },
  onError: (code) { /* 'bad_code' etc: offer retry with a fixed code */ },
);

service.start();                        // hello → backlog → pending flush
service.send(op);                       // queue a locally minted op
service.updateRoomCode('WXYZ1234');     // fix a bad_code, reconnects
service.reconnect();                    // manual retry, resets backoff
await service.close();                  // terminal: no more reconnects
```

Room codes: `generateRoomCode()`, `normalizeRoomCode()`,
`isValidRoomCode()` (8 chars, Crockford base32). Joining an existing
doc: `resolveDocIdByRoomCode(relayUrl: …, roomCode: …)` →
`GET /join/{roomCode}`; throws `RoomCodeRejectedException` on 404.

## Behavior

- **Status**: `offline → syncing → synced`. `synced` only after hello
  backlog drained (first `pong` — ordered frames), pending ops acked,
  and cursor reported. Socket-open alone is never `synced`.
- **Cursor**: highest relay `seq` received as a wire op; sent as
  `hello.lastSeq` on (re)connect and reported back via `cursor` after
  each merged batch. Own ops are not cursor-advanced by their ack, so
  they may be replayed once after a reconnect — core dedups by `opId`.
- **Offline queue**: ops created while disconnected (or sent but
  unacked when the socket drops) are held and flushed after `hello`;
  the relay dedups resends by `opId`, so requeueing is safe.
- **Reconnect**: automatic, exponential backoff 1s → 15s cap, jittered.
  `bad_code` is terminal (no retry loop) until `updateRoomCode()`.
- **Persistence**: none yet (M2). Cursor starts at 0 each app launch;
  `initialLastSeq` is the seam persistence will plug into.

## Wire format (PRD §10, as shipped in `relay/ws.go`)

| Direction | Frame |
|---|---|
| client → relay | `{"type":"hello","docId","deviceId","roomCode","lastSeq"}` |
| client → relay | `{"type":"ops","ops":[{...op}]}` (≤256 ops / ≤256 KB) |
| client → relay | `{"type":"cursor","lastSeq":N}`, `{"type":"ping"}` |
| relay → client | `{"type":"ops","seqMax":N,"ops":[{"seq":N,"op":{...}}]}` |
| relay → client | `{"type":"ack","opIds":[...],"seqMax":N}` |
| relay → client | `{"type":"error","code","message"}`, `{"type":"pong"}` |

Transport is `dart:io` `WebSocket` (Android/desktop, not web).

## Try it

```bash
just up                                                    # Go relay + Postgres on :8080
cd packages/weft_sync && dart run tool/demo.dart           # two devices converge, PASS
WEFT_RELAY_URL=ws://localhost:8080/ws just test-sync       # real-relay integration test
```
