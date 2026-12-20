// ignore: deprecated_member_use — material.dart until STACK.md adopts material_ui
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../editor/editor_cubit.dart';
import '../editor/editor_screen.dart';
import 'doc_list_cubit.dart';

/// Document list and navigation root (#5).
///
/// Shows the list, or the open document's editor when the cubit has
/// a selection. The editor cubit is provided (not owned) by
/// [DocListCubit], so it survives trips back to the list.
final class DocListScreen extends StatelessWidget {
  const DocListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DocListCubit, DocListState>(
      builder: (context, state) {
        final selectedId = state.selectedId;
        if (selectedId != null) {
          final summary = state.documents.firstWhere((d) => d.id == selectedId);
          final cubit = context.read<DocListCubit>();
          return BlocProvider<EditorCubit>.value(
            value: cubit.editorCubitFor(selectedId),
            child: EditorScreen(
              title: summary.title,
              onBack: cubit.closeDocument,
            ),
          );
        }
        return _buildList(context, state);
      },
    );
  }

  Widget _buildList(BuildContext context, DocListState state) {
    final cubit = context.read<DocListCubit>();
    return Scaffold(
      appBar: AppBar(title: const Text('Weft')),
      body: state.documents.isEmpty
          ? const Center(child: Text('No documents yet'))
          : ListView.builder(
              itemCount: state.documents.length,
              itemBuilder: (context, index) {
                final doc = state.documents[index];
                return ListTile(
                  title: Text(doc.title),
                  onTap: () => cubit.openDocument(doc.id),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit_outlined),
                        tooltip: 'Rename',
                        onPressed: () => _rename(context, doc),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outlined),
                        tooltip: 'Delete',
                        onPressed: () => _confirmDelete(context, doc),
                      ),
                    ],
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          final id = cubit.createDocument();
          cubit.openDocument(id);
        },
        child: const Icon(Icons.add),
      ),
    );
  }

  Future<void> _rename(BuildContext context, DocSummary doc) async {
    final controller = TextEditingController(text: doc.title);
    final cubit = context.read<DocListCubit>();
    final title = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename document'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Title'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (title != null) cubit.renameDocument(doc.id, title);
  }

  Future<void> _confirmDelete(BuildContext context, DocSummary doc) async {
    final cubit = context.read<DocListCubit>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete document?'),
        content: Text('“${doc.title}” will be removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed ?? false) cubit.deleteDocument(doc.id);
  }
}
