import 'account_profile_storage.dart';
import 'pending_team_sync.dart';
import 'team_storage.dart';
import 'user_storage.dart';

/// Restores role and team code into local storage from Firestore after sign-in
/// (or when the profile screen loads with missing cached fields).
class UserProfileBootstrap {
  UserProfileBootstrap._();

  static Future<void> syncFromCloudForUid(String uid) async {
    await PendingTeamSync.trySyncToFirestore();
    try {
      final profile = await AccountProfileStorage.fetchProfileByUid(uid);
      if (profile != null) {
        await UserStorage.setUserRole(profile.role);
        await UserStorage.setTeamCode(profile.teamCode);
        return;
      }
    } catch (_) {
      // Fall through to pending coach data if Firestore is unreachable.
    }

    final pending = await PendingTeamSync.getPending();
    if (pending != null && pending.coachUid == uid) {
      await UserStorage.setUserRole('Coach');
      await UserStorage.setTeamCode(TeamStorage.normalizeCode(pending.teamCode));
    }
  }
}
