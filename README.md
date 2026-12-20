# Weft

A collaborative plain-text editor where devices edit **offline** and always **converge** —
powered by a hand-built Tree-Fugue CRDT in pure Dart, a Flutter client, and a deliberately
dumb relay.

**Status: M0 walking skeleton, in progress.** Core engine + bare editor proven
end-to-end over a LAN prototype relay. The production Go relay, live deployment,
document list, and persistence are not built yet — see roadmap below.

The editor is the demo surface. The engine is the project.

## Components

| Component | State | README |
|---|---|---|
| `packages/weft_core` | Tree-Fugue kernel, ops, properties, goldens | [packages/weft_core/README.md](packages/weft_core/README.md) |
| `packages/weft_sync` | §10 sync client: hub state machine, offline queue, room codes | [packages/weft_sync/README.md](packages/weft_sync/README.md) |
| `apps/weft_app` | Document list + editor; sync badge, join by room code | [apps/weft_app/README.md](apps/weft_app/README.md) |
| `relay/` (Go + Postgres) | Dumb store-and-forward hub: dedup, seq, backlog, cursors | — |

```
phone ──Wi-Fi──┐
               ├──► relay (opaque ops, dedup, seq, cursor) ──► other clients
laptop ────────┘        ▲ dumb by design: cannot corrupt a document
```

## Quickstart

Needs Flutter stable + Dart ≥ 3.14 (pinned toolchain via bootstrap).

```bash
./scripts/bootstrap.sh install   # pinned, checksum-verified toolchain
just hooks                       # install local gates

# 1. Local relay (terminal 1)
just up                          # Go relay :8080 + Postgres :5433

# 2. Convergence demo: two sync services through the real relay
cd packages/weft_sync && dart run tool/demo.dart   # expect PASS

# 3. App on laptop (terminal 2)
cd apps/weft_app && flutter run -d linux \
  --dart-define=REPLICA_ID=laptop --dart-define=RELAY_URL=ws://localhost:8080/ws

# 4. App on phone: same Wi-Fi, laptop LAN IP in RELAY_URL, distinct REPLICA_ID
#    (full commands in apps/weft_app/README.md)
```

## Verify

```bash
just ci          # fmt-check + lint + core/relay/app/sync tests + architecture + drift gates
just test-core   # core unit + properties + goldens
just test-app    # rune diff, cubits, sync service vs fake §10 relay
just test-sync   # sync package suite (real-relay test needs WEFT_RELAY_URL)
```

## Design decisions

<!-- FADY: written by the project owner in his own words (PRD §17 gate).
     Agent drafts structure only — do not fill this section by proxy.
     Suggested prompts: Why Tree-Fugue over RGA/List-Fugue? Why a dumb relay
     (containment argument)? Why hand-built simulator + sabotage suite instead
     of coverage targets? What would you cut first under pressure? -->

## Known gaps

- No persistence yet: closing an app loses its doc/cursor/unsent queue;
  reopening replays the relay log from cursor 0.
- Prototype relay is in-memory: restarting it loses the whole op log.
- No room-code pairing, no document list, no `SYNCED` lifecycle yet (#5/#6).
- Tombstones are never collected in v1 (documented non-goal).

## Roadmap

| Milestone | Scope | Status |
|---|---|---|
| M0 | Walking skeleton: repo, CI, relay live, two phones | in progress |
| M1 | Tree-Fugue core correct (properties + simulator) | kernel landed; cage partially (#17) |
| M2 | Real client + persistence | bare editor landed; persistence pending |
| M3 | Two-device offline/reconnect hardening | offline queue landed; cursor lifecycle pending |
| M4 | Ops: CD, backups, monitoring | pending |
| M5 | Delivery: README, ADRs, demo video, APK | pending |

## Documents

| File | Purpose |
| --- | --- |
| [PRD.md](PRD.md) | Product requirements — scope, invariants, milestones |
| [AGENTS.md](AGENTS.md) | Agent operating contract |
| [STACK.md](STACK.md) | Dependency contract |
| [GLOSSARY.md](GLOSSARY.md) | Shared vocabulary |
| [docs/CODING-STANDARDS.md](docs/CODING-STANDARDS.md) | Code rules |
| [docs/core/](docs/core/) | Kernel rules, order decisions, diagnosis protocol, goldens |
| [docs/adr/](docs/adr/) | Architecture decision records |
| [docs/devlog/](docs/devlog/) | Weekly build log |

## License

MIT — see [LICENSE](LICENSE).
