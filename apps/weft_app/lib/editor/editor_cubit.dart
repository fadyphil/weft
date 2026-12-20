import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:weft_core/weft_core.dart';
import 'package:weft_sync/weft_sync.dart';

import 'editor_state.dart';
import 'text_diff.dart';

export 'editor_state.dart';

/// Thin bridge between the text field and one [FugueDoc].
///
/// Local: user text → rune diff → `localInsert`/`localDelete` ops,
/// each forwarded to [onLocalOp] (the sync layer's send sink).
/// Remote: [onRemoteChanged] (bell from the sync layer) → compare
/// `render()` against shown text → emit if different.
/// Sync: [onSyncStateChanged]/[onSyncError] mirror the service's
/// state machine into [EditorState] for the badge; this cubit never
/// touches a socket.
final class EditorCubit extends Cubit<EditorState> {
  EditorCubit(this._doc, {void Function(Op op)? onLocalOp})
    : _onLocalOp = onLocalOp,
      super(EditorState(text: _doc.render()));

  final FugueDoc _doc;
  final void Function(Op op)? _onLocalOp;

  /// Forward a user-driven text change to the doc as rune edits,
  /// forwarding every minted op to the sync sink.
  void onUserTextChanged(String newText) {
    for (final edit in diffTextByRunes(state.text, newText)) {
      final Op op = switch (edit) {
        DeleteRune(:final index) => _doc.localDelete(index),
        InsertRune(:final index, :final rune) => _doc.localInsert(index, rune),
      };
      _onLocalOp?.call(op);
    }
    if (!isClosed) emit(state.copyWith(text: _doc.render()));
  }

  /// Bell for a remote merge into the doc (wired by the sync layer).
  /// Re-render only if the visible text actually changed.
  /// No-ops after close: teardown closes sync and editor in any
  /// order, and a late bell must not throw.
  void onRemoteChanged() {
    if (isClosed) return;
    final rendered = _doc.render();
    if (rendered != state.text) {
      emit(state.copyWith(text: rendered));
    }
  }

  /// Mirrors a sync status/pending update from the sync layer.
  /// Reporting `synced` clears any previous error code.
  /// No-ops after close (see [onRemoteChanged]).
  void onSyncStateChanged(SyncStatus status, int pendingCount) {
    if (isClosed) return;
    emit(
      state.copyWith(
        syncStatus: status,
        pendingCount: pendingCount,
        clearSyncError: status == SyncStatus.synced,
      ),
    );
  }

  /// Mirrors a relay error code (e.g. `bad_code`) for the retry UI.
  /// No-ops after close (see [onRemoteChanged]).
  void onSyncError(String code) {
    if (isClosed) return;
    emit(state.copyWith(syncErrorCode: code));
  }
}
