import 'package:cloud_firestore/cloud_firestore.dart';

import 'firestore_retry.dart';

class TeamStorage {
  TeamStorage._();

  static final CollectionReference<Map<String, dynamic>> _teamsCollection =
      FirebaseFirestore.instance.collection('teams');

  static String normalizeCode(String code) => code.trim().toUpperCase();

  static Future<bool> teamExists(String teamCode) async {
    final normalizedCode = normalizeCode(teamCode);
    if (normalizedCode.isEmpty) return false;

    final doc = await runFirestoreWithRetry(
      () => _teamsCollection.doc(normalizedCode).get(),
      maxAttempts: 4,
      initialDelay: const Duration(milliseconds: 400),
      perAttemptTimeout: const Duration(seconds: 8),
    );
    return doc.exists;
  }

  static Future<void> createTeam({
    required String teamCode,
    required String coachUid,
    required String coachEmail,
  }) async {
    final normalizedCode = normalizeCode(teamCode);

    await runFirestoreWithRetry(
      () => _teamsCollection.doc(normalizedCode).set({
        'code': normalizedCode,
        'coachUid': coachUid,
        'coachEmail': coachEmail,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'memberUids': <String>[],
        'memberEmails': <String>[],
      }),
      maxAttempts: 2,
      initialDelay: const Duration(milliseconds: 300),
      perAttemptTimeout: const Duration(seconds: 6),
    );
  }

  static Future<void> addPlayerToTeam({
    required String teamCode,
    required String playerUid,
    required String playerEmail,
  }) async {
    final normalizedCode = normalizeCode(teamCode);
    final teamRef = _teamsCollection.doc(normalizedCode);
    final teamSnapshot = await runFirestoreWithRetry(
      () => teamRef.get(),
      maxAttempts: 4,
      initialDelay: const Duration(milliseconds: 400),
      perAttemptTimeout: const Duration(seconds: 8),
    );

    if (!teamSnapshot.exists) {
      throw StateError('Team code not found.');
    }

    await runFirestoreWithRetry(
      () => teamRef.update({
        'updatedAt': FieldValue.serverTimestamp(),
        'memberUids': FieldValue.arrayUnion([playerUid]),
        'memberEmails': FieldValue.arrayUnion([playerEmail]),
      }),
      maxAttempts: 4,
      initialDelay: const Duration(milliseconds: 400),
      perAttemptTimeout: const Duration(seconds: 8),
    );
  }
}
