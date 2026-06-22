import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_profile_storage.dart';
import 'team_storage.dart';

/// If Firestore is down during coach sign-up, we persist a pending register here
/// and [trySyncToFirestore] will push to `teams` when the cloud is reachable.
class PendingTeamSync {
  PendingTeamSync._();

  static const _key = 'pending_team_register_v1';

  static Future<bool> get hasPending async {
    final p = await SharedPreferences.getInstance();
    return p.getString(_key) != null;
  }

  static Future<void> save({
    required String teamCode,
    required String coachUid,
    required String coachEmail,
  }) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      _key,
      jsonEncode({
        'teamCode': teamCode,
        'coachUid': coachUid,
        'coachEmail': coachEmail,
        'at': DateTime.now().toIso8601String(),
      }),
    );
  }

  static Future<void> clear() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_key);
  }

  static Future<({String teamCode, String coachUid, String coachEmail})?>
      getPending() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    if (raw == null) return null;
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return (
      teamCode: map['teamCode'] as String,
      coachUid: map['coachUid'] as String,
      coachEmail: map['coachEmail'] as String,
    );
  }

  /// Returns true if nothing left to do (synced or no pending), false if still pending.
  static Future<bool> trySyncToFirestore() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;

    final pending = await getPending();
    if (pending == null) return true;

    if (pending.coachUid != user.uid) {
      await clear();
      return true;
    }

    try {
      await TeamStorage.createTeam(
        teamCode: pending.teamCode,
        coachUid: pending.coachUid,
        coachEmail: pending.coachEmail,
      );
      try {
        await AccountProfileStorage.registerCoach(
          uid: pending.coachUid,
          email: pending.coachEmail,
          teamCode: pending.teamCode,
        );
      } catch (_) {}
      await clear();
      return true;
    } on FirebaseException {
      return false;
    } catch (_) {
      return false;
    }
  }
}
