library;

import 'op.dart';
import 'node_id.dart';

/// Fugue tree (Weidner & Kleppmann, "The Art of the Fugue", Algorithm 1).
///
/// Key rule: the replica that CREATES an insert decides `parent` + `side`
/// from its local tree and puts them in the op. Receivers NEVER recompute
/// them — they only insert into the recorded parent's sibling list, sorted
/// by ID. That is what makes all replicas converge regardless of delivery
/// order.
///
/// Requires NodeID: value ==/hashCode, a total-order compareTo, NodeID.root.

class TreeNode {
  final NodeID id;
  final String value;
  final NodeID parent;
  final NodeSide side;
  bool _isDeleted;

  final List<TreeNode> _leftChildren = [];
  final List<TreeNode> _rightChildren = [];

  bool get isDeleted => _isDeleted;

  TreeNode._({
    required this.id,
    required this.value,
    required this.parent,
    required this.side,
    this._isDeleted = false,
  });
}

class TreeSnapshot({
  required final NodeID id,
  required final NodeID parent,
  required final NodeSide side,
  required final String value,
  required final bool isDeleted,
}) {
  Map<String, dynamic> toJson() => {
    "id": id.toJson(),
    "parent": parent.toJson(),
    "side": side == NodeSide.left ? 'L' : 'R',
    "value": value,
    "isDeleted": isDeleted,
  };

  factory TreeSnapshot.fromJson(Map<String, dynamic> json) {
    return TreeSnapshot(
      id: NodeID.fromJson(json["id"] as Map<String, dynamic>),
      parent: NodeID.fromJson(json["parent"] as Map<String, dynamic>),
      side: switch (json['side']) {
        'L' => NodeSide.left,
        'R' => NodeSide.right,
        _ => throw ArgumentError.value(json['side'], 'side', 'expected L or R'),
      },
      value: json["value"] as String,
      isDeleted: json["isDeleted"] as bool,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TreeSnapshot &&
      id == other.id &&
      parent == other.parent &&
      side == other.side &&
      value == other.value &&
      isDeleted == other.isDeleted;

  @override
  int get hashCode => Object.hash(id, parent, side, value, isDeleted);
}

class Tree {
  final TreeNode root;

  /// Maintained ONLY by _attach (+1) and _tombstone (−1).
  int _visibleLength = 0;
  final Map<NodeID, TreeNode> _nodes = {};
  final Map<NodeID, InsertOp> _pendingInserts = {};
  final Set<NodeID> _pendingDeletes = {};

  Tree()
    : root = TreeNode._(
        id: NodeID.root,
        value: '',
        parent: NodeID.root,
        side: NodeSide.right,
        isDeleted: true,
      ) {
    _nodes[NodeID.root] = root;
  }

  /// Number of visible (non-deleted) characters. O(1).
  int get length => _visibleLength;

  /// The node with [id], or null if not yet delivered.
  TreeNode? findNode(NodeID id) => _nodes[id];

  /// Inserts [value] at visible [index]; returns the insert op to broadcast.
  InsertOp insert({
    required int index,
    required String value,
    required NodeID id,
    required String opId,
  }) {
    _checkInsertArgs(index, id);
    final leftOrigin = _leftOriginFor(index);
    final (parent, side) = _placementAfter(leftOrigin);
    final op = InsertOp(
      opId: opId,
      id: id,
      value: value,
      parent: parent.id,
      side: side,
    );
    applyInsert(op);
    return op;
  }

  /// Deletes the visible character at [index]; returns the delete op to broadcast.
  DeleteOp delete({required int index, required String opId}) {
    final node = nodeAtIndex(index);
    if (node == null) throw RangeError.range(index, 0, length - 1);
    final op = DeleteOp(opId: opId, target: node.id);
    applyDelete(op);
    return op;
  }

  /// Applies an insert (local or remote). Follows the op's recorded placement,
  /// never re-decides. Buffers it if the parent hasn't arrived yet.
  void applyInsert(InsertOp op) {
    if (_nodes.containsKey(op.id)) return;
    final parent = _nodes[op.parent];
    if (parent == null) {
      _pendingInserts[op.id] = op;
      return;
    }
    _attach(op, parent);
    _drainPending();
  }

  /// Tombstones the node with [id]. Buffers if the node hasn't arrived yet.
  void applyDelete(DeleteOp op) {
    final node = _nodes[op.target];
    if (node == null) {
      _pendingDeletes.add(op.target);
      return;
    }
    _tombstone(node);
  }

  List<TreeSnapshot> snapshot() {
    final List<TreeSnapshot> snapshots = [
      for (final node in _traverse())
        if (!node.id.isRoot)
          TreeSnapshot(
            id: node.id,
            parent: node.parent,
            side: node.side,
            value: node.value,
            isDeleted: node._isDeleted,
          ),
    ];
    snapshots.sort((a, b) => a.id.compareTo(b.id));
    return snapshots;
  }

  void _checkInsertArgs(int index, NodeID id) {
    if (_nodes.containsKey(id)) {
      throw ArgumentError.value(id, 'id', 'already exists in this tree');
    }
    if (index < 0 || index > length) throw RangeError.range(index, 0, length);
  }

  // Safe: _checkInsertArgs guarantees index <= length.
  TreeNode _leftOriginFor(int index) {
    return index == 0 ? root : nodeAtIndex(index - 1)!;
  }

  (TreeNode, NodeSide) _placementAfter(TreeNode leftOrigin) {
    if (leftOrigin._rightChildren.isEmpty) return (leftOrigin, NodeSide.right);
    final successor = _leftmostDescendant(leftOrigin._rightChildren.first);
    return (successor, NodeSide.left);
  }

  void _attach(InsertOp op, TreeNode parent) {
    if (_nodes.containsKey(op.id)) return;
    final node = TreeNode._(
      id: op.id,
      value: op.value,
      parent: op.parent,
      side: op.side,
    );
    final siblings = op.side == NodeSide.left
        ? parent._leftChildren
        : parent._rightChildren;
    var i = 0;
    while (i < siblings.length && siblings[i].id.compareTo(op.id) < 0) {
      i++;
    }
    siblings.insert(i, node);
    _nodes[op.id] = node;
    _visibleLength++;
  }

  void _drainPending() {
    var progress = true;
    while (progress) {
      final appliedInserts = _applyReadyInserts();
      final appliedDeletes = _applyReadyDeletes();
      progress = appliedInserts || appliedDeletes;
    }
  }

  bool _applyReadyInserts() {
    final ready = _pendingInserts.values
        .where((op) => _nodes.containsKey(op.parent))
        .toList();
    for (final op in ready) {
      _pendingInserts.remove(op.id);
      _attach(op, _nodes[op.parent]!);
    }
    return ready.isNotEmpty;
  }

  bool _applyReadyDeletes() {
    final ready = _pendingDeletes.where(_nodes.containsKey).toList();
    for (final id in ready) {
      _pendingDeletes.remove(id);
      _tombstone(_nodes[id]!);
    }
    return ready.isNotEmpty;
  }

  /// The document text: visible values in traversal order.
  String render() {
    final buf = StringBuffer();
    for (final n in _traverse()) {
      if (!n.isDeleted) buf.write(n.value);
    }
    return buf.toString();
  }

  /// The visible node at [index], or null if out of range.
  TreeNode? nodeAtIndex(int index) {
    if (index < 0) return null;
    var i = 0;
    for (final n in _traverse()) {
      if (n.isDeleted) continue;
      if (i == index) return n;
      i++;
    }
    return null;
  }

  TreeNode _leftmostDescendant(TreeNode n) {
    while (n._leftChildren.isNotEmpty) {
      n = n._leftChildren.first;
    }
    return n;
  }

  /// In-order walk (left children, node, right children), including
  /// tombstones. Iterative on purpose: sequential typing builds a chain as
  /// deep as the document is long, so recursion would overflow the stack.
  Iterable<TreeNode> _traverse() sync* {
    final stack = <(TreeNode, bool)>[(root, false)];
    while (stack.isNotEmpty) {
      final (node, visitValue) = stack.removeLast();
      if (visitValue) {
        yield node;
        continue;
      }
      for (final c in node._rightChildren.reversed) {
        stack.add((c, false));
      }
      stack.add((node, true));
      for (final c in node._leftChildren.reversed) {
        stack.add((c, false));
      }
    }
  }

  void _tombstone(TreeNode node) {
    if (node._isDeleted) return;
    node._isDeleted = true;
    _visibleLength--;
  }
}
