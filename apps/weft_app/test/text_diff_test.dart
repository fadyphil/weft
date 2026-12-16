import 'package:checks/checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:weft_app/editor/text_diff.dart';

/// Apply [edits] to [prev] by runes and return the resulting string.
String applyEdits(String prev, List<TextEdit> edits) {
  final runes = prev.runes.toList();
  for (final edit in edits) {
    switch (edit) {
      case DeleteRune(:final index):
        runes.removeAt(index);
      case InsertRune(:final index, :final rune):
        runes.insertAll(index, rune.runes);
    }
  }
  return String.fromCharCodes(runes);
}

void main() {
  group('diffTextByRunes', () {
    final cases = <(String, String)>[
      ('', ''),
      ('', 'a'),
      ('a', ''),
      ('ac', 'abc'), // insert middle
      ('abc', 'ac'), // delete middle
      ('abc', 'axc'), // replace middle
      ('abc', 'abc'), // no change
      ('hello', 'hello world'), // paste at end
      ('hello world', 'hello'), // delete range at end
      ('a😀b', 'ab'), // surrogate pair deleted whole
      ('ab', 'a😀b'), // surrogate pair inserted whole
      ('a', 'a👩‍💻'), // grapheme cluster = 3 runes pasted
      ('line1', 'line1\nline2'), // newline
      ('héllo', 'hello'), // accented char replaced
    ];

    for (final (prev, next) in cases) {
      test('"$prev" → "$next" round-trips', () {
        check(applyEdits(prev, diffTextByRunes(prev, next))).equals(next);
      });
    }

    test('replace is one delete then one insert, same index', () {
      final edits = diffTextByRunes('abc', 'axc');
      check(edits.length).equals(2);
      check(edits[0] is DeleteRune).equals(true);
      check((edits[0] as DeleteRune).index).equals(1);
      check(edits[1] is InsertRune).equals(true);
      final insert = edits[1] as InsertRune;
      check(insert.index).equals(1);
      check(insert.rune).equals('x');
    });

    test('no change produces no edits', () {
      check(diffTextByRunes('same', 'same').length).equals(0);
    });
  });
}
