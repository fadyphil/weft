# ADR-0017: Two-counter model — NodeID vs opId

- Status: accepted
- Date: 2026-11-23
- Deciders: Fady Philip

## Context

The kernel and its plumbing both need a per-replica integer counter, but they play
different roles:

- `NodeID = { r: replicaID, c: elemCounter }` — the node's identity in the pure Fugue
  Simple kernel. Pure Fugue Simple: `elemCounter` advances **on insert only**
  (`id = (r, elemCounter++)`).
- `opId` — a primitive op's identity for plumbing: relay dedup (FR-08), R6 dedup,
  R7 causal buffering. **Not part of placement.**

Placement uses `(replica, elemCounter)`. In Fugue Simple, same-side siblings never
share a sender, so the counter tie-break never fires. PRD §09 stays readable: for
inserts, `id` = NodeID; deletes "use the replica's next counter" = the next `opCounter`.

## Decision

Two counters, scoped as above:

- `elemCounter`: advances on insert only. Used for placement and node identity.
- `opCounter` (`opId`): advances per op (insert or delete). Used only by plumbing.

**Matches original Fugue Simple (G03):** insert ops carry the sender-computed `parent`/`side`; merge adds them as siblings sorted ascending by sender. Concurrent same-origin inserts render delivery-independently. (Weft_core records placement in the op, not recomputing from `leftOrigin` at delivery.)

Because `elemCounter` is insert-only, histories with deletes have gaps in node counter
values. Harmless: NodeID is only ever compared as identity — never for placement.

## Alternatives considered

- **One sequence, deletes advance it**: rejected — breaks "pure Fugue Simple" (deletes
  would consume node-identity values).
- **No counter on deletes, opId from a string/timestamp**: rejected — relay needs an
  orderable, unique value per op; counters are the house pattern.

## Consequences

- The core kernel never reads `opId`.
- Duplicate delivery dedup is by `opId` (R6).
- The buffer (R7) is keyed on the missing `leftOrigin`/target.

## Evidence

- `fugue-simple/src/index.ts`: `insertOne`, `Tree.insertIntoSiblings` (sender-only compare).
- PRD.md §09, FR-08.
