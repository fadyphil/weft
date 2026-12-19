library;

import 'dart:math';

import 'package:checks/checks.dart';
import 'package:test/test.dart';
import 'package:weft_core/weft_core.dart';

void main() {
  group('fugue Tree insertion and creation', () {
    final ida1 = const NodeID('a', 1);
    final ida2 = const NodeID('a', 2);

    test('Empty tree renders empty string', () {
      final tree = Tree();
      check(tree.render()).equals('');
    });

    test('insert A after root, renders A', () {
      final tree = Tree();
      tree.insert(id: ida1, index: 0, opId: '1', value: 'A');
      check(tree.render()).equals('A');
    });

    test('insert A after root and B after A, renders AB', () {
      final tree = Tree();
      tree.insert(index: 0, value: 'A', id: ida1, opId: '1');
      tree.insert(index: 1, value: 'B', id: ida2, opId: '2');

      check(tree.render()).equals('AB');
    });

    test('insert A after root then B before A, renders BA', () {
      final tree = Tree();
      tree.insert(index: 0, value: 'A', id: ida1, opId: '1');
      final b = tree.insert(index: 0, value: 'B', id: ida2, opId: '2');

      check(b.parent).equals(ida1);
      check(b.side).equals(NodeSide.left);
      check(tree.render()).equals('BA');
    });

    test('idempotence of ops, duplicate op is a no-op', () {
      final tree = Tree();
      final a = tree.insert(index: 0, value: 'A', id: ida1, opId: '1');

      tree.applyInsert(a);
      tree.applyInsert(a);
      check(tree.render()).equals("A");
    });

    test('same ops, any delivery order, same result', () {
      final sender = Tree();
      final a = sender.insert(
        index: 0,
        value: 'a',
        opId: '0',
        id: const NodeID('s', 0),
      );
      final b = sender.insert(
        index: 1,
        value: 'b',
        id: const NodeID('s', 1),
        opId: '1',
      );
      final del = sender.delete(index: 0, opId: '2'); // deletes 'a'

      final r1 = Tree();
      r1.applyInsert(a);
      r1.applyInsert(b);
      r1.applyDelete(del);

      final r2 = Tree();
      r2.applyDelete(del);
      r2.applyInsert(b);
      r2.applyInsert(a);

      check(r1.render()).equals('b');
      check(r1.render() == r2.render()).equals(true);
      check(r1.length == r2.length).equals(true);
      check(r1.length == r1.render().length).equals(true);
    });

    test('insert applies locally and returns the op', () {
      final tree = Tree();
      final op = tree.insert(index: 0, value: 'A', id: ida1, opId: '1');

      check(tree.render())
          .equals('A'); // no applyInsert — insert must do it itself
      check(tree.length).equals(1);
      check(op.parent).equals(NodeID.root);
      check(op.side).equals(NodeSide.right);
    });

    test('Delete then insert at end', () {
      final tree = Tree();
      tree.insert(index: 0, value: 'a', id: ida1, opId: '1');
      tree.insert(index: 1, value: 'b', id: ida2, opId: '2');
      tree.insert(index: 2, value: 'c', id: const NodeID('a', 3), opId: '3');
      tree.delete(index: 1, opId: '4');
      tree.insert(index: 2, value: 'x', id: const NodeID('a', 4), opId: '5');

      check(tree.render()).equals('acx');
      check(tree.length).equals(3);
    });

    test('delete parent while children render', () {
      final tree = Tree();
      tree.insert(index: 0, value: 'a', id: ida1, opId: '1');
      tree.insert(index: 1, value: 'b', id: ida2, opId: '2');
      tree.insert(index: 2, value: 'c', id: const NodeID('a', 3), opId: '3');
      tree.delete(index: 0, opId: '4');

      check(tree.render()).equals('bc');
      check(tree.length).equals(2);
    });

    test('duplicated delete no-op', () {
      final tree = Tree();
      tree.insert(index: 0, value: 'a', id: ida1, opId: '1');
      tree.insert(index: 1, value: 'b', id: ida2, opId: '2');
      final del = tree.delete(index: 0, opId: '3');

      tree.applyDelete(del);
      tree.applyDelete(del);

      check(tree.render()).equals('b');
      check(tree.length).equals(1);
    });

    test('same ops in any order converge to the sender\'s result', () {
      final rng = Random(42);
      final sender = Tree();
      final ops = <Object>[];
      var counter = 0;

      for (var step = 0; step < 200; step++) {
        if (sender.length == 0 || rng.nextDouble() < 0.7) {
          ops.add(
            sender.insert(
              index: rng.nextInt(sender.length + 1),
              value: rng.nextBool() ? 'x' : 'y',
              id: NodeID('s', counter++),
              opId: step.toString(),
            ),
          );
        } else {
          ops.add(
            sender.delete(
              index: rng.nextInt(sender.length),
              opId: step.toString(),
            ),
          );
        }
      }
      final expected = sender.render();

      for (var trial = 0; trial < 25; trial++) {
        final shuffled = [...ops]..shuffle(rng);
        final replay = Tree();
        for (final op in shuffled) {
          if (op is InsertOp) {
            replay.applyInsert(op);
          } else {
            replay.applyDelete(op as DeleteOp);
          }
          check(replay.length).equals(replay.render().length);
        }
        check(replay.render()).equals(expected);
      }
    });

    test('100k-character chain renders without stack overflow', () {
      final tree = Tree();
      var parent = NodeID.root;
      for (var i = 0; i < 100000; i++) {
        final id = NodeID('bench', i);
        tree.applyInsert(
          InsertOp(
            opId: i.toString(),
            id: id,
            value: 'x',
            parent: parent,
            side: NodeSide.right,
          ),
        );
        parent = id; // each node hangs right of the previous: depth = length
      }
      final text = tree.render(); // a recursive render would die right here
      check(text.length).equals(100000);
      check(tree.length).equals(100000);
    });
  });
}
