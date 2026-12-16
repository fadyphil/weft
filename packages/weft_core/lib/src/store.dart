library;

import 'op.dart';

abstract interface class OpStore {
  Future<void> append(Op op);
  Future<List<Op>> readLog();
}

class MemoryStore implements OpStore {
  final List<Op> _log = [];

  @override
  Future<void> append(Op op) async {
    _log.add(op);
  }

  @override
  Future<List<Op>> readLog() async => List.of(_log);
}
