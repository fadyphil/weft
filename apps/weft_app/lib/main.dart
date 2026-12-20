// ignore: deprecated_member_use — material.dart until STACK.md adopts material_ui
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'docs/doc_list_cubit.dart';
import 'docs/doc_list_screen.dart';

/// Run flags:
///   --dart-define=REPLICA_ID=phoneA   (must differ per device)
///
/// Offline only in #5: no relay URL, no socket. Every document is an
/// in-memory `FugueDoc` owned by [DocListCubit]; networking arrives
/// with the walking skeleton (#6).
void main() {
  const replicaId = String.fromEnvironment(
    'REPLICA_ID',
    defaultValue: 'phoneA',
  );

  runApp(WeftApp(docListCubit: DocListCubit(replicaId: replicaId)));
}

final class WeftApp extends StatelessWidget {
  const WeftApp({required this.docListCubit, super.key});

  final DocListCubit docListCubit;

  @override
  Widget build(BuildContext context) {
    return BlocProvider<DocListCubit>.value(
      value: docListCubit,
      child: const MaterialApp(home: DocListScreen()),
    );
  }
}
