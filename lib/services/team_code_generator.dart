import 'dart:math';

/// 8 characters of [A-Z0-9] — no cloud read needed to check local uniqueness; collision is negligible.
String generateTeamCode() {
  const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  final random = Random.secure();
  return List.generate(8, (_) => chars[random.nextInt(chars.length)]).join();
}
