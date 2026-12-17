library;

import 'op.dart';

/// Append-only operation log storage.
///
/// Implementations must complete the [append] future only after the op
/// is durably stored, so a crash cannot lose an acknowledged op.
abstract interface class OpStore {
  /// Appends [op] to the end of the log.
  Future<void> append(Op op);

  /// Reads every appended op in append order.
  ///
  /// File-backed implementations ignore a trailing partial line left
  /// by an interrupted write instead of failing on it.
  Future<List<Op>> readLog();
}

/// In-memory [OpStore] holding ops in a list, for tests.
class MemoryStore implements OpStore {
  final List<Op> _log = [];

  @override
  Future<void> append(Op op) async {
    _log.add(op);
  }

  @override
  Future<List<Op>> readLog() async => List.of(_log);
}
