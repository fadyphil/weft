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
  check(first.tree.length).equals(expected.length);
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
  // G11 / O-11: three concurrent runs at one origin.
  Glados(any.int).test('non interleaving property', (seed) {
    final rng = Random(seed.abs());

    final len1 = 1 + rng.nextInt(4);
    final len2 = 1 + rng.nextInt(4);
    final len3 = 1 + rng.nextInt(4);

    final d1 = FugueDoc('r1');
    final d2 = FugueDoc('r2');
    final d3 = FugueDoc('r10');

    final ops = <Object>[];

    for (var i = 0; i < len1; i++) {
      ops.add(d1.localInsert(d1.tree.length, 'a'));
    }
    for (var i = 0; i < len2; i++) {
      ops.add(d2.localInsert(d2.tree.length, 'b'));
    }
    for (var i = 0; i < len3; i++) {
      ops.add(d3.localInsert(d3.tree.length, 'c'));
    }

    // R1 natural order: r1 < r2 < r10.
    final expected = ('a' * len1) + ('b' * len2) + ('c' * len3);

    checkReceivers(ops: ops, expected: expected, rng: rng);
  });

  // G12 / O-12: nested concurrent runs between A and B.
  Glados(any.int).test('nested concurrent runs between A and B (G12)', (seed) {
    final rng = Random(seed.abs());

    final lenC = 1 + rng.nextInt(4);
    final lenD = 1 + rng.nextInt(4);

    final base = FugueDoc('base');
    final a = base.localInsert(0, 'A');
    final b = base.localInsert(1, 'B');

    final c = FugueDoc('r1');
    final d = FugueDoc('r2');

    c.remoteInsert(a);
    c.remoteInsert(b);
    d.remoteInsert(a);
    d.remoteInsert(b);

    final ops = <Object>[a, b];

    for (var i = 0; i < lenC; i++) {
      ops.add(c.localInsert(1 + i, 'c'));
    }
    for (var i = 0; i < lenD; i++) {
      ops.add(d.localInsert(1 + i, 'd'));
    }

    // r1 < r2, so C's run renders inside B's gap before D's run.
    final expected = 'A' + ('c' * lenC) + ('d' * lenD) + 'B';

    checkReceivers(ops: ops, expected: expected, rng: rng);
  });
}
