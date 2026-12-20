import 'package:checks/checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:weft_app/editor/editor_cubit.dart';
import 'package:weft_core/weft_core.dart';

void main() {
  group('EditorCubit (offline: pure doc bridge)', () {
    late FugueDoc doc;
    late EditorCubit cubit;

    setUp(() {
      doc = FugueDoc('r1');
      cubit = EditorCubit(doc);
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

    test('multi-line text renders and edits by rune', () {
      cubit.onUserTextChanged('line1\nline2');
      check(cubit.state.text).equals('line1\nline2');
      check(doc.render()).equals('line1\nline2');

      cubit.onUserTextChanged('line1\nline2\n');
      check(cubit.state.text).equals('line1\nline2\n');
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
