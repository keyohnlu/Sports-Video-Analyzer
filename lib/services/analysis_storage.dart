import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/analysis_data.dart';

class AnalysisStorage {
  static const String _key = 'saved_analyses';

  static Future<List<AnalysisData>> getSavedAnalyses() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? analysesJson = prefs.getString(_key);
      
      if (analysesJson == null) {
        return [];
      }

      final List<dynamic> analysesList = json.decode(analysesJson);
      return analysesList
          .map((json) => AnalysisData.fromJson(json as Map<String, dynamic>))
          .toList();
    } catch (e) {
      return [];
    }
  }

  static Future<void> saveAnalysis(AnalysisData analysis) async {
    try {
      final List<AnalysisData> analyses = await getSavedAnalyses();
      analyses.insert(0, analysis); // Add to beginning (most recent first)
      
      final List<Map<String, dynamic>> analysesJson =
          analyses.map((a) => a.toJson()).toList();
      
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, json.encode(analysesJson));
    } catch (e) {
      // Handle error silently or log it
    }
  }

  static Future<void> deleteAnalysis(String id) async {
    try {
      final List<AnalysisData> analyses = await getSavedAnalyses();
      analyses.removeWhere((analysis) => analysis.id == id);
      
      final List<Map<String, dynamic>> analysesJson =
          analyses.map((a) => a.toJson()).toList();
      
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, json.encode(analysesJson));
    } catch (e) {
      // Handle error silently or log it
    }
  }

  static Future<void> updateAnalysis(AnalysisData analysis) async {
    try {
      final List<AnalysisData> analyses = await getSavedAnalyses();
      final i = analyses.indexWhere((a) => a.id == analysis.id);
      if (i >= 0) {
        analyses[i] = analysis;
      } else {
        analyses.insert(0, analysis);
      }
      final List<Map<String, dynamic>> analysesJson =
          analyses.map((a) => a.toJson()).toList();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, json.encode(analysesJson));
    } catch (e) {
      // Handle error silently or log it
    }
  }
}
