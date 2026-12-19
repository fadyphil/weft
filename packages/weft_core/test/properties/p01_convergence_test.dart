// // P-01 — Convergence (CR-01): N replicas, random inserts/deletes, shuffled
// // delivery. PRD.md L2 Property / AGENTS.md §12; 100 cases per PR (default).
// library;

// import 'package:checks/checks.dart';
// import 'package:glados/glados.dart';
// import 'package:weft_core/weft_core.dart';

// import 'ops.dart';

// void main() {
//   Glados<int>(any.intInRange(0, 1023)).test(
//     'P-01 Convergence (CR-01): replicas receive the same op set, shuffled',
//     (seed) {
//       final random = Random(seed);
//       // One random op set: each replica types a random history of local ops.
//       final ops = <Op>[];
//       final n = random.nextInt(4);
//       for (var i = 0; i < n; i++) {
//         ops.addAll(genLocalHistory(random, FugueDoc('r${i + 1}')));
//       }
//       final ref = FugueDoc('ref');
//       ref.merge(ops);

//       // Every replica receives the op set in a shuffled delivery order and
//       // must converge to the same render and canonical state.
//       for (var i = 0; i < n; i++) {
//         final doc = FugueDoc('r${i + 1}');
//         doc.merge(shuffled(random, ops));
//         check(doc.render()).equals(ref.render());
//         check(doc.snapshot()).deepEquals(ref.snapshot());
//       }
//     },
//   );
// }

library;

import 'dart:convert';
import 'dart:math';

import 'package:checks/checks.dart';
import 'package:glados/glados.dart' show Glados, any, IntAnys;
import 'package:weft_core/weft_core.dart';

void main() {
  Glados(any.int).test('fugue sync property', (seed) {
    final rng = Random(seed.abs());
    final docs = [FugueDoc('r1'), FugueDoc('r2'), FugueDoc('r3')];
    final ops = <Object>[];

    void deliver(FugueDoc doc, List<Object> batch) {
      for (final op in batch) {
        if (op is InsertOp) {
          doc.remoteInsert(op);
        } else {
          doc.remoteDelete(op as DeleteOp);
        }
      }
    }

    // canonical state as a comparable string: snapshot() is already sorted
    String stateOf(FugueDoc doc) =>
        jsonEncode(doc.tree.snapshot().map((s) => s.toJson()).toList());

    for (var round = 0; round < 5; round++) {
      // each replica edits its own view, blind to the others
      for (final doc in docs) {
        final edits = 1 + rng.nextInt(3);
        for (var e = 0; e < edits; e++) {
          final len = doc.tree.length;
          if (len == 0 || rng.nextDouble() < 0.7) {
            ops.add(
              doc.localInsert(
                rng.nextInt(len + 1),
                String.fromCharCode(97 + rng.nextInt(26)),
              ),
            );
          } else {
            ops.add(doc.localDelete(rng.nextInt(len)));
          }
        }
      }

      // sync everyone: own ops deduped, remote ops applied,
      // out-of-order deps buffered. Redelivered ops exercise R6 every round.
      final batch = [...ops]..shuffle(rng);
      for (final doc in docs) {
        deliver(doc, batch);
      }

      // after a full sync, every replica must agree
      final roundRender = docs.first.render();
      for (final doc in docs) {
        check(doc.render()).equals(roundRender);
      }
    }

    final expected = docs.first.render();
    final expectedState = stateOf(docs.first);

    // fresh receivers, full history, independent shuffle each time
    for (var trial = 0; trial < 4; trial++) {
      final receiver = FugueDoc('obs$trial');
      deliver(receiver, [...ops]..shuffle(rng));
      check(receiver.render()).equals(expected);
      check(stateOf(receiver)).equals(expectedState);
      check(receiver.tree.length).equals(receiver.render().length);
    }
  });
}
