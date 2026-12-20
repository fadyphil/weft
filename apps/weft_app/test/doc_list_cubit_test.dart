import 'package:checks/checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:weft_app/docs/doc_list_cubit.dart';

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
}
