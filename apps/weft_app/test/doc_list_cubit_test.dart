import 'dart:async';

import 'package:checks/checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:weft_app/docs/doc_list_cubit.dart';
import 'package:weft_sync/weft_sync.dart';

import 'support/fake_relay.dart';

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

void main() {
  group('DocListCubit (in-memory registry, #5)', () {
    late DocListCubit cubit;
    var nextId = 0;

    setUp(() {
      nextId = 0;
      cubit = DocListCubit(
        replicaId: 'r1',
        idGenerator: () => 'doc-${nextId++}',
      );
    });

    tearDown(() async => cubit.close());

    test('create adds a summary with a default title and returns its id', () {
      final id = cubit.createDocument();

      check(id).equals('doc-0');
      check(cubit.state.documents.length).equals(1);
      check(cubit.state.documents.single.id).equals('doc-0');
      check(cubit.state.documents.single.title).equals('Untitled');
      check(cubit.state.selectedId).isNull;
    });

    test('create trims a given title; blank titles fall back to Untitled', () {
      cubit.createDocument(title: '  Notes  ');
      cubit.createDocument(title: '   ');

      check(cubit.state.documents[0].title).equals('Notes');
      check(cubit.state.documents[1].title).equals('Untitled');
    });

    test('open selects the doc and close returns to the list', () {
      final id = cubit.createDocument();

      cubit.openDocument(id);
      check(cubit.state.selectedId).equals(id);

      cubit.closeDocument();
      check(cubit.state.selectedId).isNull;
    });

    test('opening an unknown id changes nothing', () {
      cubit.createDocument();
      final before = cubit.state;

      cubit.openDocument('nope');
      check(cubit.state).equals(before);
    });

    test('each doc has its own editor; text survives close and reopen', () {
      final a = cubit.createDocument(title: 'A');
      final b = cubit.createDocument(title: 'B');

      cubit.openDocument(a);
      cubit.editorCubitFor(a).onUserTextChanged('hello A');

      cubit.openDocument(b);
      check(cubit.editorCubitFor(b).state.text).equals('');
      cubit.editorCubitFor(b).onUserTextChanged('hello B');

      cubit.openDocument(a);
      check(cubit.editorCubitFor(a).state.text).equals('hello A');
      check(cubit.editorCubitFor(b).state.text).equals('hello B');
    });

    test('rename trims and updates the summary title', () {
      final id = cubit.createDocument(title: 'Old');

      cubit.renameDocument(id, '  New name  ');

      check(cubit.state.documents.single.title).equals('New name');
    });

    test('blank rename keeps the existing title', () {
      final id = cubit.createDocument(title: 'Keep me');

      cubit.renameDocument(id, '   ');

      check(cubit.state.documents.single.title).equals('Keep me');
    });

    test('rename of an unknown id changes nothing', () {
      cubit.createDocument(title: 'Keep me');
      final before = cubit.state;

      cubit.renameDocument('nope', 'Whatever');

      check(cubit.state).equals(before);
    });

    test('delete removes the summary and its editor', () {
      final a = cubit.createDocument(title: 'A');
      final b = cubit.createDocument(title: 'B');

      cubit.deleteDocument(a);

      check(cubit.state.documents.length).equals(1);
      check(cubit.state.documents.single.id).equals(b);
      var threw = false;
      try {
        cubit.editorCubitFor(a);
      } on ArgumentError {
        threw = true;
      }
      check(threw).equals(true);
    });

    test('deleting the open doc returns to the list', () {
      final id = cubit.createDocument();
      cubit.openDocument(id);

      cubit.deleteDocument(id);

      check(cubit.state.selectedId).isNull;
      check(cubit.state.documents).isEmpty;
    });

    test('deleting an unknown id changes nothing', () {
      cubit.createDocument();
      final before = cubit.state;

      cubit.deleteDocument('nope');

      check(cubit.state).equals(before);
    });
  });

  group('DocListCubit with relay (#6)', () {
    const docId = '22222222-2222-4222-8222-222222222222';
    const code = 'ABCD239X';
    late FakeRelay relay;
    late DocListCubit deviceA;
    late DocListCubit deviceB;

    DocListCubit makeDevice(String replica) => DocListCubit(
      replicaId: replica,
      relayUrl: relay.wsUrl,
      idGenerator: () => docId,
      roomCodeGenerator: () => code,
    );

    setUp(() async {
      relay = FakeRelay();
      await relay.start();
      deviceA = makeDevice('devA');
      deviceB = makeDevice('devB');
    });

    tearDown(() async {
      await deviceA.close();
      await deviceB.close();
      await relay.stop();
    });

    test('creator syncs; joiner by code converges both ways', () async {
      final id = deviceA.createDocument(title: 'Shared');
      check(deviceA.state.documents.single.roomCode).equals(code);

      final editorA = deviceA.editorCubitFor(id);
      await waitFor(() => editorA.state.syncStatus == SyncStatus.synced);
      editorA.onUserTextChanged('hi');

      final joined = await deviceB.joinDocument('abcd239x');
      check(joined).equals(true);
      check(deviceB.state.selectedId).equals(id);

      final editorB = deviceB.editorCubitFor(id);
      await waitFor(() => editorB.state.text == 'hi');
      await waitFor(() => editorB.state.syncStatus == SyncStatus.synced);

      editorB.onUserTextChanged('hi!');
      await waitFor(() => editorA.state.text == 'hi!');
      check(editorA.state.syncStatus).equals(SyncStatus.synced);
    });

    test('joining with an unknown code fails typed, creates nothing', () async {
      final joined = await deviceB.joinDocument('ZZZZ9999');

      check(joined).equals(false);
      check(deviceB.state.documents).isEmpty;
      check(deviceB.state.selectedId).isNull;
    });

    test('joining with a malformed code fails without network', () async {
      check(await deviceB.joinDocument('nope')).equals(false);
      check(deviceB.state.documents).isEmpty;
    });

    test('deleting a synced doc closes its relay connection', () async {
      final id = deviceA.createDocument();
      await waitFor(() => relay.connectionCountFor(id) == 1);

      deviceA.deleteDocument(id);

      await waitFor(() => relay.connectionCountFor(id) == 0);
    });

    test('wrong code surfaces bad_code; fixing it resyncs', () async {
      final id = deviceA.createDocument();
      final editorA = deviceA.editorCubitFor(id);
      await waitFor(() => editorA.state.syncStatus == SyncStatus.synced);
      editorA.onUserTextChanged('data');
      final joined = await deviceB.joinDocument(code);
      check(joined).equals(true);
      final editorB = deviceB.editorCubitFor(id);
      await waitFor(() => editorB.state.text == 'data');

      check(deviceB.updateRoomCode(id, 'ZZZZ9999')).equals(true);
      await waitFor(() => editorB.state.syncErrorCode == 'bad_code');

      check(deviceB.updateRoomCode(id, code)).equals(true);
      await waitFor(() => editorB.state.syncStatus == SyncStatus.synced);
      check(editorB.state.syncErrorCode).isNull;
      check(editorB.state.text).equals('data');
    });
  });
}
