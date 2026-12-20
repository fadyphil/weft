import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';
import 'package:weft_core/weft_core.dart';
import 'package:weft_sync/weft_sync.dart';

import '../editor/editor_cubit.dart';
import 'doc_list_state.dart';

export 'doc_list_state.dart';

/// In-memory document registry (#5; persistence is M2).
///
/// Owns, per document, one [EditorCubit] + `FugueDoc` and — when a
/// [relayUrl] is configured — one [SyncService] bound to the same
/// doc. Sync starts on create/join and is closed with the doc.
/// State exposes only [DocSummary] rows and the selected id; live
/// objects stay behind [editorCubitFor].
///
/// All operations are total: unknown ids and blank renames are
/// no-ops rather than errors, because the UI can legitimately race
/// (e.g. deleting the doc that is open). `joinDocument` reports
/// failure by returning false (typed `bad_code` stays in the sync
/// layer's error callback for the editor retry affordance).
final class DocListCubit extends Cubit<DocListState> {
  DocListCubit({
    required String replicaId,
    String? relayUrl,
    String Function()? idGenerator,
    String Function()? roomCodeGenerator,
  }) : _replicaId = replicaId,
       _relayUrl = relayUrl,
       _idGenerator = idGenerator ?? _uuidV4,
       _roomCodeGenerator = roomCodeGenerator ?? generateRoomCode,
       super(const DocListState());

  static const _uuid = Uuid();

  static String _uuidV4() => _uuid.v4();

  final String _replicaId;
  final String? _relayUrl;
  final String Function() _idGenerator;
  final String Function() _roomCodeGenerator;
  final Map<String, _DocRuntime> _runtime = {};

  /// Fallback title for new docs and blank input.
  static const defaultTitle = 'Untitled';

  /// Relay WebSocket URL, or null for offline-only documents.
  String? get relayUrl => _relayUrl;

  /// Creates a document (not yet opened) and returns its id.
  /// A blank or absent [title] becomes [defaultTitle]. A fresh room
  /// code is generated; if a relay is configured, syncing starts.
  String createDocument({String? title}) {
    final id = _idGenerator();
    final trimmed = title?.trim() ?? '';
    final roomCode = _roomCodeGenerator();
    _createRuntime(id: id, roomCode: roomCode);
    _appendSummary(
      DocSummary(
        id: id,
        title: trimmed.isEmpty ? defaultTitle : trimmed,
        roomCode: roomCode,
      ),
    );
    return id;
  }

  /// Joins the document identified by [roomCode] (any case, grouping
  /// separators ignored) via the relay's join endpoint, opens it,
  /// and starts syncing. Returns false — creating nothing — for
  /// malformed codes, unknown codes (`bad_code`), or when no relay
  /// is configured. Joining an already-open doc just reopens it.
  Future<bool> joinDocument(String roomCode) async {
    final url = _relayUrl;
    if (url == null) return false;
    final normalized = normalizeRoomCode(roomCode);
    if (!isValidRoomCode(normalized)) return false;
    final String docId;
    try {
      docId = await resolveDocIdByRoomCode(relayUrl: url, roomCode: normalized);
    } on RoomCodeRejectedException {
      return false;
    }
    if (!_runtime.containsKey(docId)) {
      _createRuntime(id: docId, roomCode: normalized);
      _appendSummary(
        DocSummary(id: docId, title: defaultTitle, roomCode: normalized),
      );
    }
    openDocument(docId);
    return true;
  }

  /// Corrects the room code for [id] and reconnects. Returns false
  /// for unknown ids or malformed codes (nothing changes).
  bool updateRoomCode(String id, String roomCode) {
    final runtime = _runtime[id];
    if (runtime?.sync == null) return false;
    if (!runtime!.sync!.updateRoomCode(roomCode)) return false;
    final normalized = normalizeRoomCode(roomCode);
    final index = state.documents.indexWhere((d) => d.id == id);
    if (index < 0) return true;
    final documents = [...state.documents];
    documents[index] = documents[index].copyWith(roomCode: normalized);
    emit(state.copyWith(documents: documents));
    return true;
  }

  /// Manually reconnects [id]'s sync service (badge retry button).
  void reconnectDocument(String id) {
    _runtime[id]?.sync?.reconnect();
  }

  /// Opens [id] in the editor. Unknown ids change nothing.
  void openDocument(String id) {
    if (!_runtime.containsKey(id)) return;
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

  /// Deletes [id]: removes its summary, closes its editor cubit and
  /// sync service, and returns to the list if it was open.
  /// Unknown ids no-op.
  void deleteDocument(String id) {
    final runtime = _runtime.remove(id);
    if (runtime == null) return;
    if (runtime.sync != null) unawaited(runtime.sync!.close());
    unawaited(runtime.editor.close());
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
    final runtime = _runtime[id];
    if (runtime == null) {
      throw ArgumentError.value(id, 'id', 'unknown document');
    }
    return runtime.editor;
  }

  void _createRuntime({required String id, required String roomCode}) {
    final doc = FugueDoc(_replicaId);
    SyncService? sync;
    final editor = EditorCubit(doc, onLocalOp: (op) => sync?.send(op));
    final relayUrl = _relayUrl;
    if (relayUrl != null) {
      sync = SyncService(
        doc: doc,
        url: relayUrl,
        docId: id,
        deviceId: _replicaId,
        roomCode: roomCode,
        onChanged: editor.onRemoteChanged,
        onStateChanged: editor.onSyncStateChanged,
        onError: editor.onSyncError,
      );
    }
    _runtime[id] = _DocRuntime(editor: editor, sync: sync);
    sync?.start();
  }

  void _appendSummary(DocSummary summary) {
    emit(state.copyWith(documents: [...state.documents, summary]));
  }

  @override
  Future<void> close() async {
    for (final runtime in _runtime.values) {
      if (runtime.sync != null) await runtime.sync!.close();
      await runtime.editor.close();
    }
    _runtime.clear();
    return super.close();
  }
}

/// Live per-document objects owned by [DocListCubit]. Never in state.
final class _DocRuntime {
  const _DocRuntime({required this.editor, required this.sync});

  final EditorCubit editor;
  final SyncService? sync;
}
