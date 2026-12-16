library;

import 'dart:convert';
import 'dart:io';

import 'package:checks/checks.dart';
import 'package:collection/collection.dart';
import 'package:test/test.dart';
import 'package:weft_core/weft_core.dart';

void main() {
  group('certifier golden sweep', () {
    final dir = Directory('test/goldens');
    if (!dir.existsSync()) {
      throw StateError('test/goldens missing — run from the package root');
    }
    final files =
        dir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.json'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));

    const deepEquals = DeepCollectionEquality();

    for (final file in files) {
      final g = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final id = g['id'] as String;

      test('$id certifies', () {
        final byId = <String, Op>{};
        for (final raw in g['ops'] as List) {
          final op = Op.fromJson(raw as Map<String, dynamic>);
          byId[op.opId] = op;
        }
        final delivery =
            (g['delivery'] as List?)?.cast<String>() ?? byId.keys.toList();
        final history = [for (final opId in delivery) byId[opId]!];

        final expectedState = g['expectedState'] as List?;
        if (expectedState == null)
          throw StateError('$id missing expectedState');
        final cert = certify(
          history,
          g['expected'] as String,
          // reuse the engine's data class for parsing only — the certifier
          // derived its own state independently
          [
            for (final s in expectedState)
              TreeSnapshot.fromJson(s as Map<String, dynamic>),
          ],
        );
        check(cert.toString()).equals('ok');

        // R9 worked example: the certifier takes history, not delivery.
        final reversed = certify(
          history.reversed.toList(),
          g['expected'] as String,
          [
            for (final s in expectedState)
              TreeSnapshot.fromJson(s as Map<String, dynamic>),
          ],
        );
        check(reversed.ok).equals(true);

        // cross-check: certifier state == golden state, key order irrelevant
        final certState = certifiedState(history)
            .map((s) => s.toJson())
            .toList();
        check(deepEquals.equals(certState, expectedState)).equals(true);
        check(deepEquals.equals(certState, expectedState)).equals(true);
      });
    }
  });

  group('certifier rejects', () {
    const a = InsertOp(
      opId: 'r1:0',
      id: NodeID('r1', 0),
      value: 'A',
      parent: NodeID.root,
      side: NodeSide.right,
    );
    const b = InsertOp(
      opId: 'r1:1',
      id: NodeID('r1', 1),
      value: 'B',
      parent: NodeID('r1', 0),
      side: NodeSide.right,
    );
    final history = <Op>[a, b];
    final goodState = [
      TreeSnapshot(
        id: NodeID('r1', 0),
        parent: NodeID.root,
        side: NodeSide.right,
        value: 'A',
        isDeleted: false,
      ),
      TreeSnapshot(
        id: NodeID('r1', 1),
        parent: NodeID('r1', 0),
        side: NodeSide.right,
        value: 'B',
        isDeleted: false,
      ),
    ];

    test('empty history certifies empty', () {
      check(certify([], '', []).ok).equals(true);
    });

    test('wrong render -> R4', () {
      final cert = certify(history, 'BA', goodState);
      check(cert.ok).equals(false);
      check(cert.clause).equals('R4');
    });

    test('wrong state -> R9', () {
      final flipped = [
        TreeSnapshot(
          id: NodeID('r1', 0),
          parent: NodeID.root,
          side: NodeSide.right,
          value: 'A',
          isDeleted: true,
        ),
        goodState[1],
      ];
      final cert = certify(history, 'AB', flipped);
      check(cert.ok).equals(false);
      check(cert.clause).equals('R9');
    });

    test('same NodeID, different opId -> R1', () {
      const conflicting = InsertOp(
        opId: 'r9:0',
        id: NodeID('r1', 0),
        value: 'X',
        parent: NodeID.root,
        side: NodeSide.right,
      );
      final cert = certify([a, conflicting], 'A', [goodState[0]]);
      check(cert.ok).equals(false);
      check(cert.clause).equals('R1');
    });

    test('reserved replica root -> R1', () {
      const bad = InsertOp(
        opId: 'root:0',
        id: NodeID('root', 5),
        value: 'X',
        parent: NodeID.root,
        side: NodeSide.right,
      );
      check(certify([bad], '', []).clause).equals('R1');
    });

    test('duplicate opId delivery still certifies (R6)', () {
      check(certify([a, b, a, b], 'AB', goodState).ok).equals(true);
    });
  });
}
