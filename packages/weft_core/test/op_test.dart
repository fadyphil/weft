library;

import 'dart:convert';

import 'package:checks/checks.dart';
import 'package:test/test.dart';
import 'package:weft_core/weft_core.dart';

Map<String, dynamic> insertJson() => <String, dynamic>{
  'v': 2,
  'kind': 'ins',
  'opId': 'A:1',
  'id': <String, dynamic>{'r': 'A', 'c': 1},
  'parent': <String, dynamic>{'r': 'root', 'c': 0},
  'side': 'R',
  'value': 'A',
};

Map<String, dynamic> deleteJson() => <String, dynamic>{
  'v': 2,
  'kind': 'del',
  'opId': 'A:2',
  'target': <String, dynamic>{'r': 'A', 'c': 1},
};

void main() {
  group('InsertOp JSON', () {
    test('decodes a v2 insert', () {
      final op = InsertOp.fromJson(insertJson());
      check(op.opId).equals('A:1');
      check(op.id).equals(const NodeID('A', 1));
      check(op.parent).equals(NodeID.root);
      check(op.side).equals(NodeSide.right);
      check(op.value).equals('A');
    });

    test('decodes a left side', () {
      final json = insertJson()..['side'] = 'L';
      check(InsertOp.fromJson(json).side).equals(NodeSide.left);
    });

    test('round-trips through encode/decode', () {
      const op = InsertOp(
        opId: 'A:1',
        id: NodeID('A', 1),
        value: 'A',
        parent: NodeID.root,
        side: NodeSide.right,
      );
      final revived = InsertOp.fromJson(
        jsonDecode(jsonEncode(op.toJson())) as Map<String, dynamic>,
      );
      check(revived).equals(op);
      check(revived.hashCode).equals(op.hashCode);
    });

    test('rejects schema v1', () {
      final json = insertJson()..['v'] = 1;
      check(() => InsertOp.fromJson(json)).throws<ArgumentError>();
    });

    test('rejects a delete kind', () {
      final json = insertJson()..['kind'] = 'del';
      check(() => InsertOp.fromJson(json)).throws<ArgumentError>();
    });

    test('rejects an unknown side', () {
      final json = insertJson()..['side'] = 'X';
      check(() => InsertOp.fromJson(json)).throws<ArgumentError>();
    });

    test('identical JSON decodes to equal ops', () {
      final a = InsertOp.fromJson(insertJson());
      final b = InsertOp.fromJson(insertJson());
      check(a).equals(b);
      check(a.hashCode).equals(b.hashCode);
    });

    test('different opId means a different op', () {
      final a = InsertOp.fromJson(insertJson());
      final b = InsertOp.fromJson(insertJson()..['opId'] = 'A:999');
      check(a == b).equals(false);
    });
  });

  group('DeleteOp JSON', () {
    test('decodes a v2 delete', () {
      final op = DeleteOp.fromJson(deleteJson());
      check(op.opId).equals('A:2');
      check(op.target).equals(const NodeID('A', 1));
    });

    test('round-trips through encode/decode', () {
      const op = DeleteOp(opId: 'A:2', target: NodeID('A', 1));
      final revived = DeleteOp.fromJson(
        jsonDecode(jsonEncode(op.toJson())) as Map<String, dynamic>,
      );
      check(revived).equals(op);
    });

    test('rejects schema v1', () {
      final json = deleteJson()..['v'] = 1;
      check(() => DeleteOp.fromJson(json)).throws<ArgumentError>();
    });

    test('rejects an insert kind', () {
      final json = deleteJson()..['kind'] = 'ins';
      check(() => DeleteOp.fromJson(json)).throws<ArgumentError>();
    });

    test('different opId means a different op', () {
      final a = DeleteOp.fromJson(deleteJson());
      final b = DeleteOp.fromJson(deleteJson()..['opId'] = 'A:999');
      check(a == b).equals(false);
    });
  });

  group('ops survive the wire into a fresh tree', () {
    test('insert op applies on a remote replica', () {
      final sender = Tree();
      final op = sender.insert(
        index: 0,
        value: 'A',
        id: const NodeID('A', 1),
        opId: 'A:1',
      );
      final revived = InsertOp.fromJson(
        jsonDecode(jsonEncode(op.toJson())) as Map<String, dynamic>,
      );
      final remote = Tree();
      remote.applyInsert(revived); // parent is a NEW NodeID instance
      check(remote.render()).equals('A');
      check(revived).equals(op);
    });

    test('delete op applies on a remote replica', () {
      final sender = Tree();
      final ins = sender.insert(
        index: 0,
        value: 'A',
        id: const NodeID('A', 1),
        opId: 'A:1',
      );
      final del = sender.delete(index: 0, opId: 'A:2');
      final revived = DeleteOp.fromJson(
        jsonDecode(jsonEncode(del.toJson())) as Map<String, dynamic>,
      );
      final remote = Tree();
      remote.applyInsert(ins);
      remote.applyDelete(revived);
      check(remote.render()).equals('');
      check(remote.length).equals(0);
    });
  });
}
