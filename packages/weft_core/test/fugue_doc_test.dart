library;

import 'package:checks/checks.dart';
import 'package:test/test.dart';
import 'package:weft_core/weft_core.dart';

void main() {
  group('FugueDoc', () {
    test(
      'concurrent inserts at same index converge in both delivery orders',
      () {
        final d1 = FugueDoc('r1');
        final d2 = FugueDoc('r2');
        final op1 = d1.localInsert(0, 'A');
        final op2 = d2.localInsert(0, 'B');

        final m1 = FugueDoc('r3');
        m1.remoteInsert(op2);
        m1.remoteInsert(op1);

        final m2 = FugueDoc('r4');
        m2.remoteInsert(op1);
        m2.remoteInsert(op2);

        check(m1.render()).equals('AB'); // r1 < r2, ascending siblings
        check(m2.render()).equals('AB');
        check(m1.tree.length).equals(2);

        // the senders converge too after exchanging
        d1.remoteInsert(op2);
        d2.remoteInsert(op1);
        check(d1.render()).equals('AB');
        check(d2.render()).equals('AB');
      },
    );

    test('redelivered remote ops are no-ops', () {
      final sender = FugueDoc('r1');
      final insA = sender.localInsert(0, 'A');
      final insB = sender.localInsert(1, 'B');
      final delA = sender.localDelete(0);

      // fresh receiver: ops arrive remotely, so the remote dedup path runs
      final receiver = FugueDoc('r2');
      receiver.remoteInsert(insA);
      receiver.remoteInsert(insB);
      receiver.remoteDelete(delA);
      check(receiver.render()).equals('B');

      // redeliver everything, different order — must not throw or change state
      receiver.remoteDelete(delA);
      receiver.remoteInsert(insB);
      receiver.remoteInsert(insA);
      check(receiver.render()).equals('B');
      check(receiver.tree.length).equals(1);
    });

    test('own ops echoed back are dropped', () {
      final doc = FugueDoc('r1');
      final ins = doc.localInsert(0, 'A');
      final del = doc.localDelete(0);
      final ins2 = doc.localInsert(0, 'B');

      doc.remoteInsert(ins);
      doc.remoteDelete(del);
      doc.remoteInsert(ins2);

      check(doc.render()).equals('B');
      check(doc.tree.length).equals(1);
    });

    test('delete before insert is buffered and applied on arrival', () {
      final sender = FugueDoc('r1');
      final ins = sender.localInsert(0, 'A');
      final del = sender.localDelete(0);

      final receiver = FugueDoc('r2');
      receiver.remoteDelete(del); // target unknown -> buffered in Tree
      check(receiver.render()).equals('');

      receiver.remoteInsert(ins); // arrival drains the buffered delete
      check(receiver.render()).equals('');
      check(receiver.tree.length).equals(0);
      // render '' alone would also pass if both ops were dropped;
      // prove the node exists and is tombstoned
      final node = receiver.tree.findNode(ins.id);
      check(node).isNotNull();
      check(node!.isDeleted).equals(true);
    });

    test('same NodeID with unseen opId is a protocol error', () {
      final sender = FugueDoc('r1');
      final op = sender.localInsert(0, 'A');

      final receiver = FugueDoc('r2');
      receiver.remoteInsert(op);

      // InsertOp's constructor is public: same identity, different opId
      final conflicting = InsertOp(
        opId: 'r1:999',
        id: op.id,
        value: op.value,
        parent: op.parent,
        side: op.side,
      );

      check(() => receiver.remoteInsert(conflicting)).throws<ArgumentError>();
      check(receiver.render()).equals('A'); // state untouched
    });

    test('replica id root is rejected', () {
      check(() => FugueDoc('root')).throws<ArgumentError>();
    });

    test('remote insert with reserved replica root is not applied', () {
      final doc = FugueDoc('r1');
      final bad = InsertOp(
        opId: 'root:0',
        id: const NodeID(
          'root',
          5,
        ), // not the sentinel, so Tree would attach it
        value: 'X',
        parent: NodeID.root,
        side: NodeSide.right,
      );

      doc.remoteInsert(bad); // current behavior: silent drop
      check(doc.render()).equals('');
      check(doc.tree.findNode(const NodeID('root', 5))).equals(null);
    });
  });
}
