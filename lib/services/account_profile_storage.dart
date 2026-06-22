import 'package:cloud_firestore/cloud_firestore.dart';

import 'firestore_retry.dart';
import 'team_storage.dart';

/// Role and team code loaded from Firestore for the signed-in user.
class AccountProfile {
  const AccountProfile({required this.role, required this.teamCode});

  final String role;
  final String teamCode;
}

/// Per-user profile rows in [coaches] and [players] (document id = Firebase Auth uid).
class AccountProfileStorage {
  AccountProfileStorage._();

  static final _coaches = FirebaseFirestore.instance.collection('coaches');
  static final _players = FirebaseFirestore.instance.collection('players');

  static Future<void> registerCoach({
    required String uid,
    required String email,
    required String teamCode,
  }) async {
    final code = TeamStorage.normalizeCode(teamCode);
    await runFirestoreWithRetry(
      () => _coaches.doc(uid).set(
            {
              'userId': uid,
              'email': email,
              'teamCode': code,
              'role': 'Coach',
              'createdAt': FieldValue.serverTimestamp(),
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          ),
      maxAttempts: 2,
      initialDelay: const Duration(milliseconds: 300),
      perAttemptTimeout: const Duration(seconds: 8),
    );
  }

  static Future<void> registerPlayer({
    required String uid,
    required String email,
    required String teamCode,
  }) async {
    final code = TeamStorage.normalizeCode(teamCode);
    await runFirestoreWithRetry(
      () => _players.doc(uid).set(
            {
              'userId': uid,
              'email': email,
              'teamCode': code,
              'role': 'Player',
              'createdAt': FieldValue.serverTimestamp(),
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          ),
      maxAttempts: 2,
      initialDelay: const Duration(milliseconds: 300),
      perAttemptTimeout: const Duration(seconds: 8),
    );
  }

  /// Loads coach profile first, then player. Returns null if neither doc exists or has no team code.
  static Future<AccountProfile?> fetchProfileByUid(String uid) async {
    final coachSnap = await runFirestoreWithRetry(
      () => _coaches.doc(uid).get(),
      maxAttempts: 4,
      initialDelay: const Duration(milliseconds: 300),
      perAttemptTimeout: const Duration(seconds: 8),
    );
    if (coachSnap.exists) {
      final data = coachSnap.data();
      if (data != null) {
        final raw = data['teamCode'];
        if (raw is String && raw.trim().isNotEmpty) {
          final roleRaw = data['role'];
          final role =
              roleRaw is String && roleRaw.isNotEmpty ? roleRaw : 'Coach';
          return AccountProfile(
            role: role,
            teamCode: TeamStorage.normalizeCode(raw),
          );
        }
      }
    }

    final playerSnap = await runFirestoreWithRetry(
      () => _players.doc(uid).get(),
      maxAttempts: 4,
      initialDelay: const Duration(milliseconds: 300),
      perAttemptTimeout: const Duration(seconds: 8),
    );
    if (playerSnap.exists) {
      final data = playerSnap.data();
      if (data != null) {
        final raw = data['teamCode'];
        if (raw is String && raw.trim().isNotEmpty) {
          final roleRaw = data['role'];
          final role =
              roleRaw is String && roleRaw.isNotEmpty ? roleRaw : 'Player';
          return AccountProfile(
            role: role,
            teamCode: TeamStorage.normalizeCode(raw),
          );
        }
      }
    }
    return null;
  }
}
