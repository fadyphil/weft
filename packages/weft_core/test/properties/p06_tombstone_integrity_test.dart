library;

import 'dart:convert';
import 'dart:math';

import 'package:checks/checks.dart';
import 'package:glados/glados.dart' show Glados, any, IntAnys;
import 'package:weft_core/weft_core.dart';

void deliver(FugueDoc doc, List<Object> batch) {
  for (final op in batch) {
    if (op is InsertOp) {
      doc.remoteInsert(op);
    } else if (op is DeleteOp) {
      doc.remoteDelete(op);
    } else {
      throw StateError('unexpected op type');
    }
  }
}

String stateOf(FugueDoc doc) {
  return jsonEncode(doc.tree.snapshot().map((s) => s.toJson()).toList());
}

void checkReceivers({
  required List<Object> ops,
  required String expected,
  required Random rng,
  int trials = 5,
}) {
  final first = FugueDoc('obs0');
  deliver(first, [...ops]..shuffle(rng));

  check(first.render()).equals(expected);
  check(first.tree.length).equals(expected.length);
  final referenceState = stateOf(first);

  // Redelivery must change nothing.
  deliver(first, [...ops]..shuffle(rng));
  check(first.render()).equals(expected);
  check(stateOf(first)).equals(referenceState);

  for (var trial = 1; trial < trials; trial++) {
    final receiver = FugueDoc('obs$trial');
    deliver(receiver, [...ops]..shuffle(rng));
    check(receiver.render()).equals(expected);
    check(receiver.tree.length).equals(expected.length);
    check(stateOf(receiver)).equals(referenceState);
  }
}

void main() {
  // R4/R5: delete-heavy random histories. Tombstones stay in the tree,
  // stay referenceable, and never render. Concurrent deletes of the same
  // target happen naturally here (blind rounds after a sync).
  Glados(any.int)
      .test('tombstone integrity under delete-heavy histories', (seed) {
        final rng = Random(seed.abs());
        final docs = [FugueDoc('r1'), FugueDoc('r2'), FugueDoc('r3')];
        final ops = <Object>[];
        var inserts = 0;

        for (var round = 0; round < 5; round++) {
          for (final doc in docs) {
            final edits = 1 + rng.nextInt(3);
            for (var e = 0; e < edits; e++) {
              final len = doc.tree.length;
              if (len == 0 || rng.nextDouble() < 0.5) {
                ops.add(
                  doc.localInsert(
                    rng.nextInt(len + 1),
                    String.fromCharCode(97 + rng.nextInt(26)),
                  ),
                );
                inserts++;
              } else {
                ops.add(doc.localDelete(rng.nextInt(len)));
              }
            }
          }

          final batch = [...ops]..shuffle(rng);
          for (final doc in docs) {
            deliver(doc, batch);
          }
          final roundRender = docs.first.render();
          for (final doc in docs) {
            check(doc.render()).equals(roundRender);
          }
        }

        final expected = docs.first.render();
        checkReceivers(ops: ops, expected: expected, rng: rng);

        // Structural probe: no GC, no lost nodes.
        final probe = FugueDoc('probe');
        deliver(probe, [...ops]..shuffle(rng));
        final snap = probe.tree.snapshot();
        check(snap.length).equals(inserts); // every insert still present
        var live = 0;
        for (final s in snap) {
          check(probe.tree.findNode(s.id))
              .isNotNull(); // tombstones referenceable
          if (!s.isDeleted) live++;
        }
        check(live).equals(probe.render().length);
        check(probe.tree.length).equals(live);
      });

  // G06/G07 shape: B is tombstoned, then two replicas blindly insert runs
  // after A. B must still act as rightOrigin, and the runs render in its gap.
  Glados(any.int).test('tombstone stays a valid origin and gap', (seed) {
    final rng = Random(seed.abs());
    final lenC = 1 + rng.nextInt(4);
    final lenD = 1 + rng.nextInt(4);

    final base = FugueDoc('base');
    final a = base.localInsert(0, 'A');
    final b = base.localInsert(1, 'B');
    final delB = base.localDelete(1);

    final c = FugueDoc('r1');
    final d = FugueDoc('r2');
    for (final doc in [c, d]) {
      doc.remoteInsert(a);
      doc.remoteInsert(b);
      doc.remoteDelete(delB);
    }

    final ops = <Object>[a, b, delB];
    for (var i = 0; i < lenC; i++) {
      ops.add(c.localInsert(1 + i, 'c'));
    }
    for (var i = 0; i < lenD; i++) {
      ops.add(d.localInsert(1 + i, 'd'));
    }

    // A.rightChildren = [B(tombstone)] -> both runs attach L(B), r1 < r2.
    final expected = 'A' + ('c' * lenC) + ('d' * lenD);
    checkReceivers(ops: ops, expected: expected, rng: rng);

    final probe = FugueDoc('probe');
    deliver(probe, [...ops]..shuffle(rng));
    final tomb = probe.tree.findNode(b.id);
    check(tomb).isNotNull(); // not physically removed
    check(tomb!.isDeleted).equals(true);
  });
}
