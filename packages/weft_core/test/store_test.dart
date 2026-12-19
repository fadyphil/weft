library;

import 'dart:convert';

import 'package:checks/checks.dart';
import 'package:test/test.dart';
import 'package:weft_core/weft_core.dart';

void main() {
  const ins = InsertOp(
    opId: 'r1:0',
    id: NodeID('r1', 0),
    value: 'A',
    parent: NodeID.root,
    side: NodeSide.right,
  );
  const del = DeleteOp(opId: 'r1:1', target: NodeID('r1', 0));
  const ins2 = InsertOp(
    opId: 'r1:2',
    id: NodeID('r1', 1),
    value: 'B',
    parent: NodeID('r1', 0),
    side: NodeSide.right,
  );

  group('MemoryStore', () {
    test('empty store returns empty log', () async {
      final store = MemoryStore();
      check((await store.readLog()).length).equals(0);
    });

    test('append order is preserved', () async {
      final store = MemoryStore();
      await store.append(ins);
      await store.append(del);
      await store.append(ins2);

      final log = await store.readLog();
      check(log.length).equals(3);
      check(log[0]).equals(ins);
      check(log[1]).equals(del);
      check(log[2]).equals(ins2);
    });

    test('log survives a JSON round-trip through Op.fromJson', () async {
      final store = MemoryStore();
      final ops = <Op>[ins, del, ins2];
      for (final op in ops) {
        await store.append(op);
      }

      final log = await store.readLog();
      final encoded = jsonEncode(log.map((o) => o.toJson()).toList());
      final decoded = (jsonDecode(encoded) as List)
          .map((j) => Op.fromJson(j as Map<String, dynamic>))
          .toList();

      check(decoded.length).equals(ops.length);
      for (var i = 0; i < ops.length; i++) {
        check(decoded[i]).equals(ops[i]);
      }
    });

    test('mutating the returned log does not touch the store', () async {
      final store = MemoryStore();
      await store.append(ins);

      final log = await store.readLog();
      log.clear();
      log.add(del);

      final again = await store.readLog();
      check(again.length).equals(1);
      check(again[0]).equals(ins);
    });

    test(
      'store is dumb: duplicates are appended, dedup is the boundary\'s job',
      () async {
        final store = MemoryStore();
        await store.append(ins);
        await store.append(ins);
        check((await store.readLog()).length).equals(2);
      },
    );
  });

  group('Op.fromJson dispatch', () {
    test('rejects an unknown kind', () {
      final j = ins.toJson()..['kind'] = 'xxx';
      check(() => Op.fromJson(j)).throws<ArgumentError>();
    });
  });
}
