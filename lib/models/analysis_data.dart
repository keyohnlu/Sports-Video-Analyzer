class AnalysisData {
  final String id;
  final String videoName;
  final String? videoPath;
  final String sessionType;
  final DateTime dateCreated;
  final bool ballAnalysis;
  final bool positionAnalysis;
  final bool performanceAnalysis;
  final Map<String, dynamic> ballAnalysisResults;
  final Map<String, dynamic> positionAnalysisResults;
  final Map<String, dynamic> performanceAnalysisResults;
  /// Full-text report (e.g. Flask `/api/analyze-video`); shown to coach and team catalogue.
  final String? textAnalysisReport;

  AnalysisData({
    required this.id,
    required this.videoName,
    this.videoPath,
    required this.sessionType,
    required this.dateCreated,
    required this.ballAnalysis,
    required this.positionAnalysis,
    required this.performanceAnalysis,
    required this.ballAnalysisResults,
    required this.positionAnalysisResults,
    required this.performanceAnalysisResults,
    this.textAnalysisReport,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'videoName': videoName,
      'videoPath': videoPath,
      'sessionType': sessionType,
      'dateCreated': dateCreated.toIso8601String(),
      'ballAnalysis': ballAnalysis,
      'positionAnalysis': positionAnalysis,
      'performanceAnalysis': performanceAnalysis,
      'ballAnalysisResults': ballAnalysisResults,
      'positionAnalysisResults': positionAnalysisResults,
      'performanceAnalysisResults': performanceAnalysisResults,
      'textAnalysisReport': textAnalysisReport,
    };
  }

  factory AnalysisData.fromJson(Map<String, dynamic> json) {
    return AnalysisData(
      id: json['id'],
      videoName: json['videoName'],
      videoPath: json['videoPath'],
      sessionType: json['sessionType'],
      dateCreated: DateTime.parse(json['dateCreated']),
      ballAnalysis: json['ballAnalysis'],
      positionAnalysis: json['positionAnalysis'],
      performanceAnalysis: json['performanceAnalysis'],
      ballAnalysisResults: json['ballAnalysisResults'] ?? {},
      positionAnalysisResults: json['positionAnalysisResults'] ?? {},
      performanceAnalysisResults: json['performanceAnalysisResults'] ?? {},
      textAnalysisReport: json['textAnalysisReport'] as String?,
    );
  }

  AnalysisData copyWith({
    String? id,
    String? videoName,
    String? videoPath,
    String? sessionType,
    DateTime? dateCreated,
    bool? ballAnalysis,
    bool? positionAnalysis,
    bool? performanceAnalysis,
    Map<String, dynamic>? ballAnalysisResults,
    Map<String, dynamic>? positionAnalysisResults,
    Map<String, dynamic>? performanceAnalysisResults,
    String? textAnalysisReport,
  }) {
    return AnalysisData(
      id: id ?? this.id,
      videoName: videoName ?? this.videoName,
      videoPath: videoPath ?? this.videoPath,
      sessionType: sessionType ?? this.sessionType,
      dateCreated: dateCreated ?? this.dateCreated,
      ballAnalysis: ballAnalysis ?? this.ballAnalysis,
      positionAnalysis: positionAnalysis ?? this.positionAnalysis,
      performanceAnalysis: performanceAnalysis ?? this.performanceAnalysis,
      ballAnalysisResults: ballAnalysisResults ?? this.ballAnalysisResults,
      positionAnalysisResults: positionAnalysisResults ?? this.positionAnalysisResults,
      performanceAnalysisResults:
          performanceAnalysisResults ?? this.performanceAnalysisResults,
      textAnalysisReport: textAnalysisReport ?? this.textAnalysisReport,
    );
  }
}
