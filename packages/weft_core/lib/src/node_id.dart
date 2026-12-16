library;

import 'package:meta/meta.dart';

@immutable
class NodeID implements Comparable<NodeID> {
  static const NodeID root = NodeID('root', 0);

  final String replicaID;
  final int counter;

  const NodeID(this.replicaID, this.counter);

  bool get isRoot => this == root;

  @override
  bool operator ==(Object other) {
    if (other is! NodeID) return false;
    return (other.replicaID == replicaID && other.counter == counter);
  }

  @override
  int get hashCode => Object.hash(replicaID, counter);

  @override
  int compareTo(NodeID other) {
    if (isRoot && other.isRoot) return 0;
    if (isRoot) return -1;
    if (other.isRoot) return 1;

    final replicaComparison = compareReplicaID(replicaID, other.replicaID);
    if (replicaComparison != 0) {
      return replicaComparison;
    }

    return counter.compareTo(other.counter);
  }

  static int compareReplicaID(String a, String b) {
    var i = 0;
    var j = 0;

    while (i < a.length && j < b.length) {
      final codeA = a.codeUnitAt(i);
      final codeB = b.codeUnitAt(j);

      final aIsDigit = _isAsciiDigit(codeA);
      final bIsDigit = _isAsciiDigit(codeB);

      if (aIsDigit && bIsDigit) {
        final endA = _endOfDigitRun(a, i);
        final endB = _endOfDigitRun(b, j);

        final digitComparison = _compareDigitRuns(
          a.substring(i, endA),
          b.substring(j, endB),
        );

        if (digitComparison != 0) {
          return digitComparison;
        }

        i = endA;
        j = endB;
        continue;
      }

      if (codeA != codeB) {
        return codeA.compareTo(codeB);
      }

      i++;
      j++;
    }

    return a.length.compareTo(b.length);
  }

  static bool _isAsciiDigit(int codeUnit) {
    return codeUnit >= 0x30 && codeUnit <= 0x39;
  }

  static int _endOfDigitRun(String s, int start) {
    var i = start;

    while (i < s.length && _isAsciiDigit(s.codeUnitAt(i))) {
      i++;
    }

    return i;
  }

  static int _compareDigitRuns(String a, String b) {
    var aStart = 0;
    var bStart = 0;

    while (aStart < a.length - 1 && a.codeUnitAt(aStart) == 0x30) {
      aStart++;
    }

    while (bStart < b.length - 1 && b.codeUnitAt(bStart) == 0x30) {
      bStart++;
    }

    final significantLengthA = a.length - aStart;
    final significantLengthB = b.length - bStart;

    if (significantLengthA != significantLengthB) {
      return significantLengthA.compareTo(significantLengthB);
    }

    for (var i = 0; i < significantLengthA; i++) {
      final comparison = a
          .codeUnitAt(aStart + i)
          .compareTo(b.codeUnitAt(bStart + i));

      if (comparison != 0) {
        return comparison;
      }
    }

    return a.length.compareTo(b.length);
  }

  Map<String, dynamic> toJson() => {'r': replicaID, 'c': counter};

  factory NodeID.fromJson(Map<String, dynamic> json) =>
      NodeID(json['r'] as String, json['c'] as int);
}
