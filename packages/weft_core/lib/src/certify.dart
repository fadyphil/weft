// library;

// import 'node_id.dart';
// import 'op.dart';

// /// The verdict of the R9 certifier: whether [renderSeq] is the unique valid
// /// render of its history, and the first violated clause when it is not.
// class RenderCertificate {
//   const RenderCertificate._({required this.ok, this.clause});

//   /// The certificate for a render that is the unique valid render of its
//   /// history.
//   static const RenderCertificate valid = RenderCertificate._(ok: true);

//   /// The render is not valid; [clause] names the first violated rule.
//   factory RenderCertificate.violated(String clause) =>
//       RenderCertificate._(ok: false, clause: clause);

//   /// Whether the certified render is valid.
//   final bool ok;

//   /// The first violated clause when [ok] is false, otherwise null.
//   final String? clause;

//   @override
//   String toString() => ok ? 'ok' : 'violated($clause)';
// }

// /// One node of the mini-renderer tree. Structurally mirrors [FugueNode] but
// /// is deliberately separate: the certifier builds its own tree so a bug in
// /// the engine's traversal cannot hide in the oracle.
// class _CertNode {
//   _CertNode(this.id);

//   final NodeID id;
//   String? value; // deleted nodes keep their value referenceable
//   bool isDeleted = false;
//   _CertNode? parent;
//   bool side = false; // true = left child, false = right child
//   final leftChildren = <_CertNode>[];
//   final rightChildren = <_CertNode>[];
// }

// /// The mini-renderer. Implements R2 (placement), R3 (sibling order), R5
// /// (tombstones) and R8 (fixpoint buffer retry) from docs/core/RULES.md; the
// /// render (R4) is the depth-first in-order traversal, and state equality
// /// (docs/core/RULES.md, "State equality") lists the nodes sorted by R1.
// class _CertRenderer {
//   final root = _CertNode(NodeID.root);
//   final Map<NodeID, _CertNode> byId = {};
//   final Map<NodeID, NodeID?> leftByNode = {};
//   final Set<String> appliedOpIds = {};
//   final Map<NodeID, List<Op>> buffer = {};

//   /// Set to `R1` (ORDER.md §1.4) when the history contains a protocol error:
//   /// two nodes with the same [NodeID] but different op ids.
//   String? violation;

//   _CertRenderer() {
//     root.isDeleted = true;
//     byId[NodeID.root] = root;
//   }

//   _CertNode? find(NodeID id) => byId[id];

//   void apply(Op op) {
//     if (appliedOpIds.contains(op.opId)) return; // R6
//     switch (op.kind) {
//       case OpKind.ins:
//         _applyInsert(op);
//       case OpKind.del:
//         _applyDelete(op);
//     }
//   }

//   /// R8 fixpoint: apply + retry the buffer until nothing progresses.
//   void applyAll(Iterable<Op> history) {
//     for (final op in history) apply(op);
//     var progressed = true;
//     while (progressed && buffer.isNotEmpty) {
//       progressed = false;
//       final ready = buffer.entries.where((e) => find(e.key) != null).toList();
//       for (final e in ready) {
//         buffer.remove(e.key);
//         for (final op in e.value) apply(op);
//         progressed = true;
//       }
//     }
//   }

//   void _applyInsert(Op op) {
//     final origin = find(op.leftOrigin!);
//     if (origin == null) {
//       buffer.putIfAbsent(op.leftOrigin!, () => []).add(op); // R7
//       return;
//     }
//     if (op.id!.r == 'root') {
//       violation ??= 'R1'; // ORDER.md §1.1: 'root' is reserved
//       return;
//     }
//     if (byId.containsKey(op.id!)) {
//       violation ??= 'R1';
//       return;
//     }
//     final node = _CertNode(op.id!);
//     node.value = op.value;
//     if (op.side != null) {
//       node.side = op.side == 'L';
//       node.parent = (node.side && origin.rightChildren.isNotEmpty)
//           ? origin.rightChildren[0]
//           : origin;
//     } else {
//       _attach(node, origin); // R2
//     }
//     _insertSiblings(node); // R3
//     byId[node.id] = node;
//     leftByNode[node.id] = op.leftOrigin;
//     appliedOpIds.add(op.opId);
//   }

//   void _applyDelete(Op op) {
//     final target = find(op.target!);
//     if (target == null) {
//       buffer.putIfAbsent(op.target!, () => []).add(op); // R7
//       return;
//     }
//     target.isDeleted = true; // R5
//     appliedOpIds.add(op.opId);
//   }

//   /// R2 placement: right child of the origin when it has none, otherwise a
//   /// left child of the rightOrigin.
//   void _attach(_CertNode node, _CertNode origin) {
//     final hasRight = origin.rightChildren.isNotEmpty;
//     node.parent =
//         hasRight ? _leftmostDescendant(origin.rightChildren[0]) : origin;
//     node.side = hasRight;
//   }

//   _CertNode _leftmostDescendant(_CertNode n) {
//     var d = n;
//     while (d.leftChildren.isNotEmpty) d = d.leftChildren.first;
//     return d;
//   }

//   /// R3: same-side siblings ascending by NodeID (R1).
//   void _insertSiblings(_CertNode node) {
//     final parent = node.parent!;
//     final siblings = node.side ? parent.leftChildren : parent.rightChildren;
//     var i = 0;
//     while (i < siblings.length && siblings[i].id.compareTo(node.id) < 0) {
//       i++;
//     }
//     siblings.insert(i, node);
//   }

//   /// R4: depth-first in-order; tombstones are traversed and contribute no
//   /// value.
//   String _render() {
//     final buf = StringBuffer();
//     void visit(_CertNode n) {
//       for (final c in n.leftChildren) visit(c);
//       if (!n.isDeleted && n.value != null) buf.write(n.value);
//       for (final c in n.rightChildren) visit(c);
//     }

//     visit(root);
//     return buf.toString();
//   }

//   /// State equality: the set of live and tombstoned nodes, sorted by the R1
//   /// order (docs/core/RULES.md, "State equality").
//   List<SnapshotEntry> _state() {
//     final nodes = byId.values.where((n) => n != root).toList()
//       ..sort((a, b) => a.id.compareTo(b.id));
//     return [
//       for (final n in nodes)
//         SnapshotEntry(
//           id: n.id,
//           leftOrigin: leftByNode[n.id],
//           value: n.value,
//           isDeleted: n.isDeleted,
//         ),
//     ];
//   }
// }

// /// R9 — decides, from [history] alone, whether [renderSeq] is the unique
// /// valid render of that history under R1–R4
// /// (docs/core/RULES.md, "R9 — Certifier predicate").
// ///
// /// [canonicalState] is the canonical state of the same history (state
// /// equality); it is part of the verdict.
// RenderCertificate validRender(
//   List<Op> history,
//   String renderSeq,
//   List<SnapshotEntry> canonicalState,
// ) {
//   final renderer = _CertRenderer();
//   renderer.applyAll(history);
//   if (renderer.violation != null)
//     return RenderCertificate.violated(renderer.violation!);
//   if (renderer._render() != renderSeq) return RenderCertificate.violated('R4');
//   final expectedState = renderer._state();
//   if (expectedState.length != canonicalState.length) {
//     return RenderCertificate.violated('R9');
//   }
//   for (var i = 0; i < expectedState.length; i++) {
//     if (expectedState[i] != canonicalState[i])
//       return RenderCertificate.violated('R9');
//   }
//   return RenderCertificate.valid;
// }

library;

import 'node_id.dart';
import 'op.dart';
import 'tree.dart' show TreeSnapshot;

/// R9 — the certifier predicate. An independent mini-renderer that decides,
/// from an op history alone, whether an engine-reported render and canonical
/// state are the unique valid outcome under R1–R5. Never calls Tree's
/// traversal — independence is the entire point.
///
/// Deliberately simple (recursive walk, linear scans): a test oracle for
/// small histories — goldens and cage sweeps — not a production engine.

class RenderCertificate {
  const RenderCertificate._({required this.ok, this.clause});

  static const RenderCertificate valid = RenderCertificate._(ok: true);

  factory RenderCertificate.violated(String clause) =>
      RenderCertificate._(ok: false, clause: clause);

  final bool ok;
  final String? clause;

  @override
  String toString() => ok ? 'ok' : 'violated($clause)';
}

/// Verdict for [render] and [state] against [history].
/// Clauses: R1 (identity/protocol), R4 (render), R9 (state equality).
RenderCertificate certify(
  List<Op> history,
  String render,
  List<TreeSnapshot> state,
) {
  final renderer = _MiniRenderer();
  renderer.applyAll(history);
  if (renderer.violation != null) {
    return RenderCertificate.violated(renderer.violation!);
  }
  if (renderer.render() != render) return RenderCertificate.violated('R4');

  final expected = renderer.state();
  if (expected.length != state.length) return RenderCertificate.violated('R9');
  for (var i = 0; i < expected.length; i++) {
    if (expected[i] != state[i]) return RenderCertificate.violated('R9');
  }
  return RenderCertificate.valid;
}

class _CertNode {
  _CertNode(this.id, this.value, this.parent, this.side);

  final NodeID id;
  final String value;
  final NodeID parent;
  final NodeSide side;
  bool isDeleted = false;
  final List<_CertNode> left = [];
  final List<_CertNode> right = [];
}

class _MiniRenderer {
  _MiniRenderer() {
    _byId[NodeID.root] = _CertNode(NodeID.root, '', NodeID.root, NodeSide.right)
      ..isDeleted = true; // the root never renders
  }

  final Map<NodeID, _CertNode> _byId = {};
  final Set<String> _applied = {}; // R6: dedup by opId, not NodeID
  final List<Op> _pending = []; // R7: never drop
  String? violation;

  void applyAll(List<Op> history) {
    for (final op in history) {
      _apply(op);
    }
    // R8: retry until a full pass applies nothing.
    var progressed = true;
    while (progressed) {
      progressed = false;
      final ready = _pending.where(_resolves).toList();
      for (final op in ready) {
        _pending.remove(op);
        _apply(op);
        progressed = true;
      }
    }
  }

  bool _resolves(Op op) => switch (op) {
    InsertOp() => _byId.containsKey(op.parent),
    DeleteOp() => _byId.containsKey(op.target),
  };

  void _apply(Op op) {
    if (_applied.contains(op.opId)) return; // R6
    switch (op) {
      case InsertOp():
        _insert(op);
      case DeleteOp():
        final target = _byId[op.target];
        if (target == null) {
          _pending.add(op); // R7
          return;
        }
        target.isDeleted = true; // R5: re-delete is a no-op
        _applied.add(op.opId);
    }
  }

  void _insert(InsertOp op) {
    if (op.id.replicaID == 'root') {
      violation ??= 'R1'; // reserved replica
      return;
    }
    if (_byId.containsKey(op.id)) {
      violation ??= 'R1'; // same NodeID, different opId (R6 caught equals)
      return;
    }
    final parent = _byId[op.parent];
    if (parent == null) {
      _pending.add(op); // R7
      return;
    }
    final node = _CertNode(op.id, op.value, op.parent, op.side);
    final siblings = op.side == NodeSide.left ? parent.left : parent.right;
    // R3: ascending by NodeID.
    final at = siblings.indexWhere((s) => s.id.compareTo(op.id) > 0);
    siblings.insert(at == -1 ? siblings.length : at, node);
    _byId[op.id] = node;
    _applied.add(op.opId);
  }

  String render() {
    final buf = StringBuffer();
    void walk(_CertNode n) {
      for (final c in n.left) {
        walk(c);
      }
      if (!n.isDeleted) buf.write(n.value); // R4: tombstones traversed, silent
      for (final c in n.right) {
        walk(c);
      }
    }

    walk(_byId[NodeID.root]!);
    return buf.toString();
  }

  List<TreeSnapshot> state() {
    final nodes = _byId.values.where((n) => !n.id.isRoot).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return [
      for (final n in nodes)
        TreeSnapshot(
          id: n.id,
          parent: n.parent,
          side: n.side,
          value: n.value,
          isDeleted: n.isDeleted,
        ),
    ];
  }
}

/// The canonical state the independent renderer derives from [history].
/// Throws StateError if the history contains a protocol violation.
List<TreeSnapshot> certifiedState(List<Op> history) {
  final renderer = _MiniRenderer();
  renderer.applyAll(history);
  if (renderer.violation != null) {
    throw StateError('protocol violation: ${renderer.violation}');
  }
  return renderer.state();
}
