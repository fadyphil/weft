import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:weft_sync/weft_sync.dart';

import 'editor_state.dart';
import 'text_diff.dart';

export 'editor_state.dart';

/// Thin bridge between the text field and [SyncClient].
///
/// Local: user text → rune diff → insert/delete ops.
/// Remote: [onRemoteChanged] (wired to `SyncClient.onChanged` in main)
/// → compare `render()` against shown text → emit if different.
final class EditorCubit extends Cubit<EditorState> {
  EditorCubit(this._client) : super(const EditorState());

  final SyncClient _client;

  /// Open the socket. Failures leave [EditorState.isConnected] false;
  /// the reconnect button simply calls this again.
  Future<void> connect() async {
    if (state.isConnected) return;
    try {
      await _client.connect();
      emit(state.copyWith(isConnected: true));
    } catch (_) {
      emit(state.copyWith(isConnected: false));
    }
  }

  /// Live connection state from `SyncClient.onStatusChanged`:
  /// fires on socket up/down whenever it happens, not just at startup.
  void onConnectionChanged(bool connected) {
    if (state.isConnected != connected) {
      emit(state.copyWith(isConnected: connected));
    }
  }

  /// Forward a user-driven text change to the doc as rune edits.
  void onUserTextChanged(String newText) {
    for (final edit in diffTextByRunes(state.text, newText)) {
      switch (edit) {
        case DeleteRune(:final index):
          _delete(index);
        case InsertRune(:final index, :final rune):
          _insert(index, rune);
      }
    }
    emit(state.copyWith(text: _client.render()));
  }

  /// Bell from `SyncClient.onChanged`: a remote op was merged.
  /// Re-render only if the visible text actually changed.
  void onRemoteChanged() {
    final rendered = _client.render();
    if (rendered != state.text) {
      emit(state.copyWith(text: rendered));
    }
  }

  void _insert(int index, String rune) => _client.insert(index, rune);

  void _delete(int index) => _client.delete(index);
}
