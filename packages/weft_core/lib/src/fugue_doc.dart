library;

import 'node_id.dart';

import 'op.dart';

import 'tree.dart';

/// One replica's view of a collaborative document.
///
/// Local edits mint ops whose placement this replica decides; remote ops
/// are merged by following each op's recorded placement, never by
/// re-deciding it. [render] is the only source of visible text.
class FugueDoc {
  /// The underlying Fugue tree holding every inserted node.
  final Tree tree = Tree();
  int _opCounter = 0;
  int _elemCounter = 0;
  final Set<String> _ops = {};

  /// The replica identifier stamped on locally minted [NodeID]s.
  final String replica;

  /// Creates a document owned by [replica].
  ///
  /// Throws an [ArgumentError] if [replica] is empty, contains
  /// non-printable or non-ASCII characters, or is the reserved
  /// `root` sentinel.
  FugueDoc(this.replica) {
    if (replica == 'root') {
      throw ArgumentError.value(
        replica,
        'replicaId',
        "reserved: 'root' is the NodeID sentinel",
      );
    }
    if (replica.isEmpty || replica.codeUnits.any((c) => c < 0x20 || c > 0x7E)) {
      throw ArgumentError.value(replica, 'replica', 'must be printable ASCII');
    }
  }

  /// Mints and applies a local insert of one rune at visible [index].
  ///
  /// Decides the new node's placement from the local tree and returns
  /// the op to broadcast. Throws an [ArgumentError] unless [value] is
  /// exactly one rune, and a [RangeError] if [index] is out of bounds.
  InsertOp localInsert(int index, String value) {
    if (value.runes.length != 1) {
      throw ArgumentError.value(value, 'value', 'must be exactly one rune');
    }
    final opId = "$replica:$_opCounter";

    final op = tree.insert(
      index: index,
      value: value,
      id: NodeID(replica, _elemCounter),
      opId: opId,
    );
    _ops.add(opId);
    _elemCounter++;
    _opCounter++;

    return op;
  }

  /// Mints and applies a local delete of the visible rune at [index].
  ///
  /// Tombstones the node so later inserts can still reference it, and
  /// returns the op to broadcast. Throws a [RangeError] if [index] is
  /// out of bounds.
  DeleteOp localDelete(int index) {
    final opId = "$replica:$_opCounter";
    final op = tree.delete(index: index, opId: opId);
    _ops.add(opId);
    _opCounter++;
    return op;
  }

  /// Merges a remote [InsertOp] into the tree.
  ///
  /// Does nothing when [op] was already applied. Buffers the op until
  /// its parent arrives when the parent is unknown. Throws an
  /// [ArgumentError] when the node exists but its op was never seen,
  /// which indicates an inconsistent op stream.
  void remoteInsert(InsertOp op) {
    if (op.id.replicaID == 'root') return;
    if (_ops.contains(op.opId)) return;
    final node = tree.findNode(op.id);
    if (node != null) {
      throw ArgumentError.value(
        op.id,
        'nodeID',
        "node exists while opID does not",
      );
    }

    tree.applyInsert(op);
    _ops.add(op.opId);

    if (op.id.replicaID == replica) {
      if (op.id.counter + 1 > _elemCounter) _elemCounter = op.id.counter + 1;
      final n = _opSeq(op.opId);
      if (n + 1 > _opCounter) _opCounter = n + 1;
    }
  }

  /// Merges a remote [DeleteOp] into the tree.
  ///
  /// Does nothing when [op] was already applied. Buffers the delete
  /// until its target node arrives when the target is unknown.
  void remoteDelete(DeleteOp op) {
    if (_ops.contains(op.opId)) return;
    tree.applyDelete(op);
    _ops.add(op.opId);

    if (op.opId.startsWith('$replica:')) {
      final n = _opSeq(op.opId);
      if (n + 1 > _opCounter) _opCounter = n + 1;
    }
  }

  /// Renders the visible text in deterministic traversal order.
  ///
  /// Skips tombstoned nodes. Replicas that applied the same op set
  /// render the same string regardless of delivery order.
  String render() {
    return tree.render();
  }

  int _opSeq(String opId) =>
      int.parse(opId.substring(opId.lastIndexOf(':') + 1));
}
