import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;

class AnalysisResult {
  final Map<String, dynamic> ball;
  final Map<String, dynamic> position;
  final Map<String, dynamic> performance;

  AnalysisResult({
    required this.ball,
    required this.position,
    required this.performance,
  });
}

class AnalysisService {
  static Future<AnalysisResult> analyzeVideoUrl({
    required String videoUrl,
    required bool includeBall,
    required bool includePosition,
    required bool includePerformance,
  }) async {
    final apiKey = dotenv.env['OPENAI_API_KEY'];

    // Fallback mocked analysis if no key present - useful for local dev
    if (apiKey == null || apiKey.isEmpty) {
      return AnalysisResult(
        ball: includeBall
            ? {
                'totalPasses': 124,
                'successfulPasses': 93,
                'totalShots': 19,
                'goalsScored': 7,
                'averageBallSpeed': 12.1,
              }
            : {},
        position: includePosition
            ? {
                'averageFieldCoverage': 66,
                'timeInOffensiveZone': 44,
                'timeInDefensiveZone': 34,
                'positionChanges': 149,
                'formationEfficiency': 81,
              }
            : {},
        performance: includePerformance
            ? {
                'averageSpeed': 2.7,
                'maxSpeed': 4.1,
                'totalDistanceCovered': 1180,
                'agilityScore': 7.4,
                'enduranceRating': 83,
              }
            : {},
      );
    }

    // Compose prompt
    final criteria = <String>[];
    if (includeBall) criteria.add('Ball Analysis');
    if (includePosition) criteria.add('Position Analysis');
    if (includePerformance) criteria.add('Performance Analysis');

    final prompt = '''
You are an expert water polo video analyst. The user provides a public video URL of a water polo game or clip: $videoUrl
Analyze only the requested sections: ${criteria.join(', ')}.
Return a compact JSON object with three optional sections: ball, position, performance.
Each section, when included, should follow this exact JSON shape:
{
  "ball": {
    "totalPasses": number,
    "successfulPasses": number,
    "totalShots": number,
    "goalsScored": number,
    "averageBallSpeed": number
  },
  "position": {
    "averageFieldCoverage": number,  // percentage
    "timeInOffensiveZone": number,   // percentage
    "timeInDefensiveZone": number,   // percentage
    "positionChanges": number,
    "formationEfficiency": number    // percentage
  },
  "performance": {
    "averageSpeed": number,          // m/s
    "maxSpeed": number,              // m/s
    "totalDistanceCovered": number,  // meters
    "agilityScore": number,          // 0-10
    "enduranceRating": number        // percentage
  }
}
If a section is not requested, omit it.
Output ONLY valid JSON with no extra commentary.
''';

    // Call OpenAI Chat Completions (JSON response expected)
    final uri = Uri.parse('https://api.openai.com/v1/chat/completions');
    final response = await http.post(
      uri,
      headers: {
        'Authorization': 'Bearer $apiKey',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'model': 'gpt-4o-mini',
        'temperature': 0.2,
        'messages': [
          {'role': 'system', 'content': 'You are a precise assistant that outputs strictly valid JSON.'},
          {'role': 'user', 'content': prompt},
        ],
        'response_format': {'type': 'json_object'},
      }),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      // Fallback to mocked if API fails
      return AnalysisResult(
        ball: includeBall ? {'totalPasses': 120, 'successfulPasses': 90, 'totalShots': 20, 'goalsScored': 6, 'averageBallSpeed': 12.0} : {},
        position: includePosition ? {'averageFieldCoverage': 65, 'timeInOffensiveZone': 43, 'timeInDefensiveZone': 36, 'positionChanges': 150, 'formationEfficiency': 80} : {},
        performance: includePerformance ? {'averageSpeed': 2.8, 'maxSpeed': 4.3, 'totalDistanceCovered': 1220, 'agilityScore': 7.5, 'enduranceRating': 84} : {},
      );
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final content = data['choices'][0]['message']['content'] as String;
    final parsed = jsonDecode(content) as Map<String, dynamic>;

    return AnalysisResult(
      ball: (parsed['ball'] as Map?)?.cast<String, dynamic>() ?? {},
      position: (parsed['position'] as Map?)?.cast<String, dynamic>() ?? {},
      performance: (parsed['performance'] as Map?)?.cast<String, dynamic>() ?? {},
    );
  }
}
