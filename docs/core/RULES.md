# Kernel rules

A rule is accepted only when every field is filled. `TBD` means the rule is not accepted,
and the corresponding code must not be written.

## Rule format

### R<n> — <name>

- **Status:** proposed | accepted
- **Applies to:** insert | delete | merge | render | buffer
- **Preconditions:**
- **Action:**
- **Postconditions:**
- **Invariant:** CR-xx
- **Worked example:**
- **Counterexample:**
- **Test:** P-xx / golden `<id>` / unit `<name>`
- **Mutant:** `<manifest id>` or `none yet`

---

## R1 — NodeID comparison

- **Status:** accepted
- **Applies to:** merge, render
- **Preconditions:** two `NodeID` values.
- **Action:** Order is `(replica, elemCounter)`: replicas in natural order (digit runs
  compare numerically, `r2 < r10`; equal values tie-break by fewer leading zeros;
  other code units by UTF-16 code unit — code-point order for ASCII replica IDs), then
  `elemCounter` ascending. The virtual root `{r:"root", c:0}` sorts below every real
  replica; real replica IDs are ASCII and must not be the string `root`.
- **Postconditions:** a total order; equal IDs compare equal.
- **Invariant:** CR-01, CR-05.
- **Worked example:** Replicas `A` and `B` compare as `A < B`; `NodeID(A,1) <
  NodeID(B,1)`; `r2 < r10`; root < any real replica.
- **Counterexample:** Case-folding the ID — two distinct replicas that differ only by
  case would compare equal. Byte order — `r10 < r2` breaks fixture numbering.
- **Test:** compare unit `node_id_test.dart`; P-04, P-05, P-06 properties.
- **Mutant:** `reverse-tiebreak`.

## R2 — Insert placement

- **Status:** accepted
- **Applies to:** merge
- **Preconditions:** an insert op with a known `leftOrigin`; the node is not already present.
- **Action:** Both, by rule (§2 of ORDER.md). If `leftOrigin.rightChildren` is empty, the
  new node is a right child of `leftOrigin`. Otherwise it is a left child of the rightOrigin
  (leftmost descendant of `leftOrigin.rightChildren[0]`).
- **Postconditions:** the node is in the tree exactly once; its left origin is preserved.
- **Invariant:** CR-01, CR-05.
- **Worked example:** `leftOrigin` has right child `B` → new node attaches as `L(leftmost
  descendant of B)`; visible text stays `ABX…` — X inserts before B's next sibling.
- **Counterexample:** Always attaching as a right child of the left origin → interleaves
  with concurrent runs (CR-05).
- **Test:** golden G04.
- **Mutant:** `ignore-left-origin`.

## R3 — Sibling order

- **Status:** accepted
- **Applies to:** render
- **Preconditions:** a node with two or more children.
- **Action:** Same-side siblings render in ascending replica ID order (R1). Traversal is
  depth-first in-order: left children, then the node, then right children (§3 of
  ORDER.md).
- **Postconditions:** siblings render in a deterministic order; concurrent same-origin runs
  remain contiguous.
- **Invariant:** CR-05.
- **Worked example:** Replicas `A` and `B` type at the same origin; render visits `A`'s
  subtree, then `B`'s subtree.
- **Counterexample:** Pre-order DFS, or descending order — siblings' subtrees then
  interleave relative to a later attach point, breaking CR-05.
- **Test:** P-05, golden G11.
- **Mutant:** `reverse-tiebreak`, `swap-traversal-order`.

## R4 — Render traversal

- **Status:** accepted
- **Applies to:** render
- **Preconditions:** a tree with tombstones.
- **Action:** Render is the depth-first in-order traversal. Tombstones are traversed:
  children of a tombstone render inside the tombstone's position, and the tombstone
  itself contributes no value.
- **Postconditions:** every live node appears exactly once; deleted values do not appear.
- **Invariant:** CR-01, CR-06.
- **Worked example:** `root -> a -> b[tombstone] -> L(x)` renders `"ax"` — `b` is
  skipped, `x` renders in its place (approved scenario 1).
- **Counterexample:** Removing the tombstone node entirely — concurrent inserts that
  anchored to it would lose their origin; breaks CR-06.
- **Test:** golden G06.
- **Mutant:** `physical-tombstone-delete`, `swap-traversal-order`.

## R5 — Delete and tombstone

- **Status:** accepted
- **Applies to:** delete
- **Preconditions:** a delete op with a known target, or an unknown target.
- **Action:** Mark the target tombstoned: `isDeleted = true`. The node is not removed —
  no removal, no GC (PRD §04). Re-delete is a no-op. The tombstone remains
  referenceable as origin/target (CR-06). An unknown target is buffered (R7) until it
  exists.
- **Postconditions:** the target is marked deleted; re-delete is a no-op; the node
  remains referenceable as an origin.
- **Invariant:** CR-03, CR-06.
- **Worked example:** `del(A)` marks `A` tombstoned; render skips `A`; `D` after
  `del(A)` still attaches to `A`.
- **Counterexample:** Deleting without marking — a second delete re-applies, or a
  concurrent insert re-attaches differently; breaks CR-03.
- **Test:** P-06, golden G06.
- **Mutant:** `physical-tombstone-delete`.

## R6 — Duplicate suppression

- **Status:** accepted
- **Applies to:** merge
- **Preconditions:** an op whose `opId` has already been applied.
- **Action:** Dedup key is the op's `opId` (ADR-0017). A second delivery of an op with
  an already-applied `opId` is a no-op.
- **Postconditions:** reapplication changes nothing.
- **Invariant:** CR-03.
- **Worked example:** Redelivered `A:2` → drop, text unchanged.
- **Counterexample:** Dedup by NodeID — two concurrent deletes of one target from
  different replicas collide; dedup by target breaks CR-06.
- **Test:** P-03, golden G08.
- **Mutant:** `drop-opid-dedup`, `non-idempotent-apply`.

## R7 — Causal buffering

- **Status:** accepted
- **Applies to:** buffer
- **Preconditions:** an op with an unknown `leftOrigin` or delete target.
- **Action:** Buffer the op, keyed on the missing dependency. Retry the buffer at every
  merge fixpoint (R8). Never drop.
- **Postconditions:** the op applies when its dependencies arrive.
- **Invariant:** CR-04.
- **Worked example:** `del(A:2)` arrives before `A:2` → buffered on target `A:2`; when
  `A:2` inserts, the delete applies (golden G09).
- **Counterexample:** Dropping the op — replicas that see the delete and insert converge
  to "applied", one that sees only the delete waits forever: divergence (CR-04).
- **Test:** P-04, golden G09.
- **Mutant:** `no-causal-buffer`.

## R8 — Merge fixpoint

- **Status:** accepted
- **Applies to:** merge
- **Preconditions:** a batch of local and remote ops.
- **Action:** Repeatedly apply every op whose `leftOrigin`/`target` resolves, then retry the
  R7 buffer until no new op applies in a full pass. Termination: the loop ends when a pass
  applies nothing and the buffer is unchanged or empty.
- **Postconditions:** all applicable ops are applied; the buffer contains only blocked ops;
  a second merge of the same batch changes nothing (R6).
- **Invariant:** CR-01, CR-02, CR-03.
- **Worked example:** `del(A:2)` applied, then `ins(A:2)` delivered — buffer retried after
  the insert applies (golden G09).
- **Counterexample:** Terminating as soon as the buffer is non-empty.
- **Test:** P-01, P-02, P-03, golden G09.
- **Mutant:** `non-idempotent-apply`.

## R9 — Certifier predicate

- **Status:** accepted
- **Applies to:** render verification
- **Preconditions:** an op history, the engine's rendered sequence, and the canonical state.
- **Action:** Define the predicate `validRender(history, renderSeq, canonicalState)` that
  decides, from history alone, whether `renderSeq` is the unique valid render of that
  history under R1–R4. It must not call the engine's traversal. Scaffold: independent
  mini-renderer per R1–R4, plus property that a certifier bug changes some golden
  (per the cage concept).
- **Postconditions:** a boolean verdict and, on failure, the first violated clause.
- **Invariant:** CR-01, CR-05, CR-06.
- **Worked example:** applying G04's ops in reverse delivery order still certifies as
  `BDC` — the certifier takes history, not delivery.
- **Counterexample:** A predicate that returns `true` on any non-empty string.
- **Test:** the cage's exhaustive sweep and the harness self-test.
- **Mutant:** every armed mutant; the certifier must reject each broken render.

## State equality

Convergence is asserted on both the rendered string and the canonical state. Two different
trees can render the same text. The canonical state is the set of live and tombstoned nodes,
each with its `NodeID`, `leftOrigin`, `value`, and `isDeleted` flag, sorted by the R1 order.
The test contract for that snapshot lives in `GOLDENS.md`; it is not a merge decision.
