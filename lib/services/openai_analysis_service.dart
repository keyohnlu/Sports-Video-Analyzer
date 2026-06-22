import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;

class OpenAIAnalysisService {
  static const String _defaultModel = 'gpt-4o-mini';
  static const String _endpoint = 'https://api.openai.com/v1/responses';

  static Future<Map<String, dynamic>> analyzeVideoUrl({
    required String videoUrl,
    required bool ballAnalysis,
    required bool positionAnalysis,
    required bool performanceAnalysis,
    String? model,
  }) async {
    final apiKey = dotenv.env['OPENAI_API_KEY'];
    if (apiKey == null || apiKey.isEmpty) {
      throw Exception('Missing OPENAI_API_KEY in .env');
    }

    final features = <String>[];
    if (ballAnalysis) features.add('Ball Analysis (passes, shots, goals)');
    if (positionAnalysis) features.add('Position Analysis (positions, movements, formations)');
    if (performanceAnalysis) features.add('Performance Analysis (speed, endurance, agility)');

    final systemPrompt =
        'You are a sports video analyst for water polo. Given a public video URL,'
        ' produce structured JSON with analysis fields for ball, position, and performance.'
        ' Only include fields relevant to the selected criteria.';

    final userPrompt =
        'Analyze this water polo video URL: $videoUrl\n'
        'Focus areas: ${features.join(', ')}\n'
        'Return JSON exactly in this schema:\n'
        '{\n'
        '  "summary": "string",\n'
        '  "ball": {"totalPasses": number, "successfulPasses": number, "totalShots": number, "goalsScored": number},\n'
        '  "position": {"avgFieldCoveragePct": number, "posChanges": number, "formationEfficiencyPct": number},\n'
        '  "performance": {"avgSpeed": number, "maxSpeed": number, "distanceMeters": number, "endurancePct": number, "agilityScore": number}\n'
        '}\n'
        'Use numbers; if a section is not requested, still include it with zeros.';

    final headers = {
      'Authorization': 'Bearer $apiKey',
      'Content-Type': 'application/json',
    };

    final body = jsonEncode({
      'model': model ?? _defaultModel,
      'input': [
        {'role': 'system', 'content': systemPrompt},
        {'role': 'user', 'content': userPrompt},
      ]
      // Note: Do not send response_format here; new Responses API rejects it.
    });

    final resp = await http.post(Uri.parse(_endpoint), headers: headers, body: body);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('OpenAI error: ${resp.statusCode} ${resp.body}');
    }

    final decoded = jsonDecode(resp.body);
    final String? outputText = _extractOutputText(decoded);
    if (outputText == null || outputText.isEmpty) {
      throw Exception('OpenAI returned empty analysis.');
    }
    try {
      final Map<String, dynamic> jsonResult = jsonDecode(outputText);
      return jsonResult;
    } catch (_) {
      // Fallback: try to extract JSON substring if model returned text + JSON
      final start = outputText.indexOf('{');
      final end = outputText.lastIndexOf('}');
      if (start >= 0 && end > start) {
        final snippet = outputText.substring(start, end + 1);
        return jsonDecode(snippet) as Map<String, dynamic>;
      }
      throw Exception('Failed to parse JSON from AI output.');
    }
  }

  static String? _extractOutputText(dynamic decoded) {
    try {
      // New Responses API shape:
      // { id, output: [ { type: 'message', content: [ { type: 'output_text', text: '...' } ] } ], ... }
      final outputs = decoded['output'] as List<dynamic>?;
      if (outputs == null || outputs.isEmpty) return null;
      for (final o in outputs) {
        final content = o['content'] as List<dynamic>?;
        if (content == null) continue;
        for (final c in content) {
          if (c['type'] == 'output_text') {
            return c['text'] as String?;
          }
        }
      }
    } catch (_) {
      // Fallback for older shapes:
    }

    // Fallback: some SDKs return choices[0].message.content
    try {
      final choices = decoded['choices'] as List<dynamic>?;
      if (choices != null && choices.isNotEmpty) {
        final msg = choices.first['message'];
        return msg?['content'] as String?;
      }
    } catch (_) {}
    return null;
  }
}
