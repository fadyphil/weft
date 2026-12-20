import 'dart:async';

import 'package:checks/checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:weft_core/weft_core.dart';
import 'package:weft_sync/weft_sync.dart';

import 'support/fake_relay.dart';

const _docId = '11111111-1111-4111-8111-111111111111';
const _code = 'ABCD239X';

/// Polls [condition] until true or [timeout] elapses.
Future<void> waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('condition not met within $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

SyncService _service({
  required FugueDoc doc,
  required String url,
  required String deviceId,
  String roomCode = _code,
  void Function()? onChanged,
  void Function(SyncStatus, int)? onStateChanged,
  void Function(String)? onError,
}) {
  return SyncService(
    doc: doc,
    url: url,
    docId: _docId,
    deviceId: deviceId,
    roomCode: roomCode,
    retryDelay: (_) => Duration.zero,
    onChanged: onChanged,
    onStateChanged: onStateChanged,
    onError: onError,
  );
}

/// Types [text] into [doc] rune by rune, sending each op via [service].
void typeText(FugueDoc doc, SyncService service, String text) {
  var index = doc.render().runes.length;
  for (final rune in text.runes) {
    service.send(doc.localInsert(index++, String.fromCharCode(rune)));
  }
}

void main() {
  group('SyncService against fake §10 relay', () {
    late FakeRelay relay;
    late FugueDoc docA;
    late SyncService serviceA;

    setUp(() async {
      relay = FakeRelay();
      await relay.start();
      docA = FugueDoc('devA');
      serviceA = _service(doc: docA, url: relay.wsUrl, deviceId: 'devA');
    });

    tearDown(() async {
      await serviceA.close();
      await relay.stop();
    });

    test('creator syncs empty, starts offline, reaches synced', () async {
      final seen = <SyncStatus>[];
      serviceA = _service(
        doc: docA,
        url: relay.wsUrl,
        deviceId: 'devA',
        onStateChanged: (status, _) => seen.add(status),
      );
      check(serviceA.status).equals(SyncStatus.offline);

      serviceA.start();
      await waitFor(() => serviceA.status == SyncStatus.synced);

      check(seen).contains(SyncStatus.syncing);
      check(seen.last).equals(SyncStatus.synced);
    });

    test('two services converge live; join resolves docId by code', () async {
      serviceA.start();
      await waitFor(() => serviceA.status == SyncStatus.synced);
      typeText(docA, serviceA, 'hello');
      await waitFor(() => serviceA.pendingCount == 0);

      final resolved = await resolveDocIdByRoomCode(
        relayUrl: relay.wsUrl,
        roomCode: _code,
      );
      check(resolved).equals(_docId);

      final docB = FugueDoc('devB');
      var bells = 0;
      final serviceB = _service(
        doc: docB,
        url: relay.wsUrl,
        deviceId: 'devB',
        onChanged: () => bells++,
      );
      addTearDown(serviceB.close);
      serviceB.start();
      await waitFor(() => serviceB.status == SyncStatus.synced);

      // Backlog: B got A's earlier ops via hello lastSeq=0.
      check(docB.render()).equals('hello');
      check(bells).isGreaterThan(0);

      typeText(docB, serviceB, ' B');
      await waitFor(() => docA.render() == 'hello B');
      check(docA.render()).equals(docB.render());
    });

    test('ops sent while offline queue and flush after connect', () async {
      final docB = FugueDoc('devB');
      final serviceB = _service(doc: docB, url: relay.wsUrl, deviceId: 'devB');
      addTearDown(serviceB.close);
      serviceB.start();
      await waitFor(() => serviceB.status == SyncStatus.synced);

      // A has not started yet: edits queue locally, nothing is lost.
      typeText(docA, serviceA, 'queued');
      check(serviceA.pendingCount).equals(6);
      check(serviceA.status).equals(SyncStatus.offline);

      serviceA.start();
      await waitFor(() => serviceA.status == SyncStatus.synced);
      await waitFor(() => docB.render() == 'queued');
      check(serviceA.pendingCount).equals(0);
    });

    test('socket drop goes offline and auto-reconnects to synced', () async {
      final history = <SyncStatus>[];
      serviceA = _service(
        doc: docA,
        url: relay.wsUrl,
        deviceId: 'devA',
        onStateChanged: (status, _) => history.add(status),
      );
      final docB = FugueDoc('devB');
      final serviceB = _service(doc: docB, url: relay.wsUrl, deviceId: 'devB');
      addTearDown(serviceB.close);
      serviceA.start();
      serviceB.start();
      await waitFor(
        () =>
            serviceA.status == SyncStatus.synced &&
            serviceB.status == SyncStatus.synced,
      );

      await relay.dropConnections();
      await waitFor(() => history.contains(SyncStatus.offline));

      typeText(docB, serviceB, 'after-drop');
      await waitFor(
        () =>
            serviceA.status == SyncStatus.synced &&
            serviceB.status == SyncStatus.synced,
      );
      await waitFor(() => docA.render() == docB.render());
      check(docA.render()).equals('after-drop');
    });

    test('wrong room code is terminal bad_code, no retry loop', () async {
      serviceA.start();
      await waitFor(() => serviceA.status == SyncStatus.synced);

      final errors = <String>[];
      final docC = FugueDoc('devC');
      final badService = _service(
        doc: docC,
        url: relay.wsUrl,
        deviceId: 'devC',
        roomCode: 'ZZZZ9999',
        onError: errors.add,
      );
      addTearDown(badService.close);
      badService.start();
      await waitFor(() => errors.isNotEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 150));

      check(errors.length).equals(1);
      check(errors.single).equals('bad_code');
      check(badService.status).equals(SyncStatus.offline);
    });

    test('join resolution of unknown code throws typed rejection', () async {
      var rejected = false;
      try {
        await resolveDocIdByRoomCode(
          relayUrl: relay.wsUrl,
          roomCode: 'ZZZZ9999',
        );
      } on RoomCodeRejectedException {
        rejected = true;
      }
      check(rejected).equals(true);
    });
  });
}
