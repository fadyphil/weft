import 'dart:convert';
import 'dart:io';

import 'room_code.dart';

/// The room code was rejected: unknown (404) at join time, or a
/// `bad_code` frame later. Typed so the UI can offer a retry with a
/// corrected code instead of failing silently.
final class RoomCodeRejectedException implements Exception {
  RoomCodeRejectedException([this.message = 'unknown room code']);

  /// Human-readable detail (never contains document payloads).
  final String message;

  /// Protocol error code, matching the relay's `bad_code`.
  String get code => 'bad_code';

  @override
  String toString() => 'RoomCodeRejectedException: $message';
}

/// Resolves [roomCode] to a document id via the relay's
/// `GET /join/{roomCode}` endpoint.
///
/// [relayUrl] is the WebSocket URL (ws/wss); the HTTP base is derived
/// from it. Throws [RoomCodeRejectedException] on 404 and a
/// [StateError] on other HTTP failures or malformed responses.
Future<String> resolveDocIdByRoomCode({
  required String relayUrl,
  required String roomCode,
}) async {
  final wsUri = Uri.parse(relayUrl);
  final scheme = wsUri.scheme == 'wss' ? 'https' : 'http';
  final uri = wsUri.replace(
    scheme: scheme,
    path: '/join/${normalizeRoomCode(roomCode)}',
    queryParameters: null,
    fragment: null,
  );
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final request = await client.getUrl(uri);
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode == HttpStatus.notFound) {
      throw RoomCodeRejectedException();
    }
    if (response.statusCode != HttpStatus.ok) {
      throw StateError('join failed with HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(body) as Map<String, dynamic>;
    final docId = decoded['docId'];
    if (docId is! String) {
      throw const FormatException('join response missing docId');
    }
    return docId;
  } finally {
    client.close(force: true);
  }
}
