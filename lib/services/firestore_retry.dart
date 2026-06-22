import 'dart:async' show TimeoutException;
import 'dart:math' as math;

import 'package:firebase_core/firebase_core.dart';

bool _isRetryableCode(String code) {
  const retryable = {
    'unavailable',
    'deadline-exceeded',
    'aborted',
    'resource-exhausted',
    'internal', // Intermittent server-side gRPC issues; safe to retry a few times.
  };
  return retryable.contains(code);
}

/// Retries [operation] on transient Firestore gRPC conditions (e.g. unavailable).
/// If [perAttemptTimeout] is set, a stuck gRPC call fails fast and can be retried
/// (some environments hang indefinitely until this timeout).
Future<T> runFirestoreWithRetry<T>(
  Future<T> Function() operation, {
  int maxAttempts = 8,
  Duration initialDelay = const Duration(milliseconds: 600),
  Duration? perAttemptTimeout,
}) async {
  var delay = initialDelay;
  for (var attempt = 1; attempt <= maxAttempts; attempt++) {
    try {
      var future = operation();
      final cap = perAttemptTimeout;
      if (cap != null) {
        future = future.timeout(cap);
      }
      return await future;
    } on TimeoutException {
      if (attempt == maxAttempts) {
        rethrow;
      }
      await Future<void>.delayed(delay);
      final nextMs = math.min(10000, math.max(400, delay.inMilliseconds * 2));
      delay = Duration(milliseconds: nextMs);
    } on FirebaseException catch (e) {
      if (!_isRetryableCode(e.code) || attempt == maxAttempts) {
        rethrow;
      }
      await Future<void>.delayed(delay);
      final nextMs = math.min(10000, math.max(400, delay.inMilliseconds * 2));
      delay = Duration(milliseconds: nextMs);
    }
  }
  throw StateError('Firestore operation failed after retries');
}

/// User-facing text for [FirebaseException] from Firestore (no internal details).
String userMessageForFirebaseException(FirebaseException e) {
  switch (e.code) {
    case 'unavailable':
    case 'deadline-exceeded':
      return 'The database is temporarily unavailable. Check your network and try again. '
          'In the Firebase console, open your project, enable Cloud Firestore (Native mode), and wait a minute if you just created the database.';
    case 'permission-denied':
      return 'Saving the team was blocked by Firestore security rules. Allow read/write to the "teams" collection for signed-in users, or use the default rules for development while testing.';
    case 'failed-precondition':
      return 'Firestore is not available for this app yet. Enable Cloud Firestore in the Firebase console for this project.';
    default:
      final m = e.message;
      if (m != null && m.isNotEmpty) {
        return m;
      }
      return 'Something went wrong. (${e.code})';
  }
}
