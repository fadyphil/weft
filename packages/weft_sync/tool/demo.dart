import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:weft_core/weft_core.dart';
import 'package:weft_sync/weft_sync.dart';

/// Two-device walking-skeleton demo against a real relay (#6).
///
/// Run `just up` first (local/staging relay on :8080), then:
///   dart run tool/demo.dart [ws://localhost:8080/ws]
/// A creates a doc + room code and types; B joins by code, catches
/// up from backlog, types; A converges. Prints PASS and exits 0.
Future<void> waitFor(bool Function() condition, String label) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      stderr.writeln('TIMEOUT waiting for: $label');
      exit(1);
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

String randomUuid(Random random) {
  String hex(int n) =>
      List.generate(n, (_) => random.nextInt(16).toRadixString(16)).join();
  return '${hex(8)}-${hex(4)}-4${hex(3)}-8${hex(3)}-${hex(12)}';
}

void typeText(FugueDoc doc, SyncService service, String text) {
  var index = doc.render().runes.length;
  for (final rune in text.runes) {
    service.send(doc.localInsert(index++, String.fromCharCode(rune)));
  }
}

Future<void> main(List<String> args) async {
  final url = args.isNotEmpty
      ? args.first
      : Platform.environment['WEFT_RELAY_URL'] ?? 'ws://localhost:8080/ws';
  final random = Random();
  final docId = randomUuid(random);
  final code = generateRoomCode();
  stdout.writeln('relay: $url');
  stdout.writeln('docId: $docId  roomCode: $code');

  // Unique replica ids per run: relay opId is a global PK and the
  // demo may be rerun against the same relay DB.
  final replicaA = 'demoA${random.nextInt(1 << 30)}';
  final replicaB = 'demoB${random.nextInt(1 << 30)}';
  final docA = FugueDoc(replicaA);
  final serviceA = SyncService(
    doc: docA,
    url: url,
    docId: docId,
    deviceId: replicaA,
    roomCode: code,
    onStateChanged: (status, pending) =>
        stdout.writeln('A: $status (pending=$pending)'),
  );
  serviceA.start();
  await waitFor(() => serviceA.status == SyncStatus.synced, 'A synced');
  typeText(docA, serviceA, 'hello from A');

  final resolved = await resolveDocIdByRoomCode(relayUrl: url, roomCode: code);
  stdout.writeln('B resolved room code -> $resolved');

  final docB = FugueDoc(replicaB);
  final serviceB = SyncService(
    doc: docB,
    url: url,
    docId: resolved,
    deviceId: replicaB,
    roomCode: code,
    onStateChanged: (status, pending) =>
        stdout.writeln('B: $status (pending=$pending)'),
  );
  serviceB.start();
  await waitFor(
    () => serviceB.status == SyncStatus.synced && docB.render().isNotEmpty,
    'B synced with backlog',
  );
  stdout.writeln('B render after backlog: "${docB.render()}"');

  typeText(docB, serviceB, ' + B');
  await waitFor(
    () =>
        docA.render() == docB.render() && serviceA.status == SyncStatus.synced,
    'A converged',
  );
  stdout.writeln('A render: "${docA.render()}"');
  stdout.writeln('B render: "${docB.render()}"');
  stdout.writeln(
    docA.render() == docB.render() ? 'PASS: converged' : 'FAIL: diverged',
  );
  await serviceA.close();
  await serviceB.close();
  exit(docA.render() == docB.render() ? 0 : 1);
}
