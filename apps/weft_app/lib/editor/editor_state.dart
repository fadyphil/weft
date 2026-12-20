import 'package:weft_sync/weft_sync.dart';

/// Immutable editor state: rendered text plus mirrored sync state.
///
/// The text is always the last `FugueDoc.render()` output; the screen
/// never shows a string that came from anywhere else. Sync fields are
/// mirrors owned by `weft_sync`'s SyncService (status machine lives
/// there); this cubit only re-emits them for the badge.
final class EditorState {
  const EditorState({
    this.text = '',
    this.syncStatus = SyncStatus.offline,
    this.pendingCount = 0,
    this.syncErrorCode,
  });

  /// Text last rendered from the doc. The screen's only text source.
  final String text;

  /// Mirrored sync lifecycle (OFFLINE → SYNCING → SYNCED).
  final SyncStatus syncStatus;

  /// Locally minted ops the relay has not acked yet.
  final int pendingCount;

  /// Last relay error code (e.g. `bad_code`), or null. Cleared when
  /// the service next reports [SyncStatus.synced].
  final String? syncErrorCode;

  EditorState copyWith({
    String? text,
    SyncStatus? syncStatus,
    int? pendingCount,
    String? syncErrorCode,
    bool clearSyncError = false,
  }) {
    return EditorState(
      text: text ?? this.text,
      syncStatus: syncStatus ?? this.syncStatus,
      pendingCount: pendingCount ?? this.pendingCount,
      syncErrorCode: clearSyncError
          ? null
          : (syncErrorCode ?? this.syncErrorCode),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is EditorState &&
      other.text == text &&
      other.syncStatus == syncStatus &&
      other.pendingCount == pendingCount &&
      other.syncErrorCode == syncErrorCode;

  @override
  int get hashCode =>
      Object.hash(text, syncStatus, pendingCount, syncErrorCode);
}
