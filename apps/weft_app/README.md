# weft_app

Flutter client for Weft — currently a **bare editor**: one screen, thin Cubit,
no merge logic (all of that lives in `weft_core`). Document list, pairing, and
persistence are not built yet (issues #5/#6, M2).

## Run it

Prerequisite: a relay on port 8080 — today the Dart prototype:

```bash
cd apps/relay && dart run bin/relay.dart
```

Laptop client (Linux desktop):

```bash
cd apps/weft_app
flutter run -d linux \
  --dart-define=REPLICA_ID=laptop \
  --dart-define=RELAY_URL=ws://localhost:8080
```

Phone client (same Wi-Fi as the laptop; USB cable is only for install):

```bash
flutter build apk --debug \
  --dart-define=REPLICA_ID=phoneA \
  --dart-define=RELAY_URL=ws://<laptop-LAN-IP>:8080
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

Rules that bite:

- `REPLICA_ID` **must differ per device** — same ID corrupts NodeID counters.
- Android emulator: use `ws://10.0.2.2:8080`, not `localhost`.
- Android floors: API 26+, AGP ≥ 8.12.1, Gradle ≥ 8.13, Java 17.
- Cleartext `ws://` is allowed by a **dev-only** network security config —
  remove/tighten before any release build.

## Structure

| File | Role |
|---|---|
| `lib/main.dart` | Wiring: `FugueDoc` + `SyncClient` + `EditorCubit` (`REPLICA_ID`/`RELAY_URL` defines) |
| `lib/editor/editor_screen.dart` | One `TextField`, status line, Reconnect button; guard flag stops remote refresh echoing as a user edit |
| `lib/editor/editor_cubit.dart` | User text → rune diff → ops; remote bell → compare `render()` → emit |
| `lib/editor/text_diff.dart` | Pure diff by Unicode code points (prefix/suffix; deletes descending, inserts ascending) |
| `lib/editor/editor_state.dart` | Immutable `{text, isConnected}`; `isConnected` mirrors live socket state, never means SYNCED |

## Tests

```bash
just test-app   # diff round-trips (emoji, paste, replace) + cubit local/remote
```

## Known gaps

- No persistence: closing the app loses doc/cursor/queue; reopening replays
  the relay's full log from cursor 0.
- Offline typing works within a session (queue flushes on reconnect) but not
  across app restarts.
- Status shows `CONNECTED`/`OFFLINE` only — the `SYNCED` lifecycle (backlog +
  pending exchanged, cursor persisted) arrives with #6.
