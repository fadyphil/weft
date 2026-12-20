import 'dart:math';

/// Crockford base32 alphabet: digits plus letters excluding I, L, O, U
/// (visually ambiguous) — 32 symbols, exactly 5 bits each.
const crockfordAlphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

/// Length of a room code: 8 chars ≈ 40 bits of bearer-secret entropy.
const roomCodeLength = 8;

final _validChars = crockfordAlphabet.split('').toSet();

/// Generates a random room code. Pass a seeded [random] in tests for
/// deterministic output; defaults to a cryptographically secure source.
String generateRoomCode({Random? random}) {
  final source = random ?? Random.secure();
  return List.generate(
    roomCodeLength,
    (_) => crockfordAlphabet[source.nextInt(crockfordAlphabet.length)],
  ).join();
}

/// Normalizes user-entered code text: trims, uppercases, and drops
/// internal spaces and hyphens (common grouping separators).
String normalizeRoomCode(String input) {
  return input.trim().toUpperCase().replaceAll(' ', '').replaceAll('-', '');
}

/// True when [code] (after normalization) is exactly [roomCodeLength]
/// Crockford characters.
bool isValidRoomCode(String code) {
  final normalized = normalizeRoomCode(code);
  if (normalized.length != roomCodeLength) return false;
  return normalized.split('').every(_validChars.contains);
}
