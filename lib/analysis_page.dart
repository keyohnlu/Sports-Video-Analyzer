import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:url_launcher/url_launcher.dart';

import 'models/analysis_data.dart';
import 'services/analysis_service.dart';
import 'services/analysis_storage.dart';
import 'services/team_catalog_service.dart';

class AnalysisPage extends StatefulWidget {
  final String? videoUrl;
  final String sessionType;

  const AnalysisPage({
    super.key,
    this.videoUrl,
    this.sessionType = 'Game',
  });

  @override
  State<AnalysisPage> createState() => _AnalysisPageState();
}

class _AnalysisPageState extends State<AnalysisPage> {
  VideoPlayerController? _videoController;
  bool _isInitializing = false;
  bool _hasError = false;
  String? _errorMessage;
  bool _isVideoPlaying = false;

  Map<String, dynamic>? _ballResults;
  Map<String, dynamic>? _positionResults;
  Map<String, dynamic>? _performanceResults;

  @override
  void initState() {
    super.initState();
    // Delay initialization until after the first frame to avoid blocking
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Add a small delay to ensure route is ready
      Future.delayed(const Duration(milliseconds: 100), () {
        if (mounted) {
          _initializeVideo();
        }
      });
    });
  }

  Future<void> _initializeVideo() async {
    if (!mounted) return;

    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    final videoUrl = videoRefFrom(args: args, widgetVideoUrl: widget.videoUrl);

    if (videoUrl == null || videoUrl.isEmpty) {
      return;
    }

    if (!mounted) return;

    setState(() {
      _isInitializing = true;
      _hasError = false;
      _errorMessage = null;
    });

    try {
      if (_isYouTubeUrl(videoUrl)) {
        _videoController?.dispose();
        _videoController = null;
      } else if (_isHttpNetworkUrl(videoUrl)) {
        final uri = Uri.parse(videoUrl);
        _videoController = VideoPlayerController.networkUrl(uri);

        await _videoController!.initialize().timeout(
          const Duration(seconds: 10),
          onTimeout: () {
            throw Exception('Video initialization timed out');
          },
        );

        if (!mounted) {
          _videoController?.dispose();
          _videoController = null;
          return;
        }

        _videoController!.setLooping(true);

        _videoController!.addListener(() {
          if (mounted) {
            setState(() {
              _isVideoPlaying = _videoController!.value.isPlaying;
            });
          }
        });
      } else {
        final file = File(videoUrl);
        if (!await file.exists()) {
          throw Exception('Video file not found');
        }
        _videoController = VideoPlayerController.file(file);
        await _videoController!.initialize().timeout(
          const Duration(seconds: 15),
          onTimeout: () {
            throw Exception('Video initialization timed out');
          },
        );
        if (!mounted) {
          _videoController?.dispose();
          _videoController = null;
          return;
        }
        _videoController!.setLooping(true);
        _videoController!.addListener(() {
          if (mounted) {
            setState(() {
              _isVideoPlaying = _videoController!.value.isPlaying;
            });
          }
        });
      }

      if (mounted) {
        setState(() {
          _isInitializing = false;
        });

        await _runAnalysisAndSave();
      }
    } catch (e) {
      // Dispose controller if it was created but failed
      _videoController?.dispose();
      _videoController = null;
      
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _hasError = true;
          _errorMessage = e.toString();
        });
      }
    }
  }

  @override
  void dispose() {
    _videoController?.dispose();
    super.dispose();
  }



  Future<void> _runAnalysisAndSave() async {
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    final videoUrl = videoRefFrom(args: args, widgetVideoUrl: widget.videoUrl);

    if (videoUrl == null || videoUrl.isEmpty) return;

    final session = widget.sessionType != 'Game'
        ? widget.sessionType
        : (args?['sessionType'] as String? ?? 'Game');
    final bool ballAnalysis = args?['ballAnalysis'] as bool? ?? true;
    final bool positionAnalysis = args?['positionAnalysis'] as bool? ?? true;
    final bool performanceAnalysis =
        args?['performanceAnalysis'] as bool? ?? true;

    if (_isHttpNetworkUrl(videoUrl) && !_isYouTubeUrl(videoUrl)) {
      try {
        final result = await AnalysisService.analyzeVideoUrl(
          videoUrl: videoUrl,
          includeBall: ballAnalysis,
          includePosition: positionAnalysis,
          includePerformance: performanceAnalysis,
        );
        if (mounted) {
          setState(() {
            _ballResults = result.ball.isNotEmpty ? result.ball : null;
            _positionResults =
                result.position.isNotEmpty ? result.position : null;
            _performanceResults =
                result.performance.isNotEmpty ? result.performance : null;
          });
        }
      } catch (_) {
        // Ignore and keep defaults if API fails; UI will still render
      }
    }

    final routed = args?['video'];
    final String videoName = routed is XFile && routed.name.isNotEmpty
        ? routed.name
        : (_basenameFromPath(videoUrl) ??
            (Uri.tryParse(videoUrl)?.pathSegments.isNotEmpty == true
                ? Uri.tryParse(videoUrl)!.pathSegments.last
                : videoUrl));

    final analysis = AnalysisData(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      videoName: videoName,
      videoPath: videoUrl,
      sessionType: session,
      dateCreated: DateTime.now(),
      ballAnalysis: ballAnalysis,
      positionAnalysis: positionAnalysis,
      performanceAnalysis: performanceAnalysis,
      ballAnalysisResults: {
        ...?_ballResults,
      },
      positionAnalysisResults: {
        ...?_positionResults,
      },
      performanceAnalysisResults: {
        ...?_performanceResults,
      },
    );

    await AnalysisStorage.saveAnalysis(analysis);
    await TeamCatalogService.publishFromAnalysis(analysis);
  }

  @override
  Widget build(BuildContext context) {
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    final videoUrl = videoRefFrom(args: args, widgetVideoUrl: widget.videoUrl);
    final session = widget.sessionType != 'Game' ? widget.sessionType : (args?['sessionType'] as String? ?? 'Game');
    
    // Get selected analysis options (default to true if not provided for backward compatibility)
    final bool ballAnalysis = args?['ballAnalysis'] as bool? ?? true;
    final bool positionAnalysis = args?['positionAnalysis'] as bool? ?? true;
    final bool performanceAnalysis = args?['performanceAnalysis'] as bool? ?? true;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Video Analysis'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Section
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20.0),
              color: Theme.of(context).colorScheme.inversePrimary.withOpacity(0.1),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Analysis in Progress',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Session Type: $session',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Colors.grey[700],
                    ),
                  ),
                  if (videoUrl != null && videoUrl.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Source: $videoUrl',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.grey[600],
                      ),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 2,
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Video Preview Section
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Video Preview',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    height: 250,
                    decoration: BoxDecoration(
                      color: Colors.grey[200],
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey[300]!),
                    ),
                    child: Stack(
                            alignment: Alignment.center,
                            children: [
                              if (videoUrl != null && _isYouTubeUrl(videoUrl)) 
                                GestureDetector(
                                  onTap: () => _openExternalUrl(videoUrl),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        AspectRatio(
                                          aspectRatio: 16 / 9,
                                          child: Image.network(
                                            _buildYouTubeThumbnailUrl(videoUrl)!,
                                            fit: BoxFit.cover,
                                          ),
                                        ),
                                        const Icon(
                                          Icons.play_circle_filled,
                                          size: 64,
                                          color: Colors.white70,
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              else if (_videoController != null &&
                                  _videoController!.value.isInitialized)
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: AspectRatio(
                                    aspectRatio: _videoController!.value.aspectRatio,
                                    child: VideoPlayer(_videoController!),
                                  ),
                                ),
                              if (videoUrl != null && !_isYouTubeUrl(videoUrl))
                                Icon(
                                  Icons.play_circle_filled,
                                  size: 64,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              if (_isInitializing)
                                const Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    CircularProgressIndicator(),
                                    SizedBox(height: 16),
                                    Text('Loading video...'),
                                  ],
                                ),
                              if (_hasError)
                                Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.error_outline,
                                      size: 48,
                                      color: Colors.red,
                                    ),
                                    const SizedBox(height: 8),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 16.0),
                                      child: Text(
                                        _errorMessage ?? 'Error loading video',
                                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                          color: Colors.red,
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                  ],
                                ),
                              if (_videoController != null &&
                                  _videoController!.value.isInitialized)
                                Positioned(
                                  child: Icon(
                                    _isVideoPlaying
                                        ? Icons.pause_circle_filled
                                        : Icons.play_circle_filled,
                                    size: 64,
                                    color: Colors.white.withOpacity(0.9),
                                  ),
                                ),
                            ],
                          ),
                  ),

                  const SizedBox(height: 32),

                  // Analysis Results Section
                  if (ballAnalysis || positionAnalysis || performanceAnalysis) ...[
                    Text(
                      'Analysis Results',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Ball Analysis Results
                    if (ballAnalysis) ...[
                      _buildAnalysisResultCard(
                        context,
                        icon: Icons.sports_soccer,
                        title: 'Ball Analysis',
                        metrics: [
                          _MetricItem(label: 'Total Passes', value: '${_ballResults?['totalPasses'] ?? '-'}', unit: ''),
                          _MetricItem(label: 'Successful Passes', value: '${_ballResults?['successfulPasses'] ?? '-'}', unit: ''),
                          _MetricItem(label: 'Total Shots', value: '${_ballResults?['totalShots'] ?? '-'}', unit: ''),
                          _MetricItem(label: 'Goals Scored', value: '${_ballResults?['goalsScored'] ?? '-'}', unit: ''),
                          _MetricItem(label: 'Average Ball Speed', value: '${_ballResults?['averageBallSpeed'] ?? '-'}', unit: ' m/s'),
                        ],
                      ),
                      const SizedBox(height: 16),
                    ],

                    // Position Analysis Results
                    if (positionAnalysis) ...[
                      _buildAnalysisResultCard(
                        context,
                        icon: Icons.location_on,
                        title: 'Position Analysis',
                        metrics: [
                          _MetricItem(label: 'Average Field Coverage', value: '${_positionResults?['averageFieldCoverage'] ?? '-'}', unit: '%'),
                          _MetricItem(label: 'Time in Offensive Zone', value: '${_positionResults?['timeInOffensiveZone'] ?? '-'}', unit: '%'),
                          _MetricItem(label: 'Time in Defensive Zone', value: '${_positionResults?['timeInDefensiveZone'] ?? '-'}', unit: '%'),
                          _MetricItem(label: 'Position Changes', value: '${_positionResults?['positionChanges'] ?? '-'}', unit: ''),
                          _MetricItem(label: 'Formation Efficiency', value: '${_positionResults?['formationEfficiency'] ?? '-'}', unit: '%'),
                        ],
                      ),
                      const SizedBox(height: 16),
                    ],

                    // Performance Analysis Results
                    if (performanceAnalysis) ...[
                      _buildAnalysisResultCard(
                        context,
                        icon: Icons.speed,
                        title: 'Performance Analysis',
                        metrics: [
                          _MetricItem(label: 'Average Speed', value: '${_performanceResults?['averageSpeed'] ?? '-'}', unit: ' m/s'),
                          _MetricItem(label: 'Max Speed', value: '${_performanceResults?['maxSpeed'] ?? '-'}', unit: ' m/s'),
                          _MetricItem(label: 'Total Distance Covered', value: '${_performanceResults?['totalDistanceCovered'] ?? '-'}', unit: ' m'),
                          _MetricItem(label: 'Agility Score', value: '${_performanceResults?['agilityScore'] ?? '-'}', unit: '/10'),
                          _MetricItem(label: 'Endurance Rating', value: '${_performanceResults?['enduranceRating'] ?? '-'}', unit: '%'),
                        ],
                      ),
                    ],
                  ],

                  const SizedBox(height: 32),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAnalysisResultCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required List<_MetricItem> metrics,
  }) {
    return Container(
      padding: const EdgeInsets.all(20.0),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey[300]!),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withOpacity(0.1),
            spreadRadius: 1,
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.inversePrimary.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  icon,
                  color: Theme.of(context).colorScheme.primary,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                title,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          ...metrics.map((metric) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        metric.label,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Colors.grey[700],
                        ),
                      ),
                    ),
                    Text(
                      '${metric.value}${metric.unit}',
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              )),
        ],
      ),
    );
  }
}

class _MetricItem {
  final String label;
  final String value;
  final String unit;

  _MetricItem({
    required this.label,
    required this.value,
    required this.unit,
  });
}

String? videoRefFrom({
  Map<String, dynamic>? args,
  String? widgetVideoUrl,
}) {
  if (widgetVideoUrl != null && widgetVideoUrl.trim().isNotEmpty) {
    return widgetVideoUrl.trim();
  }
  final routed = args?['video'];
  if (routed is String && routed.trim().isNotEmpty) return routed.trim();
  if (routed is XFile && routed.path.trim().isNotEmpty) return routed.path.trim();
  return null;
}

bool _isHttpNetworkUrl(String url) {
  final l = url.trim().toLowerCase();
  return l.startsWith('http://') || l.startsWith('https://');
}

String? _basenameFromPath(String path) {
  final normalized = path.replaceAll('\\', '/');
  final i = normalized.lastIndexOf('/');
  if (i < 0 || i >= normalized.length - 1) return null;
  return normalized.substring(i + 1);
}

bool _isYouTubeUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return false;
  final host = uri.host.toLowerCase();
  if (!(host.contains('youtube.com') || host.contains('youtu.be'))) return false;
  return _extractYouTubeId(url) != null;
}

String? _extractYouTubeId(String url) {
  try {
    final uri = Uri.parse(url);
    // youtu.be/<id>
    if (uri.host.contains('youtu.be') && uri.pathSegments.isNotEmpty) {
      return uri.pathSegments.first;
    }
    // youtube.com/watch?v=<id>
    if (uri.queryParameters.containsKey('v')) {
      return uri.queryParameters['v'];
    }
    // youtube.com/embed/<id> or youtube.com/shorts/<id>
    if (uri.pathSegments.length >= 2 &&
        (uri.pathSegments.first == 'embed' || uri.pathSegments.first == 'shorts')) {
      return uri.pathSegments[1];
    }
    return null;
  } catch (_) {
    return null;
  }
}

String? _buildYouTubeThumbnailUrl(String url) {
  final id = _extractYouTubeId(url);
  if (id == null || id.isEmpty) return null;
  return 'https://img.youtube.com/vi/$id/hqdefault.jpg';
}

Future<void> _openExternalUrl(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}
