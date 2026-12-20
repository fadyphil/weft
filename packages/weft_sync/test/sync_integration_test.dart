@Tags(['integration'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:checks/checks.dart';
import 'package:test/test.dart';
import 'package:weft_core/weft_core.dart';
import 'package:weft_sync/weft_sync.dart';

/// Real-relay convergence test (#6): two SyncServices against the
/// Go relay + Postgres. Skips unless WEFT_RELAY_URL is set, e.g.
/// after `just up`: WEFT_RELAY_URL=ws://localhost:8080/ws just test-sync
Future<void> waitFor(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('condition not met within 20s');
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

void main() {
  final relayUrl = Platform.environment['WEFT_RELAY_URL'];
  final skipReason = relayUrl == null
      ? 'set WEFT_RELAY_URL (e.g. ws://localhost:8080/ws after `just up`)'
      : false;

  test(
    'two services converge through the real Go relay',
    () async {
      final random = Random();
      final docId = randomUuid(random);
      final code = generateRoomCode(random: random);
      // Unique replica ids per run: relay opId is a global PK, and
      // this staging DB persists across runs (counter resets here).
      final replicaA = 'devA${random.nextInt(1 << 30)}';
      final replicaB = 'devB${random.nextInt(1 << 30)}';
      final docA = FugueDoc(replicaA);
      final docB = FugueDoc(replicaB);
      final serviceA = SyncService(
        doc: docA,
        url: relayUrl!,
        docId: docId,
        deviceId: replicaA,
        roomCode: code,
      );
      addTearDown(serviceA.close);
      serviceA.start();
      await waitFor(() => serviceA.status == SyncStatus.synced);
      typeText(docA, serviceA, 'hello relay');

      final resolved = await resolveDocIdByRoomCode(
        relayUrl: relayUrl,
        roomCode: code,
      );
      check(resolved).equals(docId);

      final serviceB = SyncService(
        doc: docB,
        url: relayUrl,
        docId: docId,
        deviceId: replicaB,
        roomCode: code,
      );
      addTearDown(serviceB.close);
      serviceB.start();
      await waitFor(() => serviceB.status == SyncStatus.synced);
      // Backlog is a snapshot at hello time; A's last ops may still
      // be in flight and arrive live right after. synced (pong) only
      // proves the snapshot drained, not that A stopped typing.
      await waitFor(() => docB.render() == 'hello relay');
      await waitFor(() => serviceA.pendingCount == 0);

      typeText(docB, serviceB, ' +B');
      await waitFor(() => docA.render() == 'hello relay +B');
      check(docA.render()).equals(docB.render());
    },
    skip: skipReason,
    timeout: const Timeout(Duration(seconds: 90)),
  );
}
