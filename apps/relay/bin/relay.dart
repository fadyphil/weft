import 'dart:convert';
import 'dart:io';

final clients = <WebSocket>{};
final log = <Map<String, dynamic>>[];
final seen = <String>{};
Future<void> main(List<String> args) async {
  final server = await HttpServer.bind(InternetAddress.anyIPv4, 8080);
  print('listening on 8080');
  server.listen(handle);
}

Future<void> handle(HttpRequest request) async {
  late final WebSocket socket;
  try {
    socket = await WebSocketTransformer.upgrade(request);
  } catch (e) {
    print('upgrade failed: $e');
    return;
  }

  socket.listen(
    (message) {
      try {
        final decoded = jsonDecode(message as String);
        if (decoded is! Map<String, dynamic>) return;
        if (decoded['type'] == 'hello') {
          final cursor = decoded['cursor'] as int? ?? 0;
          if (cursor < 0) return;
          for (var i = cursor; i < log.length; i++) {
            socket.add(jsonEncode({'seq': i, 'op': log[i]}));
          }
          clients.add(socket);
          return;
        }
        final opId = decoded['opId'];
        if (opId is! String) return;
        if (!seen.add(opId)) {
          print('dup $opId');
          return;
        }

        final seq = log.length;
        log.add(decoded);
        final out = jsonEncode({'seq': seq, 'op': decoded});
        for (final client in clients) {
          client.add(out);
        }
      } catch (e) {
        print(e);
        return;
      }
    },
    onDone: () {
      clients.remove(socket);
    },
    onError: (e) {
      clients.remove(socket);
    },
  );
}
