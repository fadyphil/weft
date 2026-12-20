/// Immutable editor state: the rendered text of one document.
///
/// The text is always the last `FugueDoc.render()` output; the screen
/// never shows a string that came from anywhere else. Sync status is
/// deliberately absent in #5 — the badge is parked `OFFLINE` and the
/// OFFLINE → SYNCING → SYNCED lifecycle arrives with #6.
final class EditorState {
  const EditorState({this.text = ''});

  /// Text last rendered from the doc. The screen's only text source.
  final String text;

  EditorState copyWith({String? text}) {
    return EditorState(text: text ?? this.text);
  }

  @override
  bool operator ==(Object other) => other is EditorState && other.text == text;

  @override
  int get hashCode => text.hashCode;
}
