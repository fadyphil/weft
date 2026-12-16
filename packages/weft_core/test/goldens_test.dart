library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:weft_core/weft_core.dart';

void main() {
  final dir = Directory('test/goldens');
  if (!dir.existsSync()) return;

  final files =
      dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  for (final file in files) {
    final g = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final id = g['id'] as String;

    test(id, () {
      // A fixture without confirmedBy/date is a draft, not a golden.
      expect(
        (g['confirmedBy'] as String?)?.isNotEmpty ?? false,
        isTrue,
        reason: '$id is a draft — Fady must confirm it',
      );
      expect(
        (g['date'] as String?)?.isNotEmpty ?? false,
        isTrue,
        reason: '$id is a draft — missing date',
      );

      final ops = <String, Object>{};
      for (final raw in g['ops'] as List) {
        final j = raw as Map<String, dynamic>;
        final opId = j['opId'] as String;
        ops[opId] = j['kind'] == 'ins'
            ? InsertOp.fromJson(j)
            : DeleteOp.fromJson(j);
      }

      final delivery =
          (g['delivery'] as List?)?.cast<String>() ?? ops.keys.toList();

      final tree = Tree();
      for (final opId in delivery) {
        final op = ops[opId]!;
        if (op is InsertOp) {
          tree.applyInsert(op);
        } else {
          tree.applyDelete(op as DeleteOp);
        }
      }

      expect(tree.render(), g['expected'], reason: '$id render');

      final expectedState = g['expectedState'] as List?;
      if (expectedState != null) {
        expect(
          tree.snapshot().map((s) => s.toJson()).toList(),
          expectedState,
          reason: '$id state',
        );
      }
    });
  }
}
