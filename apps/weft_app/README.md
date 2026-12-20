# weft_app

Flutter client for Weft: document list + editor over `weft_core`, syncing
through the Go relay via `weft_sync` (issues #5/#6). No merge logic in the
app — all of that lives in `weft_core`. Persistence arrives in M2.

## Run it

Prerequisite: the Go relay on port 8080 (local staging compose):

```bash
just up   # relay :8080 + Postgres :5433 (Docker Compose)
```

Laptop client (Linux desktop):

```bash
cd apps/weft_app
flutter run -d linux \
  --dart-define=REPLICA_ID=laptop \
  --dart-define=RELAY_URL=ws://localhost:8080/ws
```

Create a document, read its 8-char room code from the editor badge row,
then on the second device tap the key icon (Join with room code) and enter
it. Both docs converge live; the badge walks OFFLINE → SYNCING → SYNCED.

Phone client (same Wi-Fi as the laptop; USB cable is only for install):

```bash
flutter build apk --debug \
  --dart-define=REPLICA_ID=phoneA \
  --dart-define=RELAY_URL=ws://<laptop-LAN-IP>:8080/ws
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

Rules that bite:

- `REPLICA_ID` **must differ per device** — same ID corrupts NodeID counters.
- Android emulator: use `ws://10.0.2.2:8080/ws`, not `localhost`.
- Android floors: API 26+, AGP ≥ 8.12.1, Gradle ≥ 8.13, Java 17.
- Cleartext `ws://` is allowed by a **dev-only** network security config —
  remove/tighten before any release build.

## Structure

| File | Role |
|---|---|
| `lib/main.dart` | Wiring: `DocListCubit` (`REPLICA_ID`/`RELAY_URL` defines) |
| `lib/docs/doc_list_cubit.dart` | In-memory registry: create/rename/delete/open/join, owns per-doc editor + sync service |
| `lib/docs/doc_list_screen.dart` | List, join-by-code dialog, editor navigation |
| `lib/editor/editor_screen.dart` | One `TextField`, sync badge (icon + label), room code, reconnect/fix-code |
| `lib/editor/editor_cubit.dart` | User text → rune diff → ops (forwarded to sync sink); remote bell → compare `render()` → emit; mirrors sync status |
| `lib/editor/text_diff.dart` | Pure diff by Unicode code points (prefix/suffix; deletes descending, inserts ascending) |
| `lib/editor/editor_state.dart` | Immutable `{text, syncStatus, pendingCount, syncErrorCode}` |

## Tests

```bash
just test-app   # rune diff, editor/registry cubits, sync service vs fake §10 relay
just test-sync  # package suite incl. real-relay integration (needs WEFT_RELAY_URL)
```

## Known gaps

- No persistence: closing the app loses doc/cursor/queue; reopening replays
  the relay's full backlog from seq 0 (join by room code again).
- Sync is foreground-only (no background sync by design).
- QR pairing arrives in M2 (ADR-0005); typed code entry is the join path.
