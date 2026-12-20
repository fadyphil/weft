// ignore: deprecated_member_use — material.dart until STACK.md adopts material_ui
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'editor_cubit.dart';

/// One document's editor: a multiline field plus the parked sync badge.
///
/// The controller is only a view. Every state change flows:
/// user typing → cubit → doc → `render()` → state → back here,
/// where it is applied behind [_applyingRemote] so the controller
/// listener never diffs our own refresh as a user edit.
///
/// Offline only in #5: the badge is parked `OFFLINE` (amber icon +
/// label, never colour alone) until #6 wires the real lifecycle.
final class EditorScreen extends StatefulWidget {
  const EditorScreen({required this.title, this.onBack, super.key});

  /// Document title shown in the app bar.
  final String title;

  /// Returns to the document list; null hides the back button.
  final VoidCallback? onBack;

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
              const Padding(
                padding: EdgeInsets.all(8),
                child: Row(
                  children: [
                    Icon(Icons.cloud_off_outlined, color: Colors.amber),
                    SizedBox(width: 8),
                    Text('OFFLINE', style: TextStyle(color: Colors.amber)),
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
}
