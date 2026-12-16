/// Immutable editor state: the rendered text plus a coarse connection flag.
///
/// [isConnected] only means the socket opened. It never means SYNCED —
/// that needs backlog + pending exchanged and a persisted cursor (#6).
final class EditorState {
  const EditorState({this.text = '', this.isConnected = false});

  /// Text last rendered from the doc. The screen's only text source.
  final String text;

  /// Mirrors live socket state (see `EditorCubit.onConnectionChanged`).
  final bool isConnected;

  EditorState copyWith({String? text, bool? isConnected}) {
    return EditorState(
      text: text ?? this.text,
      isConnected: isConnected ?? this.isConnected,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is EditorState &&
      other.text == text &&
      other.isConnected == isConnected;

  @override
  int get hashCode => Object.hash(text, isConnected);
}
