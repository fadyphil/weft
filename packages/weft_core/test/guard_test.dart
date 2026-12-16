// // Boundary guards for the NodeID protocol errors ORDER.md §1.1/§1.4 say must
// // be asserted: the reserved replica 'root', and a duplicate NodeID carried by a
// // different op.
// library;

// import 'package:checks/checks.dart';
// import 'package:test/test.dart';
// import 'package:weft_core/weft_core.dart';

// Op insert({
//   required String opId,
//   required NodeID id,
//   NodeID left = NodeID.root,
//   String value = 'x',
// }) =>
//     Op(
//       v: 1,
//       opId: opId,
//       kind: OpKind.ins,
//       id: id,
//       leftOrigin: left,
//       value: value,
//     );

// void main() {
//   group('ORDER.md §1.1 — reserved replica', () {
//     test("a local replica may not be 'root'", () {
//       check(() => FugueDoc('root')).throws<ArgumentError>();
//       check(() => FugueDoc('r1')).returnsNormally();
//     });

//     test("an insert id may not be the sentinel or use replica 'root'", () {
//       for (final id in [NodeID.root, const NodeID('root', 5)]) {
//         final doc = FugueDoc('r1');
//         check(() => doc.merge([insert(opId: 'x:1', id: id)]))
//             .throws<StateError>();
//         check(doc.render()).equals(''); // rejected before any mutation
//       }
//     });
//   });

//   group('ORDER.md §1.4 — duplicate NodeID', () {
//     test('same NodeID, different opId is a protocol error', () {
//       final doc = FugueDoc('r1')
//         ..merge([insert(opId: 'a:1', id: const NodeID('a', 1))]);
//       check(() => doc.merge([insert(opId: 'b:1', id: const NodeID('a', 1))]))
//           .throws<StateError>();
//       check(doc.render()).equals('x'); // tree untouched by the rejected op
//     });

//     test('same opId redelivered is still a no-op (R6)', () {
//       final op = insert(opId: 'a:1', id: const NodeID('a', 1));
//       final doc = FugueDoc('r1')
//         ..merge([op])
//         ..merge([op]);
//       check(doc.render()).equals('x');
//     });
//   });

//   group('certifier — same guards', () {
//     test('certifies a clean history', () {
//       final doc = FugueDoc('r1');
//       final ops = [
//         insert(opId: 'a:1', id: const NodeID('a', 1)),
//         insert(
//           opId: 'a:2',
//           id: const NodeID('a', 2),
//           left: const NodeID('a', 1),
//           value: 'y',
//         ),
//       ];
//       doc.merge(ops);
//       final cert = validRender(ops, doc.render(), doc.snapshot());
//       check(cert.ok).isTrue;
//     });

//     test("rejects a history that inserts under replica 'root'", () {
//       final ops = [insert(opId: 'x:1', id: const NodeID('root', 5))];
//       final cert = validRender(ops, '', []);
//       check(cert.ok).isFalse;
//       check(cert.clause).equals('R1');
//     });

//     test('rejects a duplicate NodeID with a different op', () {
//       final ops = [
//         insert(opId: 'a:1', id: const NodeID('a', 1)),
//         insert(opId: 'b:1', id: const NodeID('a', 1)),
//       ];
//       final cert = validRender(ops, 'x', []);
//       check(cert.ok).isFalse;
//       check(cert.clause).equals('R1');
//     });
//   });
// }

library;

import 'package:checks/checks.dart';
import 'package:test/test.dart';
import 'package:weft_core/weft_core.dart';

void main() {
  group('boundary guards', () {
    test('replica root is rejected', () {
      check(() => FugueDoc('root')).throws<ArgumentError>();
    });

    test('non-ASCII replica is rejected', () {
      check(() => FugueDoc('réplica')).throws<ArgumentError>();
      check(() => FugueDoc('r1😀')).throws<ArgumentError>();
    });

    test('plain ASCII replicas are accepted', () {
      FugueDoc('r1');
      FugueDoc('A');
      FugueDoc('device-42');
    });

    test('remote insert with replica root is not applied', () {
      final doc = FugueDoc('r1');
      const bad = InsertOp(
        opId: 'root:0',
        id: NodeID('root', 5),
        value: 'X',
        parent: NodeID.root,
        side: NodeSide.right,
      );
      doc.remoteInsert(bad);
      check(doc.render()).equals('');
      check(doc.tree.findNode(const NodeID('root', 5))).equals(null);
    });

    test('same NodeID with unseen opId throws and leaves state intact', () {
      final sender = FugueDoc('r1');
      final op = sender.localInsert(0, 'A');
      final receiver = FugueDoc('r2');
      receiver.remoteInsert(op);

      final conflicting = InsertOp(
        opId: 'r9:0',
        id: op.id,
        value: 'X',
        parent: op.parent,
        side: op.side,
      );
      check(() => receiver.remoteInsert(conflicting)).throws<ArgumentError>();
      check(receiver.render()).equals('A');
    });

    test(
      'redelivery of an applied insert is a no-op, not a protocol error',
      () {
        final sender = FugueDoc('r1');
        final op = sender.localInsert(0, 'A');
        final receiver = FugueDoc('r2');
        receiver.remoteInsert(op);
        receiver.remoteInsert(op);
        check(receiver.render()).equals('A');
        check(receiver.tree.length).equals(1);
      },
    );

    test('failed local insert burns no counter and no opId', () {
      final doc = FugueDoc('r1');
      check(() => doc.localInsert(5, 'X')).throws<RangeError>();
      final op = doc.localInsert(0, 'A');
      check(op.opId).equals('r1:0');
      check(op.id).equals(const NodeID('r1', 0));
    });

    test('failed local delete burns no opId', () {
      final doc = FugueDoc('r1');
      final ins = doc.localInsert(0, 'A');
      check(ins.opId).equals('r1:0');
      check(() => doc.localDelete(5)).throws<RangeError>();
      final del = doc.localDelete(0);
      check(del.opId).equals('r1:1');
    });
  });
}
