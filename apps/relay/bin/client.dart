import 'dart:convert';
import 'dart:io';

void main(List<String> args) async {
  final socket = await WebSocket.connect('ws://localhost:8080');
  socket.listen((message) => print(message));

  final cursor = args.isEmpty ? 0 : int.parse(args[0]);

  socket.add(jsonEncode({'type': 'hello', 'cursor': cursor}));

  await for (final line
      in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    socket.add(jsonEncode({'type': 'op', 'opId': line, 'value': line}));
  }
  await socket.close();
}
