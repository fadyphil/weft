// ignore: deprecated_member_use — material.dart until STACK.md adopts material_ui
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:weft_sync/weft_sync.dart';

import 'editor_cubit.dart';

/// One document's editor: a multiline field plus the sync badge.
///
/// The controller is only a view. Every state change flows:
/// user typing → cubit → doc → `render()` → state → back here,
/// where it is applied behind [_applyingRemote] so the controller
/// listener never diffs our own refresh as a user edit.
///
/// The badge always shows icon *and* label (never colour alone):
/// OFFLINE (amber), SYNCING, or SYNCED (green) — mirroring the sync
/// service's state machine, which only reports SYNCED after backlog
/// and pending ops have been exchanged and the cursor reported.
final class EditorScreen extends StatefulWidget {
  const EditorScreen({
    required this.title,
    required this.roomCode,
    this.onBack,
    this.onReconnect,
    this.onFixCode,
    super.key,
  });

  /// Document title shown in the app bar.
  final String title;

  /// 8-char room code other devices join with.
  final String roomCode;

  /// Returns to the document list; null hides the back button.
  final VoidCallback? onBack;

  /// Manual reconnect (shown while OFFLINE); null hides the button.
  final VoidCallback? onReconnect;

  /// Re-enter the room code after a sync error (e.g. `bad_code`).
  final VoidCallback? onFixCode;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  final TextEditingController _controller = TextEditingController();
  bool _applyingRemote = false;

  @override
  void initState() {
    super.initState();
    // Seed from render() before listening, so reopening a doc shows
    // its text without the listener mistaking it for a user edit.
    _controller.text = context.read<EditorCubit>().state.text;
    _controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (_applyingRemote) return;
    context.read<EditorCubit>().onUserTextChanged(_controller.text);
  }

  void _applyStateText(String text) {
    if (_controller.text == text) return;
    _applyingRemote = true;
    final selection = _controller.selection;
    _controller.value = TextEditingValue(
      text: text,
      selection: selection.copyWith(
        baseOffset: selection.baseOffset.clamp(0, text.length),
        extentOffset: selection.extentOffset.clamp(0, text.length),
      ),
    );
    _applyingRemote = false;
  }

  Future<void> _copyRoomCode() async {
    await Clipboard.setData(ClipboardData(text: widget.roomCode));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Room code copied')));
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<EditorCubit, EditorState>(
      listener: (context, state) => _applyStateText(state.text),
      builder: (context, state) {
        return Scaffold(
          appBar: AppBar(
            title: Text(widget.title),
            leading: widget.onBack == null
                ? null
                : IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: widget.onBack,
                  ),
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    _badge(state),
                    if (state.pendingCount > 0) ...[
                      const SizedBox(width: 8),
                      Text('${state.pendingCount} pending'),
                    ],
                    const Spacer(),
                    Text('Code ${widget.roomCode}'),
                    IconButton(
                      icon: const Icon(Icons.copy),
                      tooltip: 'Copy room code',
                      onPressed: _copyRoomCode,
                    ),
                    if (state.syncStatus == SyncStatus.offline &&
                        widget.onReconnect != null)
                      IconButton(
                        icon: const Icon(Icons.refresh),
                        tooltip: 'Reconnect',
                        onPressed: widget.onReconnect,
                      ),
                  ],
                ),
              ),
              if (state.syncErrorCode != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline, color: Colors.red),
                      const SizedBox(width: 8),
                      Text('Sync error: ${state.syncErrorCode}'),
                      const Spacer(),
                      if (widget.onFixCode != null)
                        TextButton(
                          onPressed: widget.onFixCode,
                          child: const Text('Enter code again'),
                        ),
                    ],
                  ),
                ),
              const Divider(height: 1),
              Expanded(
                child: TextField(
                  controller: _controller,
                  maxLines: null,
                  expands: true,
                  textAlignVertical: TextAlignVertical.top,
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.all(12),
                    hintText: 'Type here…',
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _badge(EditorState state) {
    final (
      IconData icon,
      String label,
      Color color,
    ) = switch (state.syncStatus) {
      SyncStatus.offline => (Icons.cloud_off_outlined, 'OFFLINE', Colors.amber),
      SyncStatus.syncing => (Icons.sync, 'SYNCING', Colors.blueGrey),
      SyncStatus.synced => (Icons.cloud_done_outlined, 'SYNCED', Colors.green),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color),
        const SizedBox(width: 8),
        Text(label, style: TextStyle(color: color)),
      ],
    );
  }
}
