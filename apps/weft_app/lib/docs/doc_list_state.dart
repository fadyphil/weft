/// One row in the document list: identity, title, and room code.
///
/// Summaries are plain immutable data. The live `FugueDoc`, its
/// `EditorCubit`, and its `SyncService` are owned by the cubit,
/// never stored in state.
final class DocSummary {
  const DocSummary({
    required this.id,
    required this.title,
    required this.roomCode,
  });

  /// Registry-unique document id (uuid; also the relay docId).
  final String id;

  /// Display title shown in the list and the editor app bar.
  final String title;

  /// 8-char Crockford room code other devices join with (#6).
  final String roomCode;

  DocSummary copyWith({String? title, String? roomCode}) {
    return DocSummary(
      id: id,
      title: title ?? this.title,
      roomCode: roomCode ?? this.roomCode,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DocSummary &&
      other.id == id &&
      other.title == title &&
      other.roomCode == roomCode;

  @override
  int get hashCode => Object.hash(id, title, roomCode);
}

/// Immutable state of the document list: summaries in creation
/// order, plus the id of the doc open in the editor (null = list).
final class DocListState {
  const DocListState({this.documents = const [], this.selectedId});

  /// All documents, oldest first.
  final List<DocSummary> documents;

  /// The document currently open, or null when showing the list.
  final String? selectedId;

  DocListState copyWith({
    List<DocSummary>? documents,
    String? selectedId,
    bool clearSelected = false,
  }) {
    return DocListState(
      documents: documents ?? this.documents,
      selectedId: clearSelected ? null : (selectedId ?? this.selectedId),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DocListState &&
      other.selectedId == selectedId &&
      _listEquals(other.documents, documents);

  @override
  int get hashCode => Object.hash(selectedId, Object.hashAll(documents));

  static bool _listEquals(List<DocSummary> a, List<DocSummary> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
