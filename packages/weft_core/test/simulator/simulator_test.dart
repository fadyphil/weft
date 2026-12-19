@Tags(['simulator'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:checks/checks.dart';
import 'package:test/test.dart';
import 'package:weft_core/weft_core.dart';

/// Seeded multi-replica simulation through the public API only.
///
/// Each seed drives blind local edits on 2–3 replicas, then delivers the
/// full op set shuffled (causal violations included), with duplicate
/// delivery, as JSON round-tripped copies — the wire format. Every author
/// and fresh observers must render identical text. The seed is in the test
/// name, so a failure replays by running that one test.
///
/// Tag-gated: excluded from the default suite, run by `just sim` and the
/// CI simulator step. `WEFT_SIM_SEEDS` sets the seed count (default 100).
void main() {
  for (var seed = 0; seed < _seedCount(); seed++) {
    test(
      'simulator seed $seed: replicas and observers converge',
      () => _runSeed(seed),
    );
  }
}

int _seedCount() {
  final parsed = int.tryParse(Platform.environment['WEFT_SIM_SEEDS'] ?? '');
  return (parsed == null || parsed <= 0) ? 100 : parsed;
}

void _runSeed(int seed) {
  final rng = Random(seed);
  final replicaCount = 2 + rng.nextInt(2);
  final docs = [for (var i = 0; i < replicaCount; i++) FugueDoc('r${i + 1}')];
  final ops = <Op>[];

  final rounds = 4 + rng.nextInt(3);
  for (var round = 0; round < rounds; round++) {
    for (final doc in docs) {
      final edits = 1 + rng.nextInt(3);
      for (var edit = 0; edit < edits; edit++) {
        final len = doc.render().runes.length;
        if (len == 0 || rng.nextDouble() < 0.7) {
          final value = String.fromCharCode(97 + rng.nextInt(26));
          ops.add(doc.localInsert(rng.nextInt(len + 1), value));
        } else {
          ops.add(doc.localDelete(rng.nextInt(len)));
        }
      }
    }
  }

  for (final doc in docs) {
    _deliverAll(doc, ops, rng);
  }
  final expected = docs.first.render();
  for (final doc in docs) {
    check(doc.render()).equals(expected);
  }

  for (var trial = 0; trial < 2; trial++) {
    final observer = FugueDoc('obs$trial');
    _deliverAll(observer, ops, rng);
    check(observer.render()).equals(expected);
  }
}

void _deliverAll(FugueDoc doc, List<Op> ops, Random rng) {
  final delivery = <Op>[
    for (final op in ops) ...[op, if (rng.nextBool()) op],
  ]..shuffle(rng);
  for (final op in delivery) {
    _deliver(doc, op);
  }
}

void _deliver(FugueDoc doc, Op op) {
  final wire = Op.fromJson(
    jsonDecode(jsonEncode(op.toJson())) as Map<String, dynamic>,
  );
  switch (wire) {
    case InsertOp insert:
      doc.remoteInsert(insert);
    case DeleteOp delete:
      doc.remoteDelete(delete);
  }
}
