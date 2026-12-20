import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:weft_core/weft_core.dart';

import 'editor_state.dart';
import 'text_diff.dart';

export 'editor_state.dart';

/// Thin bridge between the text field and one [FugueDoc].
///
/// Local: user text → rune diff → `localInsert`/`localDelete` ops.
/// Remote: [onRemoteChanged] (the bell #6 wires to the sync layer)
/// → compare `render()` against shown text → emit if different.
///
/// Offline only in #5: no socket, no sync client. The doc is the
/// whole world; every visible string comes from `render()`.
final class EditorCubit extends Cubit<EditorState> {
  EditorCubit(this._doc) : super(EditorState(text: _doc.render()));

  final FugueDoc _doc;

  /// Forward a user-driven text change to the doc as rune edits.
  void onUserTextChanged(String newText) {
    for (final edit in diffTextByRunes(state.text, newText)) {
      switch (edit) {
        case DeleteRune(:final index):
          _doc.localDelete(index);
        case InsertRune(:final index, :final rune):
          _doc.localInsert(index, rune);
      }
    }
    emit(state.copyWith(text: _doc.render()));
  }

  /// Bell for a remote merge into the doc (wired by #6's sync layer).
  /// Re-render only if the visible text actually changed.
  void onRemoteChanged() {
    final rendered = _doc.render();
    if (rendered != state.text) {
      emit(state.copyWith(text: rendered));
    }
  }
}
