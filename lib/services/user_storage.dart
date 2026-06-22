import 'package:shared_preferences/shared_preferences.dart';

class UserStorage {
  static const String _keyEmail = 'user_email';
  static const String _keyPassword = 'user_password';
  static const String _keyDateJoined = 'user_date_joined';
  static const String _keyProfilePicture = 'user_profile_picture';
  static const String _keyUserRole = 'user_role';
  static const String _keyTeamCode = 'user_team_code';

  static Future<String?> getEmail() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyEmail);
  }

  static Future<void> setEmail(String email) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyEmail, email);
  }

  static Future<String?> getPassword() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyPassword);
  }

  static Future<void> setPassword(String password) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyPassword, password);
  }

  static Future<DateTime?> getDateJoined() async {
    final prefs = await SharedPreferences.getInstance();
    final dateString = prefs.getString(_keyDateJoined);
    if (dateString == null) return null;
    return DateTime.parse(dateString);
  }

  static Future<void> setDateJoined(DateTime date) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyDateJoined, date.toIso8601String());
  }

  // Initialize date joined if not set (for existing users)
  static Future<void> initializeDateJoinedIfNeeded() async {
    final dateJoined = await getDateJoined();
    if (dateJoined == null) {
      await setDateJoined(DateTime.now());
    }
  }

  static Future<String?> getProfilePicture() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyProfilePicture);
  }

  static Future<void> setProfilePicture(String path) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyProfilePicture, path);
  }

  static Future<String?> getUserRole() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyUserRole);
  }

  static Future<void> setUserRole(String role) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyUserRole, role);
  }

  static Future<String?> getTeamCode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyTeamCode);
  }

  static Future<void> setTeamCode(String code) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyTeamCode, code);
  }

  static Future<void> clearAllUserData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyEmail);
    await prefs.remove(_keyPassword);
    await prefs.remove(_keyDateJoined);
    await prefs.remove(_keyProfilePicture);
    await prefs.remove(_keyUserRole);
    await prefs.remove(_keyTeamCode);
  }
}
