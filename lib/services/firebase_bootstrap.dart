import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

/// Call once after [Firebase.initializeApp], before any Firestore reads/writes.
Future<void> configureFirebaseFirestore() async {
  final firestore = FirebaseFirestore.instance;

  // Must be set before any other Firestore usage.
  firestore.settings = const Settings(
    persistenceEnabled: true,
    cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
  );

  try {
    await firestore.enableNetwork();
  } on FirebaseException catch (_) {
    // App can still start; operations will retry when connectivity returns.
  }
}
