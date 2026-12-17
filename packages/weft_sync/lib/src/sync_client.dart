import 'dart:convert';
import 'dart:io';

import 'package:weft_core/weft_core.dart';

/// Live connection state of a [SyncClient].
enum SyncStatus {
  /// No socket is open.
  disconnected,

  /// A socket connection is being established.
  connecting,

  /// The socket is open and frames can flow.
  connected,
}

/// Binds a [FugueDoc] to a relay over a WebSocket.
///
/// [doc] is mutated directly by [insert] and [delete]. [onChanged]
/// fires after every merged remote frame so the UI can re-read
/// [render]; [onStatusChanged] fires whenever the socket state
/// changes. The delivery cursor and the offline queue live in memory
/// only.
class SyncClient({
  required final FugueDoc doc,
  required final String url,
  final void Function()? onChanged,
  final void Function(SyncStatus)? onStatusChanged,
  final String docId = '',
  final String deviceId = '',
  final String roomCode = '',
}) {
  WebSocket? _socket;
  int _cursor = 0;
  final List<Op> _pending = [];
  SyncStatus _status = SyncStatus.disconnected;

  void _setStatus(SyncStatus status) {
    if (_status == status) return;
    _status = status;
    onStatusChanged?.call(status);
  }

  /// Opens the socket, sends `hello` with the current cursor, and
  /// flushes queued ops.
  ///
  /// Throws a [StateError] when already connected. On failure the
  /// status returns to [SyncStatus.disconnected] and the error is
  /// rethrown to the caller.
  Future<void> connect() async {
    if (_socket != null) throw StateError('already connected');
    _setStatus(SyncStatus.connecting);
    try {
      final socket = await WebSocket.connect(url);
      _socket = socket;
      socket.add(jsonEncode({'type': 'hello', 'cursor': _cursor}));
      socket.listen(
        _onFrame,
        onDone: () {
          if (identical(_socket, socket)) {
            _socket = null;
            _setStatus(SyncStatus.disconnected);
          }
        },
        onError: (e) {
          if (identical(_socket, socket)) {
            _socket = null;
            _setStatus(SyncStatus.disconnected);
          }
        },
      );
      _setStatus(SyncStatus.connected);
      _flushPending();
    } catch (_) {
      _setStatus(SyncStatus.disconnected);
      rethrow;
    }
  }

  void _onFrame(dynamic message) {
    try {
      final frame = jsonDecode(message as String) as Map<String, dynamic>;
      final op = Op.fromJson(frame['op'] as Map<String, dynamic>);

      switch (op) {
        case InsertOp():
          doc.remoteInsert(op);
        case DeleteOp():
          doc.remoteDelete(op);
      }
      _cursor = (frame['seq'] as int) + 1;
      onChanged?.call();
    } catch (_) {
      // Drop malformed frame; cursor untouched, payload never logged.
    }
  }

  /// Renders the current document text.
  String render() => doc.render();

  /// Closes the socket and reports [SyncStatus.disconnected].
  ///
  /// Keeps the document, cursor, and queued ops so a later [connect]
  /// resumes on the same instance.
  Future<void> close() async {
    await _socket?.close();
    _socket = null;
    _setStatus(SyncStatus.disconnected);
  }

  /// Queues [op] for delivery, sending it immediately when connected.
  ///
  /// Never throws for a missing connection: ops created while offline
  /// stay queued until the next [connect] flushes them.
  void send(Op op) {
    _pending.add(op);
    _flushPending();
  }

  void _flushPending() {
    while (_pending.isNotEmpty && _socket != null) {
      final op = _pending.removeAt(0);
      _socket!.add(jsonEncode({'type': 'op', ...op.toJson()}));
    }
  }

  /// Applies a local insert of one rune at [index] and queues it.
  ///
  /// Throws whatever [FugueDoc.localInsert] throws for an invalid
  /// [index] or a [value] that is not exactly one rune.
  void insert(int index, String value) {
    final op = doc.localInsert(index, value);
    send(op);
  }

  /// Applies a local delete of the visible rune at [index] and
  /// queues it.
  void delete(int index) {
    final op = doc.localDelete(index);
    send(op);
  }
}
