import 'package:cloud_firestore/cloud_firestore.dart';

import 'analysis_data.dart';

/// One coach-published item under `teams/{teamCode}/catalog/{id}`.
class TeamCatalogEntry {
  TeamCatalogEntry({
    required this.id,
    required this.teamCode,
    required this.coachUid,
    required this.videoName,
    required this.sessionType,
    required this.dateCreated,
    required this.ballAnalysis,
    required this.positionAnalysis,
    required this.performanceAnalysis,
    required this.ballAnalysisResults,
    required this.positionAnalysisResults,
    required this.performanceAnalysisResults,
    this.textAnalysisReport,
    this.videoDownloadUrl,
    this.externalVideoUrl,
    this.updatedAt,
  });

  final String id;
  final String teamCode;
  final String coachUid;
  final String videoName;
  final String sessionType;
  final DateTime dateCreated;
  final bool ballAnalysis;
  final bool positionAnalysis;
  final bool performanceAnalysis;
  final Map<String, dynamic> ballAnalysisResults;
  final Map<String, dynamic> positionAnalysisResults;
  final Map<String, dynamic> performanceAnalysisResults;
  final String? textAnalysisReport;
  final String? videoDownloadUrl;
  final String? externalVideoUrl;
  final DateTime? updatedAt;

  static DateTime? _ts(dynamic v) {
    if (v is Timestamp) return v.toDate();
    if (v is DateTime) return v;
    return null;
  }

  static TeamCatalogEntry fromDoc(String id, Map<String, dynamic> data) {
    return TeamCatalogEntry(
      id: id,
      teamCode: data['teamCode'] as String? ?? '',
      coachUid: data['coachUid'] as String? ?? '',
      videoName: data['videoName'] as String? ?? 'Video',
      sessionType: data['sessionType'] as String? ?? 'Game',
      dateCreated:
          _ts(data['createdAt']) ?? _ts(data['updatedAt']) ?? DateTime.now(),
      ballAnalysis: data['ballAnalysis'] as bool? ?? false,
      positionAnalysis: data['positionAnalysis'] as bool? ?? false,
      performanceAnalysis: data['performanceAnalysis'] as bool? ?? false,
      ballAnalysisResults: Map<String, dynamic>.from(
        data['ballAnalysisResults'] as Map? ?? {},
      ),
      positionAnalysisResults: Map<String, dynamic>.from(
        data['positionAnalysisResults'] as Map? ?? {},
      ),
      performanceAnalysisResults: Map<String, dynamic>.from(
        data['performanceAnalysisResults'] as Map? ?? {},
      ),
      textAnalysisReport: data['textAnalysisReport'] as String?,
      videoDownloadUrl: data['videoDownloadUrl'] as String?,
      externalVideoUrl: data['externalVideoUrl'] as String?,
      updatedAt: _ts(data['updatedAt']),
    );
  }

  AnalysisData toAnalysisData() {
    return AnalysisData(
      id: id,
      videoName: videoName,
      videoPath: videoDownloadUrl ?? externalVideoUrl,
      sessionType: sessionType,
      dateCreated: dateCreated,
      ballAnalysis: ballAnalysis,
      positionAnalysis: positionAnalysis,
      performanceAnalysis: performanceAnalysis,
      ballAnalysisResults: ballAnalysisResults,
      positionAnalysisResults: positionAnalysisResults,
      performanceAnalysisResults: performanceAnalysisResults,
      textAnalysisReport: textAnalysisReport,
    );
  }
}
