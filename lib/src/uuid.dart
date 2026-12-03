import 'dart:math' as math;

/// Cross-environment RFC 4122 v4 UUID generator.
String generateUuid() {
  final rng = math.Random.secure();
  final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;

  final sb = StringBuffer();
  for (var i = 0; i < 16; i++) {
    sb.write(bytes[i].toRadixString(16).padLeft(2, '0'));
    if (i == 3 || i == 5 || i == 7 || i == 9) sb.write('-');
  }
  return sb.toString();
}
