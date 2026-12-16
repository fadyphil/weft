library;

import 'node_id.dart';

import 'op.dart';

import 'tree.dart';

class FugueDoc {
  final Tree tree = Tree();
  int _opCounter = 0;
  int _elemCounter = 0;
  final Set<String> _ops = {};
  final String replica;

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

  DeleteOp localDelete(int index) {
    final opId = "$replica:$_opCounter";
    final op = tree.delete(index: index, opId: opId);
    _ops.add(opId);
    _opCounter++;
    return op;
  }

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

  void remoteDelete(DeleteOp op) {
    if (_ops.contains(op.opId)) return;
    tree.applyDelete(op);
    _ops.add(op.opId);

    if (op.opId.startsWith('$replica:')) {
      final n = _opSeq(op.opId);
      if (n + 1 > _opCounter) _opCounter = n + 1;
    }
  }

  String render() {
    return tree.render();
  }

  int _opSeq(String opId) =>
      int.parse(opId.substring(opId.lastIndexOf(':') + 1));
}
