import 'package:checks/checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:weft_app/editor/editor_cubit.dart';
import 'package:weft_core/weft_core.dart';
import 'package:weft_sync/weft_sync.dart';

void main() {
  group('EditorCubit (offline: socket never connects)', () {
    late FugueDoc doc;
    late EditorCubit cubit;

    setUp(() {
      doc = FugueDoc('r1');
      // Unreachable URL on purpose: local ops apply to the doc, then
      // send() throws and the cubit swallows (offline queue is #6).
      cubit = EditorCubit(SyncClient(doc: doc, url: 'ws://127.0.0.1:9'));
    });

    tearDown(() async => cubit.close());

    test('typing, paste, backspace and replace reach render()', () {
      cubit.onUserTextChanged('héllo');
      check(cubit.state.text).equals('héllo');

      cubit.onUserTextChanged('héllo 😀'); // paste incl. surrogate pair
      check(cubit.state.text).equals('héllo 😀');

      cubit.onUserTextChanged('héllo '); // backspace the emoji
      check(cubit.state.text).equals('héllo ');

      cubit.onUserTextChanged('hallo '); // replace one rune
      check(cubit.state.text).equals('hallo ');
      check(doc.render()).equals('hallo ');
    });

    test('remote merge + bell updates shown text', () {
      cubit.onUserTextChanged('AB');
      // Peer first receives AB, then appends C at a valid index.
      final peerSource = FugueDoc('r1');
      final peer = FugueDoc('r2');
      peer.remoteInsert(peerSource.localInsert(0, 'A'));
      peer.remoteInsert(peerSource.localInsert(1, 'B'));
      doc.remoteInsert(peer.localInsert(2, 'C'));
      cubit.onRemoteChanged();
      check(cubit.state.text).equals('ABC');
    });

    test('bell with no visible change emits nothing new', () {
      cubit.onUserTextChanged('A');
      final before = cubit.state;
      cubit.onRemoteChanged();
      check(cubit.state).equals(before);
    });
  });
}
