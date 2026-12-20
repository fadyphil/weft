import 'dart:math';

import 'package:checks/checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:weft_sync/weft_sync.dart';

void main() {
  group('room codes (8-char Crockford base32)', () {
    test('generated codes are valid 8-char Crockford', () {
      for (var i = 0; i < 50; i++) {
        final code = generateRoomCode(random: Random(i));
        check(code.length).equals(8);
        check(isValidRoomCode(code)).equals(true);
      }
    });

    test('seeded random is deterministic', () {
      check(generateRoomCode(random: Random(42)))
          .equals(generateRoomCode(random: Random(42)));
    });

    test('normalize trims, uppercases, drops separators', () {
      check(normalizeRoomCode('  abcd-239x ')).equals('ABCD239X');
      check(normalizeRoomCode('abcd 239x')).equals('ABCD239X');
    });

    test('validation rejects bad length and non-Crockford letters', () {
      check(isValidRoomCode('ABCD239')).equals(false); // 7 chars
      check(isValidRoomCode('ABCD239XX')).equals(false); // 9 chars
      check(isValidRoomCode('IBCD239X')).equals(false); // I excluded
      check(isValidRoomCode('ABCD239U')).equals(false); // U excluded
      check(isValidRoomCode('ABCD239!')).equals(false);
      check(isValidRoomCode('  abcd239x ')).equals(true); // normalized first
    });
  });
}
