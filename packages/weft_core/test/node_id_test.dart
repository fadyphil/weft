library;

import 'package:checks/checks.dart';
import 'package:test/test.dart';
import 'package:weft_core/weft_core.dart';

void main() {
  const r1_1 = NodeID('r1', 1);
  const r1_2 = NodeID('r1', 2);
  const r2_1 = NodeID('r2', 1);
  group('NodeId', () {
    test('equal NodeIds are equal', () {
      const a = r1_1;
      const b = r1_1;
      check(a == b).equals(true);
      check(b == a).equals(true);
    });

    test('different node replicaIds are not equal', () {
      check(r1_1 == r2_1).equals(false);
    });

    test('different node counters are not equal', () {
      check(r1_1 == r1_2).equals(false);
    });

    test('root is equal itself', () {
      check(NodeID.root == NodeID('root', 0)).equals(true);
    });

    test('isRoot true only for root', () {
      check(NodeID.root.isRoot).equals(true);
      check(NodeID('root', 0).isRoot).equals(true);
      check(NodeID('root', 1).isRoot).equals(false);
      check(NodeID('r1', 0).isRoot).equals(false);
    });

    test('equal NodeIds have equal hash codes', () {
      const a = NodeID('r1', 1);
      const b = NodeID('r1', 1);
      check(a.hashCode).equals(b.hashCode);
    });

    test('NodeId can be used as a map key', () {
      final map = <NodeID, String>{r1_1: 'value'};
      check(map[r1_1]).equals('value');
      check(map[r1_2]).equals(null);
    });

    test('comparing to  non-NodeID returns false', () {
      check(r1_1 == 'not a NodeID').equals(false);
      check(r1_1 == 42).equals(false);
    });
  });

  group('NodeId compare', () {
    test('root sorts below everything', () {
      check(r1_1.compareTo(NodeID.root)).isGreaterThan(0);
    });

    test('same replica, but counter decides', () {
      check(r1_1.compareTo(r1_2)).isNegative;
    });

    test('different replicas, natural order', () {
      const a = NodeID('A', 1);
      const b = NodeID('B', 1);
      check(a.compareTo(b)).isNegative;
    });

    test('digit runs compare numerically', () {
      const a = NodeID('r10', 1);
      const b = NodeID('r9', 1);
      check(r2_1.compareTo(a)).isLessThan(0);
      check(b.compareTo(a)).isLessThan(0);
      check(a.compareTo(r2_1)).isGreaterThan(0);
    });

    test('leading zeros tie-break', () {
      check(r1_1.compareTo(const NodeID('r01', 1))).isLessThan(0);
      check(const NodeID('r01', 1).compareTo(const NodeID('r001', 1)))
          .isLessThan(0);
      check(const NodeID('r01', 1).compareTo(const NodeID('r001', 1)))
          .isLessThan(0);
    });

    test('prefix sort first', () {
      check(r1_1.compareTo(const NodeID('r1a', 1))).isLessThan(0);
      check(const NodeID('r1a', 1).compareTo(r1_1)).isGreaterThan(0);
    });
  });
}
