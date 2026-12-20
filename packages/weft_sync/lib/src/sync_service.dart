import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:weft_core/weft_core.dart';

import 'room_code.dart';

/// Connection lifecycle of a [SyncService], mirroring PRD §10 FIG 07.
///
/// [synced] is reached only after the socket is up, backlog after
/// `lastSeq` has been merged, every pending local op has been acked,
/// and the cursor has been reported to the relay. A bare open socket
/// is [syncing], never [synced] (AGENTS §11).
enum SyncStatus {
  /// No socket, or a terminal failure (e.g. `bad_code`).
  offline,

  /// Connecting, backlog exchange in flight, or ops awaiting ack.
  syncing,

  /// Backlog + pending exchanged and cursor reported.
  synced,
}

/// Binds one [FugueDoc] to a relay hub speaking PRD §10 (see
/// `relay/ws.go` for the shipped shapes).
///
/// The service owns the socket, the offline pending queue, the
/// delivery cursor, and reconnect backoff. It mutates [doc] directly
/// on remote ops and then fires [onChanged]; the app forwards its own
/// locally minted ops via [send]. Cursor is in-memory until M2
/// persistence wires [initialLastSeq]/[lastSeq] to disk.
final class SyncService {
  SyncService({
    required this.doc,
    required String url,
    required String docId,
    required String deviceId,
    required String roomCode,
    this.onChanged,
    this.onStateChanged,
    this.onError,
    int initialLastSeq = 0,
    Duration Function(int attempt)? retryDelay,
    this.pingInterval = const Duration(seconds: 30),
  }) : _url = url,
       _docId = docId,
       _deviceId = deviceId,
       _roomCode = roomCode,
       _lastSeq = initialLastSeq,
       _retryDelay = retryDelay ?? _defaultBackoff;

  /// Document this service keeps in sync. Mutated on remote ops.
  final FugueDoc doc;

  /// Fires after a remote ops batch has been merged into [doc].
  final void Function()? onChanged;

  /// Fires when status or pending count changes: (status, pending).
  final void Function(SyncStatus status, int pendingCount)? onStateChanged;

  /// Fires with the relay error code (`bad_code`, `bad_schema`, …).
  final void Function(String code)? onError;

  /// How often a `ping` is sent on an otherwise idle socket.
  final Duration pingInterval;

  static const _maxBatchOps = 256;
  static const _maxBatchBytes = 256 * 1024;

  final String _url;
  final String _docId;
  final String _deviceId;
  final Duration Function(int attempt) _retryDelay;

  String _roomCode;
  WebSocket? _socket;
  Timer? _pingTimer;
  Timer? _reconnectTimer;
  SyncStatus _status = SyncStatus.offline;
  int _lastEmittedPending = 0;
  int _lastSeq;
  int _attempt = 0;
  bool _closed = false;
  bool _started = false;
  bool _connecting = false;
  bool _terminal = false;
  bool _backlogDrained = false;
  bool _awaitingPong = false;
  final List<Op> _pending = [];
  final Map<String, Op> _awaitingAck = {};

  /// Current lifecycle status.
  SyncStatus get status => _status;

  /// Ops minted locally that the relay has not acked yet.
  int get pendingCount => _pending.length + _awaitingAck.length;

  /// Highest relay seq received so far (the resume cursor).
  int get lastSeq => _lastSeq;

  static final Random _jitterRandom = Random();

  /// Exponential backoff 1s → 2s → 4s → 8s → 15s cap, jittered ±25%.
  static Duration _defaultBackoff(int attempt) {
    final shift = attempt - 1 > 4 ? 4 : attempt - 1;
    final base = 1000 * (1 << shift);
    final capped = base > 15000 ? 15000 : base;
    final factor = 0.75 + _jitterRandom.nextDouble() * 0.5;
    return Duration(milliseconds: (capped * factor).round());
  }

  /// Starts (or keeps) the connection attempt loop. Idempotent.
  void start() {
    if (_closed || _started) return;
    _started = true;
    unawaited(_connect());
  }

  /// Stops the service permanently: no further reconnect attempts.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _reconnectTimer?.cancel();
    _cancelPing();
    final socket = _socket;
    _socket = null;
    _backlogDrained = false;
    await socket?.close();
    _emitState();
  }

  /// Queues a locally minted [op] for the relay. Sends immediately
  /// when the socket is up; otherwise it waits for (re)connect.
  /// Ops are never dropped silently while the service is open.
  void send(Op op) {
    if (_closed) return;
    _pending.add(op);
    _flushPending();
    _emitState();
  }

  /// Updates the room code and reconnects. Clears a terminal
  /// `bad_code` failure so the retry affordance can succeed.
  /// Returns false (and does nothing) for malformed codes.
  bool updateRoomCode(String code) {
    final normalized = normalizeRoomCode(code);
    if (!isValidRoomCode(normalized)) return false;
    _roomCode = normalized;
    _terminal = false;
    _attempt = 0;
    _restartConnection();
    return true;
  }

  /// Reconnects now, resetting the backoff counter.
  void reconnect() {
    if (_closed) return;
    _attempt = 0;
    _restartConnection();
  }

  void _restartConnection() {
    _reconnectTimer?.cancel();
    _cancelPing();
    final socket = _socket;
    _socket = null;
    _backlogDrained = false;
    if (socket != null) unawaited(socket.close());
    if (!_closed) unawaited(_connect());
  }

  Future<void> _connect() async {
    if (_closed || _terminal || _socket != null || _connecting) return;
    _connecting = true;
    _emitState();
    WebSocket socket;
    try {
      socket = await WebSocket.connect(_url);
    } catch (_) {
      _connecting = false;
      _socketLost();
      return;
    }
    _connecting = false;
    if (_closed || _terminal) {
      await socket.close();
      _emitState();
      return;
    }
    _socket = socket;
    _sendFrame({
      'type': 'hello',
      'docId': _docId,
      'deviceId': _deviceId,
      'roomCode': _roomCode,
      'lastSeq': _lastSeq,
    });
    // The relay writes any backlog before answering a ping (frames
    // are ordered), so the first pong proves hello was accepted and
    // the backlog up to now has been delivered.
    _sendFrame({'type': 'ping'});
    _awaitingPong = true;
    socket.listen(
      (message) => _onFrame(message as String),
      onDone: () => _onSocketDone(socket),
      onError: (_) => _onSocketDone(socket),
    );
    _startPingTimer();
    _flushPending();
    _emitState();
  }

  void _onSocketDone(WebSocket socket) {
    if (!identical(_socket, socket)) return;
    _socket = null;
    _socketLost();
  }

  /// Cleanup + reconnect scheduling after any socket loss.
  /// [_socket] must already be null when this runs.
  void _socketLost() {
    _backlogDrained = false;
    _awaitingPong = false;
    _cancelPing();
    // Sent-but-unacked ops may or may not be stored; resending after
    // reconnect is safe because the relay dedups by opId.
    if (_awaitingAck.isNotEmpty) {
      _pending.insertAll(0, _awaitingAck.values);
      _awaitingAck.clear();
    }
    _emitState();
    if (_closed || _terminal || !_started) return;
    _attempt++;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(_retryDelay(_attempt), () {
      unawaited(_connect());
    });
  }

  void _onFrame(String message) {
    final Map<String, dynamic> frame;
    try {
      frame = jsonDecode(message) as Map<String, dynamic>;
    } catch (_) {
      return; // malformed frame: drop, never log payloads
    }
    switch (frame['type']) {
      case 'ops':
        _onOpsFrame(frame);
      case 'ack':
        _onAckFrame(frame);
      case 'pong':
        _awaitingPong = false;
        _attempt = 0;
        _backlogDrained = true;
        _emitState();
      case 'error':
        _onErrorFrame(frame);
    }
  }

  void _onOpsFrame(Map<String, dynamic> frame) {
    final entries = (frame['ops'] as List?) ?? const [];
    var maxSeq = _lastSeq;
    for (final entry in entries) {
      final wire = entry as Map<String, dynamic>;
      final op = Op.fromJson(wire['op'] as Map<String, dynamic>);
      switch (op) {
        case InsertOp():
          doc.remoteInsert(op);
        case DeleteOp():
          doc.remoteDelete(op);
      }
      final seq = wire['seq'] as int;
      if (seq > maxSeq) maxSeq = seq;
    }
    if (entries.isNotEmpty) {
      _lastSeq = maxSeq;
      // Cursor only after the batch is merged into the doc.
      _sendFrame({'type': 'cursor', 'lastSeq': _lastSeq});
      onChanged?.call();
    }
    _emitState();
  }

  void _onAckFrame(Map<String, dynamic> frame) {
    final opIds = (frame['opIds'] as List?)?.cast<String>() ?? const <String>[];
    for (final opId in opIds) {
      _awaitingAck.remove(opId);
    }
    _flushPending();
    _emitState();
  }

  void _onErrorFrame(Map<String, dynamic> frame) {
    final code = frame['code'] as String? ?? 'bad_schema';
    onError?.call(code);
    final socket = _socket;
    _socket = null;
    if (socket != null) unawaited(socket.close());
    if (code == 'bad_code') {
      // Wrong code will never succeed on retry; wait for
      // updateRoomCode()/reconnect() from the UI instead.
      _terminal = true;
      _backlogDrained = false;
      _cancelPing();
      _emitState();
      return;
    }
    _socketLost();
  }

  void _flushPending() {
    final socket = _socket;
    if (socket == null || _closed) return;
    while (_pending.isNotEmpty) {
      final chunk = <Op>[];
      var bytes = 0;
      while (_pending.isNotEmpty && chunk.length < _maxBatchOps) {
        final next = _pending.first;
        final size = utf8.encode(jsonEncode(next.toJson())).length + 48;
        if (chunk.isNotEmpty && bytes + size > _maxBatchBytes) break;
        chunk.add(_pending.removeAt(0));
        bytes += size;
      }
      for (final op in chunk) {
        _awaitingAck[op.opId] = op;
      }
      _sendFrame({
        'type': 'ops',
        'ops': [for (final op in chunk) op.toJson()],
      });
    }
  }

  void _sendFrame(Map<String, dynamic> frame) {
    _socket?.add(jsonEncode(frame));
  }

  void _startPingTimer() {
    _cancelPing();
    _pingTimer = Timer.periodic(pingInterval, (_) {
      if (_socket == null) return;
      if (_awaitingPong) {
        // Missed pong: treat as a dead socket and reconnect.
        final socket = _socket;
        _socket = null;
        if (socket != null) unawaited(socket.close());
        _socketLost();
        return;
      }
      _sendFrame({'type': 'ping'});
      _awaitingPong = true;
    });
  }

  void _cancelPing() {
    _pingTimer?.cancel();
    _pingTimer = null;
  }

  void _emitState() {
    final SyncStatus next;
    if (_closed || _terminal || (_socket == null && !_connecting)) {
      next = SyncStatus.offline;
    } else if (_socket == null ||
        _connecting ||
        !_backlogDrained ||
        pendingCount > 0) {
      next = SyncStatus.syncing;
    } else {
      next = SyncStatus.synced;
    }
    final pending = pendingCount;
    if (next == _status && pending == _lastEmittedPending) return;
    _status = next;
    _lastEmittedPending = pending;
    onStateChanged?.call(next, pending);
  }
}
