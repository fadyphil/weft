import 'dart:convert';
import 'dart:io';

/// In-test double for the Go relay (§10 shapes, see `relay/ws.go`).
///
/// Implements hello/backlog, ops dedup+seq, live broadcast, ack,
/// cursor record, ping/pong, `GET /join/{code}`, and bad_code on
/// code mismatch. In-memory only; correctness of the *client* under
/// test is what matters, not this double's fidelity beyond §10.
final class FakeRelay {
  HttpServer? _server;
  final Map<String, _FakeDoc> _docs = {};

  /// Port the fake is listening on (valid after [start]).
  int get port => _server!.port;

  /// WebSocket URL clients should dial.
  String get wsUrl => 'ws://127.0.0.1:$port/ws';

  /// HTTP base for `/join/{code}` resolution.
  String get httpBaseUrl => 'http://127.0.0.1:$port';

  /// Last cursor a device reported for [docId], or 0 if none.
  int cursorFor(String docId, String deviceId) =>
      _docs[docId]?.cursors[deviceId] ?? 0;

  /// Live connections currently registered for [docId].
  int connectionCountFor(String docId) => _docs[docId]?.connections.length ?? 0;

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_onRequest);
  }

  Future<void> stop() async {
    for (final doc in _docs.values) {
      for (final socket in doc.connections.toList()) {
        await socket.close();
      }
      doc.connections.clear();
    }
    await _server?.close(force: true);
    _server = null;
  }

  /// Drops every client socket (server keeps listening), simulating
  /// a network partition the client must recover from by reconnect.
  Future<void> dropConnections() async {
    for (final doc in _docs.values) {
      final sockets = doc.connections.toList();
      doc.connections.clear();
      for (final socket in sockets) {
        await socket.close();
      }
    }
  }

  Future<void> _onRequest(HttpRequest request) async {
    final path = request.uri.path;
    if (path.startsWith('/join/')) {
      _handleJoin(request, path.substring('/join/'.length));
      return;
    }
    if (path == '/ws') {
      try {
        final socket = await WebSocketTransformer.upgrade(request);
        _handleSocket(socket);
      } catch (_) {
        request.response.statusCode = HttpStatus.badRequest;
        await request.response.close();
      }
      return;
    }
    request.response.statusCode = HttpStatus.notFound;
    await request.response.close();
  }

  void _handleJoin(HttpRequest request, String roomCode) {
    String? docId;
    for (final entry in _docs.entries) {
      if (entry.value.roomCode == roomCode) docId = entry.key;
    }
    final response = request.response;
    if (docId == null) {
      response.statusCode = HttpStatus.notFound;
      response.write(
        jsonEncode({
          'type': 'error',
          'code': 'bad_code',
          'message': 'unknown room code',
        }),
      );
    } else {
      response.write(jsonEncode({'docId': docId}));
    }
    response.close();
  }

  void _handleSocket(WebSocket socket) {
    String? docId;
    String? deviceId;
    socket.listen(
      (message) {
        final frame = jsonDecode(message as String) as Map<String, dynamic>;
        final type = frame['type'] as String;
        switch (type) {
          case 'hello':
            docId = frame['docId'] as String;
            deviceId = frame['deviceId'] as String;
            final roomCode = frame['roomCode'] as String;
            final lastSeq = frame['lastSeq'] as int;
            final doc = _docs.putIfAbsent(docId!, () => _FakeDoc(roomCode));
            if (doc.roomCode != roomCode) {
              _send(socket, {
                'type': 'error',
                'code': 'bad_code',
                'message': 'hello rejected',
              });
              socket.close();
              return;
            }
            doc.connections.add(socket);
            final backlog = doc.entries.where((e) => e.seq > lastSeq).toList();
            if (backlog.isNotEmpty) {
              _send(socket, {
                'type': 'ops',
                'seqMax': backlog.last.seq,
                'ops': [
                  for (final e in backlog) {'seq': e.seq, 'op': e.op},
                ],
              });
            }
          case 'ops':
            final doc = _docs[docId];
            if (doc == null) return;
            final ops = (frame['ops'] as List).cast<Map<String, dynamic>>();
            final opIds = <String>[];
            final stored = <Map<String, dynamic>>[];
            var seqMax = 0;
            for (final op in ops) {
              final opId = op['opId'] as String;
              opIds.add(opId);
              final existing = doc.seqByOpId[opId];
              if (existing != null) {
                if (existing > seqMax) seqMax = existing;
                continue;
              }
              final seq = ++doc.nextSeq;
              doc.seqByOpId[opId] = seq;
              doc.entries.add((seq: seq, op: op));
              stored.add({'seq': seq, 'op': op});
              if (seq > seqMax) seqMax = seq;
            }
            if (stored.isNotEmpty) {
              final broadcast = jsonEncode({
                'type': 'ops',
                'seqMax': stored.last['seq'],
                'ops': stored,
              });
              for (final peer in doc.connections) {
                if (!identical(peer, socket)) _sendRaw(peer, broadcast);
              }
            }
            _send(socket, {'type': 'ack', 'opIds': opIds, 'seqMax': seqMax});
          case 'cursor':
            final doc = _docs[docId];
            if (doc != null && deviceId != null) {
              doc.cursors[deviceId!] = frame['lastSeq'] as int;
            }
          case 'ping':
            _send(socket, {'type': 'pong'});
        }
      },
      onDone: () {
        if (docId != null) _docs[docId!]?.connections.remove(socket);
      },
      onError: (_) {},
    );
  }

  void _send(WebSocket socket, Map<String, dynamic> frame) {
    _sendRaw(socket, jsonEncode(frame));
  }

  void _sendRaw(WebSocket socket, String payload) {
    try {
      socket.add(payload);
    } catch (_) {
      // Peer already gone (e.g. ping after bad_code close): a real
      // relay just stops reading that connection.
    }
  }
}

final class _FakeDoc {
  _FakeDoc(this.roomCode);

  final String roomCode;
  final List<({int seq, Map<String, dynamic> op})> entries = [];
  final Map<String, int> seqByOpId = {};
  final Map<String, int> cursors = {};
  final Set<WebSocket> connections = {};
  int nextSeq = 0;
}
