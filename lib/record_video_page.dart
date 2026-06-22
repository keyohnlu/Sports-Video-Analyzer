import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'dart:io';

import 'models/analysis_data.dart';
import 'services/analysis_storage.dart';
import 'services/team_catalog_service.dart';
import 'upload_video_page.dart' show AnalysisMode;
import 'view_analysis_page.dart';

class RecordVideoPage extends StatefulWidget {
  const RecordVideoPage({super.key});

  @override
  State<RecordVideoPage> createState() => _RecordVideoPageState();
}

class _RecordVideoPageState extends State<RecordVideoPage> {
  XFile? _recordedVideo;
  String _selectedSessionType = 'Game';
  bool _isRecording = false;
  bool _isProcessing = false;
  final ImagePicker _picker = ImagePicker();

  VideoPlayerController? _videoController;
  bool _isVideoPlaying = false;

  final List<String> _sessionTypes = [
    'Game',
    'Scrimmage',
    'Practice',
    'Training',
    'Tournament',
    'Match',
  ];

  AnalysisMode _analysisMode = AnalysisMode.ai;
  final TextEditingController _manualReportController = TextEditingController();

  bool _ballAnalysis = true;
  bool _positionAnalysis = true;
  bool _performanceAnalysis = true;

  @override
  void dispose() {
    _videoController?.dispose();
    _manualReportController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Record Video'),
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
                    'Record Video',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Record a video directly from your camera for analysis',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Colors.grey[700],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Video Recording Section
                  Text(
                    'Video Recording',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Video Preview/Recording Area
                  Container(
                    width: double.infinity,
                    height: 300,
                    decoration: BoxDecoration(
                      color: Colors.grey[200],
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey[300]!),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if (_recordedVideo == null && !_isRecording)
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.videocam,
                                size: 64,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Ready to record',
                                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                                  color: Colors.grey[600],
                                ),
                              ),
                            ],
                          ),
                        if (_isRecording)
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 80,
                                height: 80,
                                decoration: BoxDecoration(
                                  color: Colors.red,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.fiber_manual_record,
                                  color: Colors.white,
                                  size: 40,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Recording...',
                                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  color: Colors.red,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        if (_recordedVideo != null && !_isRecording)
                          GestureDetector(
                            onTap: (_videoController != null &&
                                    _videoController!.value.isInitialized)
                                ? _toggleVideoPlayback
                                : null,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                if (_videoController != null &&
                                    _videoController!.value.isInitialized)
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: AspectRatio(
                                      aspectRatio:
                                          _videoController!.value.aspectRatio,
                                      child: VideoPlayer(_videoController!),
                                    ),
                                  )
                                else
                                  Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.play_circle_filled,
                                        size: 64,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                      ),
                                      const SizedBox(height: 16),
                                      Text(
                                        _recordedVideo!.name,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodyMedium
                                            ?.copyWith(
                                              color: Colors.grey[700],
                                            ),
                                        textAlign: TextAlign.center,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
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
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Record Button
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _isProcessing ? null : _toggleRecording,
                      icon: Icon(
                        _isRecording ? Icons.stop : Icons.videocam,
                        size: 24,
                      ),
                      label: Text(
                        _isRecording ? 'Stop Recording' : 'Start Recording',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 56),
                        backgroundColor: _isRecording
                            ? Colors.red
                            : Theme.of(context).colorScheme.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                    ),
                  ),

                  if (_recordedVideo != null) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _isProcessing ? null : _recordNewVideo,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Record New Video'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(double.infinity, 48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: 32),

                  // Session Type Selection
                  Text(
                    'Session Type',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),

                  Container(
                    padding: const EdgeInsets.all(16.0),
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
                            Icon(
                              Icons.sports,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(width: 12),
                            Text(
                              'Session Type',
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          value: _selectedSessionType,
                          decoration: InputDecoration(
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          ),
                          items: _sessionTypes.map((sessionType) {
                            return DropdownMenuItem(
                              value: sessionType,
                              child: Text(sessionType),
                            );
                          }).toList(),
                          onChanged: (value) {
                            if (value != null) {
                              setState(() {
                                _selectedSessionType = value;
                              });
                            }
                          },
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Analysis Options Section
                  Text(
                    'Analysis Options',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),

                  _buildAnalysisModeSelector(context),

                  const SizedBox(height: 16),

                  if (_analysisMode == AnalysisMode.ai) ...[
                    _buildAnalysisOption(
                      context,
                      icon: Icons.sports_soccer,
                      title: 'Ball Analysis',
                      subtitle: 'Analyze ball movement such as passes and shots',
                      isSelected: _ballAnalysis,
                      onTap: () {
                        setState(() {
                          _ballAnalysis = !_ballAnalysis;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    _buildAnalysisOption(
                      context,
                      icon: Icons.location_on,
                      title: 'Position Analysis',
                      subtitle: 'Analyze players\' positions and movements during plays',
                      isSelected: _positionAnalysis,
                      onTap: () {
                        setState(() {
                          _positionAnalysis = !_positionAnalysis;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    _buildAnalysisOption(
                      context,
                      icon: Icons.speed,
                      title: 'Performance Analysis',
                      subtitle: 'Analyze players\' speed, durability, agility, etc.',
                      isSelected: _performanceAnalysis,
                      onTap: () {
                        setState(() {
                          _performanceAnalysis = !_performanceAnalysis;
                        });
                      },
                    ),
                  ] else ...[
                    _buildManualReportField(context),
                  ],

                  const SizedBox(height: 32),

                  // Start Analysis Button
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: (_recordedVideo != null || true) && !_isProcessing
                          ? _startAnalysis
                          : null,
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 56),
                        backgroundColor: Theme.of(context).colorScheme.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      child: _isProcessing
                          ? Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      Colors.white,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  _analysisMode == AnalysisMode.ai
                                      ? 'Processing...'
                                      : 'Saving...',
                                ),
                              ],
                            )
                          : Text(
                              _analysisMode == AnalysisMode.ai
                                  ? 'Start Analysis'
                                  : 'Save Analysis',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                  ),

                  const SizedBox(height: 32),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAnalysisModeSelector(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.all(16.0),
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
              Icon(Icons.tune, color: primary),
              const SizedBox(width: 12),
              Text(
                'Analysis Method',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SegmentedButton<AnalysisMode>(
            segments: const [
              ButtonSegment(
                value: AnalysisMode.ai,
                icon: Icon(Icons.auto_awesome),
                label: Text('AI analysis'),
              ),
              ButtonSegment(
                value: AnalysisMode.manual,
                icon: Icon(Icons.edit_note),
                label: Text('Write my own'),
              ),
            ],
            selected: {_analysisMode},
            onSelectionChanged: _isProcessing
                ? null
                : (selection) {
                    setState(() {
                      _analysisMode = selection.first;
                    });
                  },
          ),
          const SizedBox(height: 8),
          Text(
            _analysisMode == AnalysisMode.ai
                ? 'Send the recorded video for automatic AI analysis.'
                : 'Write the analysis yourself. Your team will see your notes alongside the video.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Colors.grey[600],
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildManualReportField(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.all(16.0),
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
              Icon(Icons.edit_note, color: primary),
              const SizedBox(width: 12),
              Text(
                'Your Analysis',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _manualReportController,
            enabled: !_isProcessing,
            minLines: 6,
            maxLines: 12,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.newline,
            decoration: InputDecoration(
              hintText: 'Write your notes about the game, '
                  'tactics, individual players, etc.',
              alignLabelWithHint: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAnalysisOption(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(16.0),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? Theme.of(context).colorScheme.primary
                : Colors.grey[300]!,
            width: isSelected ? 2 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.grey.withOpacity(0.1),
              spreadRadius: 1,
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isSelected
                    ? Theme.of(context).colorScheme.inversePrimary.withOpacity(0.2)
                    : Colors.grey[200],
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                icon,
                color: isSelected
                    ? Theme.of(context).colorScheme.primary
                    : Colors.grey[600],
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.grey[600],
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              isSelected ? Icons.check_circle : Icons.radio_button_unchecked,
              color: isSelected
                  ? Theme.of(context).colorScheme.primary
                  : Colors.grey[400],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleRecording() async {
    if (_isRecording) {
      // Stop recording
      await _stopRecording();
    } else {
      // Start recording
      await _startRecording();
    }
  }

  Future<void> _startRecording() async {
    try {
      setState(() {
        _isRecording = true;
      });

      // Record video using camera
      final XFile? video = await _picker.pickVideo(
        source: ImageSource.camera,
        maxDuration: const Duration(minutes: 30),
      );

      if (video != null) {
        setState(() {
          _recordedVideo = video;
          _isRecording = false;
        });

        // Initialize video player for playback
        await _initializeVideoController(video);

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Video recorded: ${video.name}'),
              backgroundColor: Colors.green,
              duration: const Duration(seconds: 2),
            ),
          );
        }
      } else {
        setState(() {
          _isRecording = false;
        });
      }
    } catch (e) {
      setState(() {
        _isRecording = false;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error recording video: ${e.toString()}'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  Future<void> _stopRecording() async {
    // Note: image_picker doesn't support stopping recording programmatically
    // The recording stops when the user finishes in the camera app
    setState(() {
      _isRecording = false;
    });
  }

  void _recordNewVideo() {
    setState(() {
      _recordedVideo = null;
      _isVideoPlaying = false;
      _videoController?.pause();
      _videoController?.dispose();
      _videoController = null;
    });
  }

  Future<void> _initializeVideoController(XFile video) async {
    _videoController?.pause();
    _videoController?.dispose();

    final file = File(video.path);
    final controller = VideoPlayerController.file(file);

    _videoController = controller;
    await controller.initialize();
    controller.setLooping(true);

    if (mounted) {
      setState(() {});
    }
  }

  void _toggleVideoPlayback() {
    if (_videoController == null || !_videoController!.value.isInitialized) {
      return;
    }

    setState(() {
      if (_videoController!.value.isPlaying) {
        _videoController!.pause();
        _isVideoPlaying = false;
      } else {
        _videoController!.play();
        _isVideoPlaying = true;
      }
    });
  }

  void _startAnalysis() {
    if (_analysisMode == AnalysisMode.manual) {
      _saveManualAnalysis();
      return;
    }

    setState(() {
      _isProcessing = true;
    });

    // Simulate processing
    Future.delayed(const Duration(seconds: 1), () {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });

        // Navigate to analysis page
        Navigator.pushNamed(
          context,
          '/analysis',
          arguments: {
            'video': _recordedVideo,
            'sessionType': _selectedSessionType,
            'ballAnalysis': _ballAnalysis,
            'positionAnalysis': _positionAnalysis,
            'performanceAnalysis': _performanceAnalysis,
          },
        );
      }
    });
  }

  Future<void> _saveManualAnalysis() async {
    final video = _recordedVideo;
    if (video == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please record a video before saving your analysis.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final manualText = _manualReportController.text.trim();
    if (manualText.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please write your analysis before saving.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() {
      _isProcessing = true;
    });

    try {
      final id = DateTime.now().millisecondsSinceEpoch.toString();
      final analysis = AnalysisData(
        id: id,
        videoName: video.name,
        videoPath: video.path,
        sessionType: _selectedSessionType,
        dateCreated: DateTime.now(),
        ballAnalysis: false,
        positionAnalysis: false,
        performanceAnalysis: false,
        ballAnalysisResults: const {},
        positionAnalysisResults: const {},
        performanceAnalysisResults: const {},
        textAnalysisReport: manualText,
      );
      await AnalysisStorage.saveAnalysis(analysis);

      var snackMessage = 'Analysis saved on this device.';
      var snackColor = Colors.green;
      try {
        final videoUploaded = await TeamCatalogService.publishFromAnalysis(
          analysis,
          textAnalysisReport: manualText,
          preferredLocalVideoPath: video.path,
        );
        snackMessage = TeamCatalogService.successMessage(
          videoUploaded: videoUploaded,
        );
        snackColor = videoUploaded ? Colors.green : Colors.orange;
      } catch (e) {
        snackMessage =
            'Saved on this device, but sharing with your team failed. '
            '${TeamCatalogService.failureMessage(e)}';
        snackColor = Colors.orange;
      }

      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      final navigator = Navigator.of(context);
      messenger.showSnackBar(
        SnackBar(
          content: Text(snackMessage),
          backgroundColor: snackColor,
          duration: const Duration(seconds: 5),
        ),
      );
      await navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => SavedAnalysisDetailPage(analysis: analysis),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not save your analysis. Please try again. ($e)'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
      }
    }
  }
}
