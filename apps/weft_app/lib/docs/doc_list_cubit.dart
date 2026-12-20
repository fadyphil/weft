import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';
import 'package:weft_core/weft_core.dart';

import '../editor/editor_cubit.dart';
import 'doc_list_state.dart';

export 'doc_list_state.dart';

/// In-memory document registry (#5; persistence is M2).
///
/// Owns one [EditorCubit] (and its `FugueDoc`) per document for the
/// lifetime of the app. State exposes only [DocSummary] rows and the
/// selected id; live objects stay behind [editorCubitFor].
///
/// All operations are total: unknown ids and blank renames are
/// no-ops rather than errors, because the UI can legitimately race
/// (e.g. deleting the doc that is open).
final class DocListCubit extends Cubit<DocListState> {
  DocListCubit({required String replicaId, String Function()? idGenerator})
    : _replicaId = replicaId,
      _idGenerator = idGenerator ?? _uuidV4,
      super(const DocListState());

  static const _uuid = Uuid();

  static String _uuidV4() => _uuid.v4();

  final String _replicaId;
  final String Function() _idGenerator;
  final Map<String, EditorCubit> _editors = {};

  /// Fallback title for new docs and blank input.
  static const defaultTitle = 'Untitled';

  /// Creates a document (not yet opened) and returns its id.
  /// A blank or absent [title] becomes [defaultTitle].
  String createDocument({String? title}) {
    final id = _idGenerator();
    final trimmed = title?.trim() ?? '';
    _editors[id] = EditorCubit(FugueDoc(_replicaId));
    emit(
      state.copyWith(
        documents: [
          ...state.documents,
          DocSummary(id: id, title: trimmed.isEmpty ? defaultTitle : trimmed),
        ],
      ),
    );
    return id;
  }

  /// Opens [id] in the editor. Unknown ids change nothing.
  void openDocument(String id) {
    if (!_editors.containsKey(id)) return;
    emit(state.copyWith(selectedId: id));
  }

  /// Returns from the editor to the list. Doc state is kept.
  void closeDocument() {
    emit(state.copyWith(clearSelected: true));
  }

  /// Renames [id] to [title] (trimmed). Blank titles keep the
  /// existing name; unknown ids change nothing.
  void renameDocument(String id, String title) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return;
    final index = state.documents.indexWhere((d) => d.id == id);
    if (index < 0) return;
    final documents = [...state.documents];
    documents[index] = documents[index].copyWith(title: trimmed);
    emit(state.copyWith(documents: documents));
  }

  /// Deletes [id]: removes its summary, closes its editor cubit,
  /// and returns to the list if it was open. Unknown ids no-op.
  void deleteDocument(String id) {
    final editor = _editors.remove(id);
    if (editor == null) return;
    unawaited(editor.close());
    emit(
      state.copyWith(
        documents: state.documents.where((d) => d.id != id).toList(),
        clearSelected: state.selectedId == id,
      ),
    );
  }

  /// The live editor cubit for [id]. Throws if [id] is unknown —
  /// unlike the mutating operations, a missing editor here is a
  /// programming error in the caller, so it stays loud.
  EditorCubit editorCubitFor(String id) {
    final cubit = _editors[id];
    if (cubit == null) {
      throw ArgumentError.value(id, 'id', 'unknown document');
    }
    return cubit;
  }

  @override
  Future<void> close() async {
    for (final editor in _editors.values) {
      await editor.close();
    }
    _editors.clear();
    return super.close();
  }
}
