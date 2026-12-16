import 'dart:convert';
import 'dart:io';

import 'package:weft_core/weft_core.dart';

class SyncClient({required final FugueDoc doc, required final String url}) {
  WebSocket? _socket;
  int _cursor = 0;

  Future<void> connect() async {
    if (_socket != null) throw StateError('already connected');
    final socket = await WebSocket.connect(url);
    _socket = socket;
    socket.add(jsonEncode({'type': 'hello', 'cursor': _cursor}));
    socket.listen(
      _onFrame,
      onDone: () {
        if (identical(_socket, socket)) _socket = null;
      },
      onError: (e) {
        if (identical(_socket, socket)) _socket = null;
      },
    );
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
    } catch (e) {
      print(e);
    }
  }

  String render() => doc.render();

  Future<void> close() async {
    await _socket?.close();
    _socket = null;
  }

  void send(Op op) {
    if (_socket == null) throw StateError('not connected');
    _socket!.add(jsonEncode({'type': 'op', ...op.toJson()}));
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
