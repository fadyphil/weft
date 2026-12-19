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
