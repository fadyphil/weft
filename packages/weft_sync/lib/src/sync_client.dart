import 'dart:convert';
import 'dart:io';

import 'package:weft_core/weft_core.dart';

enum SyncStatus { disconnected, connecting, connected }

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

  String render() => doc.render();

  Future<void> close() async {
    await _socket?.close();
    _socket = null;
    _setStatus(SyncStatus.disconnected);
  }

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

  void insert(int index, String value) {
    final op = doc.localInsert(index, value);
    send(op);
  }

  void delete(int index) {
    final op = doc.localDelete(index);
    send(op);
  }
}
