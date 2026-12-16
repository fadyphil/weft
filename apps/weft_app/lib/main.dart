// ignore: deprecated_member_use — material.dart until STACK.md adopts material_ui
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:weft_core/weft_core.dart';
import 'package:weft_sync/weft_sync.dart';

import 'editor/editor_cubit.dart';
import 'editor/editor_screen.dart';

/// Run flags:
///   --dart-define=REPLICA_ID=phoneA   (must differ per device)
///   --dart-define=RELAY_URL=ws://192.168.1.10:8080
/// Defaults suit desktop/`flutter run -d linux` against a local relay.
/// Android emulator: RELAY_URL=ws://10.0.2.2:8080
void main() {
  const replicaId = String.fromEnvironment(
    'REPLICA_ID',
    defaultValue: 'phoneA',
  );
  const relayUrl = String.fromEnvironment(
    'RELAY_URL',
    defaultValue: 'ws://localhost:8080',
  );

  late final EditorCubit cubit;
  final client = SyncClient(
    doc: FugueDoc(replicaId),
    url: relayUrl,
    onChanged: () => cubit.onRemoteChanged(),
    onStatusChanged: (status) =>
        cubit.onConnectionChanged(status == SyncStatus.connected),
  );
  cubit = EditorCubit(client);

  runApp(WeftApp(cubit: cubit));
}

final class WeftApp extends StatelessWidget {
  const WeftApp({required this.cubit, super.key});

  final EditorCubit cubit;

  @override
  Widget build(BuildContext context) {
    return BlocProvider<EditorCubit>.value(
      value: cubit,
      child: const MaterialApp(home: EditorScreen()),
    );
  }
}
