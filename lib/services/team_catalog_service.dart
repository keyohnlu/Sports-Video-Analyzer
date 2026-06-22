import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

import '../models/analysis_data.dart';
import '../models/team_catalog_entry.dart';
import 'account_profile_storage.dart';
import 'firestore_retry.dart';
import 'pending_team_sync.dart';
import 'team_storage.dart';
import 'user_profile_bootstrap.dart';
import 'user_storage.dart';

/// Publishes coach analyses to `teams/{teamCode}/catalog` and Firebase Storage.
class TeamCatalogService {
  TeamCatalogService._();

  static final _firestore = FirebaseFirestore.instance;
  static final _storage = FirebaseStorage.instance;

  static CollectionReference<Map<String, dynamic>> _catalogCol(String teamCode) {
    final code = TeamStorage.normalizeCode(teamCode);
    return _firestore.collection('teams').doc(code).collection('catalog');
  }

  /// Live catalogue for everyone on [teamCode] (coach + players).
  /// Sorted client-side by [TeamCatalogEntry.updatedAt] then [dateCreated] (newest first).
  static Stream<List<TeamCatalogEntry>> watchCatalog(String teamCode) {
    final code = TeamStorage.normalizeCode(teamCode);
    if (code.isEmpty) {
      return Stream.value([]);
    }
    return _catalogCol(code).snapshots().map((snap) {
      final list = snap.docs
          .map((d) => TeamCatalogEntry.fromDoc(d.id, d.data()))
          .toList()
        ..sort((a, b) {
          final au = a.updatedAt ?? a.dateCreated;
          final bu = b.updatedAt ?? b.dateCreated;
          return bu.compareTo(au);
        });
      return list;
    });
  }

  static bool _isRemoteUrl(String? path) {
    if (path == null || path.isEmpty) return false;
    final p = path.trim().toLowerCase();
    return p.startsWith('http://') || p.startsWith('https://');
  }

  /// Ensures Firestore has `coaches/{uid}` and `teams/{code}` so security rules allow catalogue writes.
  static Future<String> _ensureCoachCanPublish() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('You must be signed in to share with your team.');
    }

    await PendingTeamSync.trySyncToFirestore();
    await UserProfileBootstrap.syncFromCloudForUid(user.uid);

    var role = await UserStorage.getUserRole();
    var teamCode = await UserStorage.getTeamCode();

    if (role != 'Coach' || teamCode == null || teamCode.isEmpty) {
      final profile = await AccountProfileStorage.fetchProfileByUid(user.uid);
      if (profile != null) {
        await UserStorage.setUserRole(profile.role);
        await UserStorage.setTeamCode(profile.teamCode);
        role = profile.role;
        teamCode = profile.teamCode;
      }
    }

    if (role != 'Coach') {
      throw StateError('Only a coach account can publish to the team catalogue.');
    }
    if (teamCode == null || teamCode.isEmpty) {
      throw StateError(
        'No team code is linked to this account. Open your profile or sign in again.',
      );
    }

    final code = TeamStorage.normalizeCode(teamCode);
    final email = user.email?.trim().isNotEmpty == true
        ? user.email!.trim()
        : (await UserStorage.getEmail())?.trim() ?? '';

    await AccountProfileStorage.registerCoach(
      uid: user.uid,
      email: email.isNotEmpty ? email : 'coach@unknown.local',
      teamCode: code,
    );

    if (!await TeamStorage.teamExists(code)) {
      await TeamStorage.createTeam(
        teamCode: code,
        coachUid: user.uid,
        coachEmail: email.isNotEmpty ? email : 'coach@unknown.local',
      );
    }

    return code;
  }

  /// Writes or updates the team catalogue from local [analysis].
  ///
  /// Catalogue metadata (including written reports) is saved to Firestore first so
  /// coaches and players see it even if the video upload is slow or fails.
  ///
  /// Returns `true` if the video was uploaded to Firebase Storage, `false` if only
  /// metadata/text was shared (or there was no local video).
  ///
  /// Throws if the catalogue entry could not be written.
  static Future<bool> publishFromAnalysis(
    AnalysisData analysis, {
    String? textAnalysisReport,
    String? preferredLocalVideoPath,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('You must be signed in to share with your team.');
    }

    final code = await _ensureCoachCanPublish();
    final docRef = _catalogCol(code).doc(analysis.id);
    final videoPath = preferredLocalVideoPath ?? analysis.videoPath;

    final payload = <String, dynamic>{
      'coachUid': user.uid,
      'teamCode': code,
      'videoName': analysis.videoName,
      'sessionType': analysis.sessionType,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'ballAnalysis': analysis.ballAnalysis,
      'positionAnalysis': analysis.positionAnalysis,
      'performanceAnalysis': analysis.performanceAnalysis,
      'ballAnalysisResults': analysis.ballAnalysisResults,
      'positionAnalysisResults': analysis.positionAnalysisResults,
      'performanceAnalysisResults': analysis.performanceAnalysisResults,
    };
    final report = textAnalysisReport ?? analysis.textAnalysisReport;
    if (report != null && report.trim().isNotEmpty) {
      payload['textAnalysisReport'] = report.trim();
    }

    if (_isRemoteUrl(videoPath)) {
      payload['externalVideoUrl'] = videoPath!.trim();
      payload['videoDownloadUrl'] = FieldValue.delete();
    }

    await runFirestoreWithRetry(
      () async {
        final existing = await docRef.get();
        final writePayload = Map<String, dynamic>.from(payload);
        if (existing.exists) {
          writePayload.remove('createdAt');
        }
        await docRef.set(writePayload, SetOptions(merge: true));
      },
      maxAttempts: 3,
      initialDelay: const Duration(milliseconds: 400),
      perAttemptTimeout: const Duration(seconds: 20),
    );

    if (videoPath == null || videoPath.isEmpty || _isRemoteUrl(videoPath)) {
      return false;
    }

    final file = File(videoPath);
    if (!await file.exists()) {
      debugPrint('[TeamCatalogService] Video file not found at $videoPath');
      return false;
    }

    try {
      final ext = _extensionFor(videoPath);
      final storageRef = _storage.ref().child(
            'teams/$code/catalog/${analysis.id}/video$ext',
          );
      await storageRef.putFile(
        file,
        SettableMetadata(contentType: _contentTypeFor(ext)),
      );
      final downloadUrl = await storageRef.getDownloadURL();
      await runFirestoreWithRetry(
        () => docRef.set(
          {
            'videoDownloadUrl': downloadUrl,
            'externalVideoUrl': FieldValue.delete(),
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        ),
        maxAttempts: 3,
        initialDelay: const Duration(milliseconds: 400),
        perAttemptTimeout: const Duration(seconds: 20),
      );
      return true;
    } catch (e, st) {
      debugPrint('[TeamCatalogService] Video upload failed: $e\n$st');
      return false;
    }
  }

  static String successMessage({required bool videoUploaded}) {
    if (videoUploaded) {
      return 'Analysis saved and shared with your team.';
    }
    return 'Your analysis is in the team catalogue. '
        'The video could not be uploaded, but your notes are visible to everyone on the team.';
  }

  static String failureMessage(Object error) {
    if (error is FirebaseException) {
      return userMessageForFirebaseException(error);
    }
    if (error is StateError) {
      final msg = error.message;
      if (msg != null && msg.isNotEmpty) return msg;
    }
    return 'Sharing with your team failed. Check your connection and try again.';
  }
}

String _extensionFor(String path) {
  final dot = path.lastIndexOf('.');
  if (dot <= 0 || dot >= path.length - 1) return '.mp4';
  final ext = path.substring(dot).toLowerCase();
  if (ext.length > 6) return '.mp4';
  return ext;
}

String _contentTypeFor(String ext) {
  switch (ext.toLowerCase()) {
    case '.mov':
      return 'video/quicktime';
    case '.webm':
      return 'video/webm';
    case '.avi':
      return 'video/x-msvideo';
    case '.mkv':
      return 'video/x-matroska';
    case '.mpeg':
    case '.mpg':
      return 'video/mpeg';
    case '.wmv':
      return 'video/x-ms-wmv';
  }
  return 'video/mp4';
}
