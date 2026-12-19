# weft_core

Hand-built Tree-Fugue CRDT in pure Dart. No Flutter, no network, no codegen —
runtime dependency is `meta` only (see `STACK.md`). This package owns merge
order, tie-breaking, causal buffering, convergence, serialization, and the
`OpStore` interface. Correctness invariants CR-01…CR-06 live in `PRD.md` §06.

## Public API

| Type | Purpose |
|---|---|
| `FugueDoc(replica)` | One replica's document. `localInsert(index, rune)`, `localDelete(index)` mint ops; `remoteInsert(op)` / `remoteDelete(op)` merge (idempotent, causally buffered); `render()` derives visible text. |
| `Op` (`InsertOp` / `DeleteOp`) | Sealed, JSON schema **v2** (`op.dart`), `toJson`/`fromJson` round-trip. |
| `NodeID(replicaID, counter)` | Total order; `NodeID.root` is the virtual anchor. |
| `Tree` | Fugue tree: creator decides parent+side, receivers never recompute placement. |
| `OpStore` / `MemoryStore` | `append(op)` / `readLog()`. Snapshot+truncate per PRD §09 is **not yet implemented**. |

Example:

```dart
final d1 = FugueDoc('r1');
final d2 = FugueDoc('r2');
final opA = d1.localInsert(0, 'A');
final opB = d2.localInsert(0, 'B');

final m = FugueDoc('r3');
m.remoteInsert(opB);
m.remoteInsert(opA); // any delivery order
m.render(); // 'AB' — r1 < r2, ascending sibling order
```

`localInsert` takes a visible-rune index and exactly one Unicode code point.

## Verification

```bash
just test-core   # unit + properties + goldens (97 tests at time of writing)
just sim         # seeded simulator (recipe exists; simulator-tagged tests pending, #17)
just sabotage    # mutant suite must FAIL against broken merge variants
```

| Invariant | Covered by |
|---|---|
| CR-01 convergence | `test/properties/p01_convergence_test.dart`, goldens |
| CR-02 commutativity / CR-03 idempotence | `test/fugue_doc_test.dart`, goldens |
| CR-04 causal buffering | `test/tree_test.dart` (pending inserts/deletes) |
| CR-05 non-interleaving | `test/properties/p05_non_interleaving_test.dart` |
| CR-06 tombstone integrity | `test/properties/p06_tombstone_integrity_test.dart` |

Golden fixtures (12, `test/goldens/G01–G12.json`) are replayed by
`test/goldens_test.dart`. Remaining cage work (exhaustive enumerator, reducer,
real `just repro` replay) is tracked in issue #17 — not done yet.

## Boundaries

- Kernel files (order/visibility logic) are Fady-owned; see `docs/core/`.
- No tombstone GC in v1 (PRD non-goal): tombstones grow unbounded.
