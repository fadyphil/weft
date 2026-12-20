// ignore: deprecated_member_use — material.dart until STACK.md adopts material_ui
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'docs/doc_list_cubit.dart';
import 'docs/doc_list_screen.dart';

/// Run flags:
///   --dart-define=REPLICA_ID=phoneA   (must differ per device)
///   --dart-define=RELAY_URL=ws://192.168.1.10:8080/ws
/// Defaults suit desktop/`flutter run -d linux` against a local relay.
/// Android emulator: RELAY_URL=ws://10.0.2.2:8080/ws
void main() {
  const replicaId = String.fromEnvironment(
    'REPLICA_ID',
    defaultValue: 'phoneA',
  );
  const relayUrl = String.fromEnvironment(
    'RELAY_URL',
    defaultValue: 'ws://localhost:8080/ws',
  );

  runApp(
    WeftApp(
      docListCubit: DocListCubit(replicaId: replicaId, relayUrl: relayUrl),
    ),
  );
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
