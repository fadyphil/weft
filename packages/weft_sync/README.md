# weft_sync

Prototype WebSocket sync client binding a `FugueDoc` to a relay. **Prototype
only** — see `docs/adr/0018-dart-relay-and-weft-sync-prototypes.md`. The real
protocol (PRD §10) arrives with the Go relay (#4/#6); this wire format will be
replaced, not extended.

## API

```dart
enum SyncStatus { disconnected, connecting, connected }

final client = SyncClient(
  doc: FugueDoc('phoneA'),          // replica ID must differ per device
  url: 'ws://192.168.1.12:8080',
  onChanged: () { /* remote merge happened: re-read client.render() */ },
  onStatusChanged: (s) { /* live socket state */ },
);

await client.connect();             // hello {cursor} → backlog replay
client.insert(index, 'a');          // local op; queued if offline
client.delete(index);
client.render();                    // doc.render()
await client.close();               // doc, cursor, and queue survive for reconnect
```

## Behavior

- **Cursor**: in-memory `seq + 1` of last merged frame; sent as `hello.cursor`
  on (re)connect. Relay replies with every logged op from that cursor.
- **Offline queue**: ops created while disconnected sit in `_pending` and
  flush after `hello` on reconnect — they are never dropped by `send()`.
- **Echo**: the prototype relay broadcasts to the sender too; `FugueDoc`
  dedups by `opId`, and `onChanged` fires after every successful merge
  (compare `render()` in the UI to ignore no-op echoes).
- **Status**: `onStatusChanged` fires on socket up/down/close.
- **Persistence**: none yet. Closing the app loses doc, cursor, and queue
  (then reconnect replays the full relay log from cursor 0).

## Wire format (prototype, as implemented)

| Direction | Frame |
|---|---|
| client → relay | `{"type":"hello","cursor":N}` |
| client → relay | `{"type":"op", ...op}` (single ops, schema v2) |
| relay → client | `{"seq":N,"op":{...}}` (backlog or live) |

Transport is currently `dart:io` `WebSocket` (works on Android/desktop, not
web); `web_socket_channel` is already declared in `pubspec.yaml` for the swap.

## Try it

```bash
cd apps/relay && dart run bin/relay.dart   # prototype relay on :8080
cd apps/relay && dart run bin/demo.dart    # two clients converge, 4 phases, PASS
```
