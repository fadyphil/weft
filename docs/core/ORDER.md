# Order and visibility decisions

This file is the truth table for the kernel. A case that is not here is not implemented;
stop and ask Fady.

## Notation

- `A`, `B`, `C`, `D` are inserted code points.
- `D(B)` means `D` is inserted with `B` as its left origin.
- `del(B)` means a delete targeting `B`.
- `B < C` means `B`'s NodeID sorts before `C`'s under the R1 order.
- **Concurrent** means the ops were produced without seeing each other.

## 1. NodeID total order

Decided:

1. **Replica comparison**: **natural order** over the replica ID string — a maximal
   run of ASCII digits compares by numeric value, so `r2 < r10`; a run with the same
   numeric value but a different literal breaks the tie by fewer leading zeros
   (`r1 < r01 < r001`); every other code unit compares by UTF-16 code unit (Dart
   `String.compareTo`, which coincides with code-point order for the ASCII replica IDs
   the boundary enforces); a prefix sorts first. Fixture IDs (`r1`, `r2`) and real
   UUIDs share the rule. Rule asserted at the boundary: replica IDs are ASCII and must
   not be the string `root`.
2. **Counters**: two per-replica counters (ADR-0017).
   - `NodeID.c` (`elemCounter`): advances **on insert only**. Compares
     `(replica, elemCounter)` for placement.
   - `opId`: advances **per op** (insert or delete). Not part of placement.
   Placement order: replica natural order, then `elemCounter` ascending.
3. **Virtual root**: `{ r: "root", c: 0 }` sorts below every real replica; it is never an
   insert target, it anchors the first insert, and it is `isDeleted` so it never renders.
   It must not behave like a normal sibling.
4. **Equal `(replica, elemCounter)` is impossible by construction**: `elemCounter`
   increments on every insert and is never reused or shared between two inserts of the
   same replica. Assert at the boundary: an insert whose `id` equals the `NodeID` of a
   node already in the tree, but whose `opId` differs, is a protocol error. Equal `opId`
   is handled by R6 (duplicate delivery is a no-op).

## 2. Insert placement

Decided:

1. **Both, by rule.** Given an insert with a known `leftOrigin`:
   - If `leftOrigin.rightChildren` is empty → the new node is a **right child of
     `leftOrigin`**.
   - Otherwise → the new node is a **left child of the rightOrigin**, where the
     rightOrigin is the leftmost descendant of `leftOrigin.rightChildren[0]`
     (the next node after the origin, tombstones included).
2. **NodeID order does not decide placement.** Placement follows the Fugue rule above.
   NodeID order decides **sibling order** (§3) and canonical state order (R9, "State
   equality").
3. **Left origin is a tombstone?** Tombstones are referenceable (CR-06). Placement
   applies the same rule. A tombstone with no right children is a valid origin — a new
   insert becomes its right child. A tombstone's children render inside the tombstone's
   position (see §3.3).
4. **Left origin is the root?** The root is a legal `leftOrigin`. It is not an insert
   itself, and it is `isDeleted` so it never renders. An insert after the root is the
   first insert: it becomes the root's right child.

## 3. Sibling order and traversal

Decided:

1. **Sibling direction:** ascending by NodeID — R1 order: replica natural order
   (`r2 < r10`); the `elemCounter` tie-break never fires during placement on a valid
   history, but the full NodeID comparison is used so a malformed same-replica sibling
   still orders deterministically.
2. **Traversal:** depth-first **in-order**: left children, then the node itself, then
   right children (each group ascending by replica ID). A node's left descendants render
   before it; its right descendants after it.
3. **Tombstone children:** rendered. A tombstone occupies its position; its children
   render inside that gap. The tombstone's own value never appears.
4. **CR-05 contiguity:** concurrent same-origin runs stay contiguous because placement
   attaches every insert either as a right child of the origin or as a left child of the
   rightOrigin — so concurrent inserts at one origin become adjacent siblings — and
   ascending sender order makes the block deterministic.

## 4. The decision table

Every row must be filled before the corresponding kernel code is written. `Decision` is the
exact rule, not a description of the code. `Golden` points to the hand-computed fixture.
`Status` is `open` or `decided`.

| # | History | Question | Decision | Golden | Status |
| --- | --- | --- | --- | --- | --- |
| O-01 | `A` after root | Does `A` render? | Yes — `A` is the document's single character; the root is never rendered. | G01 | decided |
| O-02 | `B` after `A` | Does it render `AB`? | Yes — `B` inserts with `leftOrigin` = `A`; `A` has no right children, so Fugue makes `B` a right child of `A`. Text: `AB`. | G02 | decided |
| O-03 | `B` and `C` after root, concurrent | `BC` or `CB`? | `CB` — original Fugue Simple: concurrent inserts generate sender-chosen `(parent=root, side=R)`; merge sorts root's right-children ascending by replica ID (R1). With golden G03 (r1 types `C`, r2 types `B`, r1 < r2): renders `CB`, delivery-independent. | G03 | decided |
| O-04 | `D` after `B`, with `B` and `C` siblings | `BDC` or `BCD`? | `BDC` — derived (verify against fugue-simple): doc `BC` (`root -> R(B) -> R(C)`); `D` with `leftOrigin = B`: B has rightChildren=[C] → rightOrigin = leftmostDescendant(C) = C → `D = L(C)`. Tree: `root -> R(B) -> R(C), C.left=[D]`. Render: `BDC`. | G04 | decided |
| O-05 | `del(B)`, with `A` and `C` live | Does it render `AC`? | Yes — the tombstone stays in the tree, `A` and `C` render. | G05 | decided |
| O-06 | `del(B)`, with `D` a child of `B` | Where does `D` render? | In place: the tombstone is skipped and `D` renders where `B` was, before `B`'s next live sibling. Their scenario 1: tree `root -> R(a) -> R(b)[tombstone] -> L(x)`, text `ax`. | G06 | decided |
| O-07 | `D` after tombstone `B` | Where does `D` render? | `D` attaches as left child of the tombstone `B` (rightOrigin), renders in `B`'s gap: doc `AB` + del `B` + insert `D` → text `AD`. | G07 | decided |
| O-08 | Duplicate insert delivery | Is it a no-op? | Yes — dedup by `opId` (R6). A redelivered op whose `opId` is already applied changes nothing. | G08 | decided |
| O-09 | Delete arrives before its insert | Is it buffered, then applied? | Yes — buffered, then applied. Buffer keyed on the missing target; retried at every merge fixpoint and on reconnect; never dropped (R7, no time limit). | G09 | decided |
| O-10 | Same replica, counter gap | Order by counter, not density? | Impossible by construction — same-side siblings never share a sender, and placement compares `(replica, elemCounter)` as a total order. A replica's `elemCounter` advances on insert only, so it is dense over its own inserts (no gaps, no density question). (Counter gaps can exist on the `opCounter` axis — by design, deletes consume op ids — but that never affects placement.) | G10 | decided |
| O-11 | Three concurrent runs at one origin | Are the blocks contiguous? | Yes — each run is a sibling subtree; blocks render contiguous, ordered ascending by replica ID (CR-05, §3.1). For replicas A, B, C: A's run, then B's, then C's. | G11 | decided |
| O-12 | Nested concurrent runs | Is it `A C B D`, or another order? | Derived (verify against fugue-simple): doc `AB`; replicas C and D insert concurrently between A and B — both get rightOrigin = B, so they become L(B). Render: `ACDB` if C < D (contiguous block C,D inside B's gap, in sender order); other orders rejected. | G12 | decided |
| O-13 | Replica IDs `r2` and `r10` (2026-11-25) | Does byte order or numeric order decide? | **Natural order**: digit runs compare by numeric value, so `r2 < r10`; equal values tie-break by fewer leading zeros (`r1 < r01`); other code units keep UTF-16 order. Byte order put `r10 < r2`, which made fixture numbering after `r9` non-numeric. | R1 unit (node_id_test.dart); G01–G12 unaffected (single-digit fixtures) | decided |

## 5. Change rule

A decision may be changed only with:

- a dated entry in this table;
- a new or updated golden;
- a note in the PR explaining the change and the invariant it protects.

A new ADR is required if the change alters a PRD invariant or the public wire format.
Silent changes are forbidden.

## 6. Change log

| Date | Case | Change | Reason |
| --- | --- | --- | --- |
| 2026-11-25 | O-13, §1.1, §3.1 | Replica comparison changed from UTF-8 byte order to natural order (`r2 < r10`); doc corrected from "UTF-8 bytes" to the UTF-16 code-unit comparison the code actually performs. | Fixture numbering after `r9` did not sort numerically; the doc claimed an order the code never implemented. No golden changes: G01–G12 use single-digit replicas. |

Implementation note (2026-12-02):
The Tree kernel deduplicates insert delivery by NodeID. The future
session/boundary layer owns opId consistency checks: same NodeID with same
opId is duplicate delivery; same NodeID with different opId is a protocol
error. The boundary also enforces ASCII replica IDs and rejects replica ID
"root".
