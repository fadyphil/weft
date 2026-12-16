/// One visible-rune edit derived from a text change.
sealed class TextEdit {
  const TextEdit();
}

/// Delete the visible rune at [index].
final class DeleteRune extends TextEdit {
  const DeleteRune(this.index);

  final int index;
}

/// Insert [rune] (exactly one Unicode code point) at [index].
final class InsertRune extends TextEdit {
  const InsertRune(this.index, this.rune);

  final int index;
  final String rune;
}

/// Diff [prev] → [next] by Unicode code points (Dart runes).
///
/// Common prefix/suffix are kept; the changed middle becomes deletes
/// (descending index, so earlier deletes don't shift later ones)
/// followed by inserts (ascending).
List<TextEdit> diffTextByRunes(String prev, String next) {
  final a = prev.runes.toList();
  final b = next.runes.toList();

  var prefix = 0;
  while (prefix < a.length && prefix < b.length && a[prefix] == b[prefix]) {
    prefix++;
  }

  var suffix = 0;
  while (suffix < a.length - prefix &&
      suffix < b.length - prefix &&
      a[a.length - 1 - suffix] == b[b.length - 1 - suffix]) {
    suffix++;
  }

  return <TextEdit>[
    for (var i = a.length - suffix - 1; i >= prefix; i--) DeleteRune(i),
    for (var i = prefix; i < b.length - suffix; i++)
      InsertRune(i, String.fromCharCode(b[i])),
  ];
}
