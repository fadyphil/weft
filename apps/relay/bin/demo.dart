import 'dart:async';
import 'dart:io';

import 'package:weft_core/weft_core.dart';
import 'package:weft_sync/weft_sync.dart';

Future<void> main() async {
  final r1 = FugueDoc('r1');
  final r2 = FugueDoc('r2');

  final c1 = SyncClient(doc: r1, url: 'ws://localhost:8080');
  final c2 = SyncClient(doc: r2, url: 'ws://localhost:8080');

  await c1.connect();
  await c2.connect();

  c1.insert(0, 'A');
  c2.insert(0, 'B');

  await Future.delayed(const Duration(milliseconds: 100));
  print('phase 1: r1="${c1.render()}" r2="${c2.render()}"');
  if (c1.render() != c2.render()) {
    print('FAIL: divergence');
    exit(1);
  }
  if (c1.render() != 'AB' || c2.render() != 'AB') {
    print('FAIL: unexpected render');
    exit(1);
  }

  c1.delete(0);
  c2.insert(c2.render().length, 'C');

  await Future.delayed(const Duration(milliseconds: 100));
  print('phase 2: r1="${c1.render()}" r2="${c2.render()}"');
  if (c1.render() != c2.render()) {
    print('FAIL: divergence');
    exit(1);
  }

  if (c1.render() != 'BC' || c2.render() != 'BC') {
    print('FAIL: unexpected render');
    print(c2.render());
    exit(1);
  }

  await c2.close();
  await Future.delayed(const Duration(milliseconds: 100));
  c1.insert(2, 'D');
  await Future.delayed(const Duration(milliseconds: 100));

  await c2.connect();
  await Future.delayed(const Duration(milliseconds: 100));

  print('phase 3: r1="${c1.render()}" r2="${c2.render()}"');
  if (c1.render() != c2.render()) {
    print('FAIL: divergence');
    exit(1);
  }
  if (c1.render() != 'BCD' || c2.render() != 'BCD') {
    print('FAIL: unexpected render');
    exit(1);
  }
  await c1.close();
  await Future.delayed(const Duration(milliseconds: 100));

  final r3 = FugueDoc('r1');
  final c3 = SyncClient(doc: r3, url: 'ws://localhost:8080');
  await c3.connect();
  await Future.delayed(const Duration(milliseconds: 100));

  c3.insert(c3.render().length, 'E'); // index 3, mints (r1,2) / r1:3
  await Future.delayed(const Duration(milliseconds: 100));

  print('phase 4: r2="${c2.render()}" r3="${c3.render()}"');
  if (c2.render() != 'BCDE' || c3.render() != 'BCDE') {
    print('FAIL');
    exit(1);
  }

  print('PASS');

  await c2.close();
  await c3.close();
}
