// ignore: deprecated_member_use — material.dart until STACK.md adopts material_ui
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'editor_cubit.dart';

/// The whole app for now: one multiline field, a status line, reconnect.
///
/// The controller is only a view. Every state change flows:
/// user typing → cubit → doc → `render()` → state → back here,
/// where it is applied behind [_applyingRemote] so the controller
/// listener never diffs our own remote refresh as a user edit.
final class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key});

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  final TextEditingController _controller = TextEditingController();
  bool _applyingRemote = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onControllerChanged);
    context.read<EditorCubit>().connect();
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
          appBar: AppBar(title: const Text('Weft')),
          body: Column(
            children: [
              Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(
                      state.isConnected ? Icons.link : Icons.link_off,
                    ),
                  ),
                  Text(state.isConnected ? 'CONNECTED' : 'OFFLINE'),
                  const Spacer(),
                  TextButton(
                    onPressed: state.isConnected
                        ? null
                        : () => context.read<EditorCubit>().connect(),
                    child: const Text('Reconnect'),
                  ),
                ],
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
