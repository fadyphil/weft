# PRD amendments — v1.1 → v1.2

Apply by replacing the named blocks in `PRD.md`, then set the version field to **1.2**.
Delivered as explicit replacements rather than a line-number diff, because line offsets
in a hand-committed Markdown file are not stable enough to patch safely.

Rationale: the shipped kernel implements ADR-0017 (two-counter model) and
creator-decided placement (`parent`/`side` recorded in the op, receivers never
recompute) per `docs/core/` rules. PRD §06/§09 described the earlier
`leftOrigin`-at-delivery sketch (schema v1). The code was kept; the text is
corrected to match. Unimplemented items (snapshot/truncate in §09 storage
contract, `merge()` facade) remain planned work and are **not** amended away.

---

## §01 Document control

**Replace** the title version and the `Doc version / status` row value with `1.2`,
amended `2026-12-17`.

---

## §06 Correctness invariants

**Replace the CR-04 row's assertion with:**
Ops with unknown recorded parent (insert) or delete target are buffered, never
dropped; applied when dependencies arrive.

**Replace the Fugue model bullets for NodeID / left origin / causal buffer with:**

- **NodeID:** `{ r: replicaUUID, c: elemCounter }`; `elemCounter` advances on
  insert only. `opId` uses a separate per-replica `opCounter` that advances per
  op (ADR-0017). Virtual root `{ r:"root", c:0 }` anchors the first insert.
- **Placement:** the inserting replica decides `parent` + `side` from its local
  tree (derived from its left origin) and records them in the op. Receivers
  never recompute placement — they insert into the recorded parent's sibling
  list, sorted by NodeID. Concurrent same-origin inserts therefore render
  delivery-independently.
- **Causal buffer:** hold ops whose recorded parent or delete target is
  unknown; retry after each merge. Never apply out of causal order.

---

## §09 Core data model & persistence

**Replace in the class diagram:** `FugueNode.leftOrigin` → `parent` + `side`;
`Op.leftOrigin` → `parent` + `side`; `FugueDoc` methods →
`localInsert(index, rune)`, `localDelete(index)`, `remoteInsert(op)`,
`remoteDelete(op)`, `render()`.

**Replace the operation schema (v1 → v2):** insert carries `"v": 2`, `parent`,
`side` (`"L"`/`"R"`); delete carries `"v": 2`, `target`. Bullets: `opId` minted
from `opCounter` (ADR-0017); `parent` may be the virtual root; placement is
recorded by the inserting replica and never recomputed by receivers; unknown
schema version → typed protocol error.

---

## §10 Sync protocol

**Replace in FIG 05:** `applyLocalInsert(pos, ch)` → `localInsert(pos, ch)`;
"Mint NodeID / resolve leftOrigin" → "resolve placement (parent + side)".

---

## §13 Testing & verification strategy

**Rename the sabotage mutant** `ignore-left-origin` → `ignore-placement`
(CR-05); `scripts/sabotage.manifest` updated to match.

---

## §15 Schedule & milestones

**Replace** `insert/leftOrigin` with `insert/placement` in the M1 row.
