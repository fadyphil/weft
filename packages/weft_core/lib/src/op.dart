library;

import 'package:meta/meta.dart';

import 'node_id.dart';

enum NodeSide { left, right }

/// Base for the two primitive ops. Sealed: the only ops are InsertOp and
/// DeleteOp, so a switch over Op is exhaustive — no else branch needed.
@immutable
sealed class Op {
  final String opId;

  const Op({required this.opId});

  Map<String, dynamic> toJson();

  factory Op.fromJson(Map<String, dynamic> json) {
    return switch (json['kind']) {
      'ins' => InsertOp.fromJson(json),
      'del' => DeleteOp.fromJson(json),
      _ => throw ArgumentError.value(
        json['kind'],
        'kind',
        'expected ins or del',
      ),
    };
  }
}

final class InsertOp extends Op {
  final NodeID id;
  final String value;
  final NodeID parent;
  final NodeSide side;

  const InsertOp({
    required this.id,
    required this.value,
    required this.parent,
    required this.side,
    required super.opId,
  });

  @override
  Map<String, dynamic> toJson() => {
    'v': 2,
    'kind': 'ins',
    'id': id.toJson(),
    'parent': parent.toJson(),
    'side': side == NodeSide.left ? 'L' : 'R',
    'value': value,
    'opId': opId,
  };

  factory InsertOp.fromJson(Map<String, dynamic> json) {
    if (json['v'] != 2) {
      throw ArgumentError.value(json['v'], 'v', 'unsupported schema version');
    }
    if (json['kind'] != 'ins') {
      throw ArgumentError.value(json['kind'], 'kind', 'expected ins');
    }
    return InsertOp(
      id: NodeID.fromJson(json['id'] as Map<String, dynamic>),
      parent: NodeID.fromJson(json['parent'] as Map<String, dynamic>),
      side: switch (json['side']) {
        'L' => NodeSide.left,
        'R' => NodeSide.right,
        _ => throw ArgumentError.value(json['side'], 'side', 'expected L or R'),
      },
      value: json['value'] as String,
      opId: json['opId'] as String,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is InsertOp &&
      id == other.id &&
      value == other.value &&
      parent == other.parent &&
      side == other.side &&
      opId == other.opId;

  @override
  int get hashCode => Object.hash(id, value, parent, side, opId);
}

final class DeleteOp extends Op {
  final NodeID target;

  const DeleteOp({required super.opId, required this.target});

  @override
  Map<String, dynamic> toJson() => {
    'v': 2,
    'kind': 'del',
    'opId': opId,
    'target': target.toJson(),
  };

  factory DeleteOp.fromJson(Map<String, dynamic> json) {
    if (json['v'] != 2) {
      throw ArgumentError.value(json['v'], 'v', 'unsupported schema version');
    }
    if (json['kind'] != 'del') {
      throw ArgumentError.value(json['kind'], 'kind', 'expected del');
    }
    return DeleteOp(
      opId: json['opId'] as String,
      target: NodeID.fromJson(json['target'] as Map<String, dynamic>),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DeleteOp && opId == other.opId && target == other.target;

  @override
  int get hashCode => Object.hash(opId, target);
}
