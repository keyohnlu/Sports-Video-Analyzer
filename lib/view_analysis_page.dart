import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'dart:io';
import 'models/analysis_data.dart';
import 'services/analysis_storage.dart';
import 'services/team_catalog_service.dart';
import 'services/user_storage.dart';

class ViewAnalysisPage extends StatefulWidget {
  const ViewAnalysisPage({super.key});

  @override
  State<ViewAnalysisPage> createState() => _ViewAnalysisPageState();
}

class _ViewAnalysisPageState extends State<ViewAnalysisPage> {
  List<AnalysisData> _analyses = [];
  List<AnalysisData> _filteredAnalyses = [];
  bool _isLoading = true;
  String _selectedFilter = 'Newest';
  DateTime? _selectedDate;

  @override
  void initState() {
    super.initState();
    _loadAnalyses();
  }

  Future<void> _loadAnalyses() async {
    setState(() {
      _isLoading = true;
    });

    final analyses = await AnalysisStorage.getSavedAnalyses();
    
    if (mounted) {
      setState(() {
        _analyses = analyses;
        _filteredAnalyses = _applyFilterToList(analyses);
        _isLoading = false;
      });
    }
  }

  bool _isSameDate(DateTime date1, DateTime date2) {
    return date1.year == date2.year &&
           date1.month == date2.month &&
           date1.day == date2.day;
  }

  List<AnalysisData> _applyFilterToList(List<AnalysisData> analyses) {
    List<AnalysisData> filtered = List.from(analyses);

    // First, apply date filter if a date is selected
    if (_selectedDate != null) {
      filtered.sort((a, b) {
        final aMatchesDate = _isSameDate(a.dateCreated, _selectedDate!);
        final bMatchesDate = _isSameDate(b.dateCreated, _selectedDate!);
        
        if (aMatchesDate && !bMatchesDate) return -1;
        if (!aMatchesDate && bMatchesDate) return 1;
        return 0; // Keep original order for same date match status
      });
    }

    // Then apply the selected filter
    switch (_selectedFilter) {
      case 'Newest':
        filtered.sort((a, b) {
          // If date is selected, maintain date priority, then sort by newest
          if (_selectedDate != null) {
            final aMatchesDate = _isSameDate(a.dateCreated, _selectedDate!);
            final bMatchesDate = _isSameDate(b.dateCreated, _selectedDate!);
            
            if (aMatchesDate && !bMatchesDate) return -1;
            if (!aMatchesDate && bMatchesDate) return 1;
          }
          return b.dateCreated.compareTo(a.dateCreated);
        });
        break;
      case 'Oldest':
        filtered.sort((a, b) {
          // If date is selected, maintain date priority, then sort by oldest
          if (_selectedDate != null) {
            final aMatchesDate = _isSameDate(a.dateCreated, _selectedDate!);
            final bMatchesDate = _isSameDate(b.dateCreated, _selectedDate!);
            
            if (aMatchesDate && !bMatchesDate) return -1;
            if (!aMatchesDate && bMatchesDate) return 1;
          }
          return a.dateCreated.compareTo(b.dateCreated);
        });
        break;
      case 'Ball':
        filtered.sort((a, b) {
          // Date priority first
          if (_selectedDate != null) {
            final aMatchesDate = _isSameDate(a.dateCreated, _selectedDate!);
            final bMatchesDate = _isSameDate(b.dateCreated, _selectedDate!);
            
            if (aMatchesDate && !bMatchesDate) return -1;
            if (!aMatchesDate && bMatchesDate) return 1;
          }
          // Then ball analysis priority
          if (a.ballAnalysis && !b.ballAnalysis) return -1;
          if (!a.ballAnalysis && b.ballAnalysis) return 1;
          return b.dateCreated.compareTo(a.dateCreated); // Newest first within each group
        });
        break;
      case 'Position':
        filtered.sort((a, b) {
          // Date priority first
          if (_selectedDate != null) {
            final aMatchesDate = _isSameDate(a.dateCreated, _selectedDate!);
            final bMatchesDate = _isSameDate(b.dateCreated, _selectedDate!);
            
            if (aMatchesDate && !bMatchesDate) return -1;
            if (!aMatchesDate && bMatchesDate) return 1;
          }
          // Then position analysis priority
          if (a.positionAnalysis && !b.positionAnalysis) return -1;
          if (!a.positionAnalysis && b.positionAnalysis) return 1;
          return b.dateCreated.compareTo(a.dateCreated); // Newest first within each group
        });
        break;
      case 'Performance':
        filtered.sort((a, b) {
          // Date priority first
          if (_selectedDate != null) {
            final aMatchesDate = _isSameDate(a.dateCreated, _selectedDate!);
            final bMatchesDate = _isSameDate(b.dateCreated, _selectedDate!);
            
            if (aMatchesDate && !bMatchesDate) return -1;
            if (!aMatchesDate && bMatchesDate) return 1;
          }
          // Then performance analysis priority
          if (a.performanceAnalysis && !b.performanceAnalysis) return -1;
          if (!a.performanceAnalysis && b.performanceAnalysis) return 1;
          return b.dateCreated.compareTo(a.dateCreated); // Newest first within each group
        });
        break;
    }

    return filtered;
  }

  void _applyFilter() {
    setState(() {
      _filteredAnalyses = _applyFilterToList(_analyses);
    });
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final difference = now.difference(date);

    if (difference.inDays == 0) {
      if (difference.inHours == 0) {
        if (difference.inMinutes == 0) {
          return 'Just now';
        }
        return '${difference.inMinutes} minute${difference.inMinutes == 1 ? '' : 's'} ago';
      }
      return '${difference.inHours} hour${difference.inHours == 1 ? '' : 's'} ago';
    } else if (difference.inDays == 1) {
      return 'Yesterday';
    } else if (difference.inDays < 7) {
      return '${difference.inDays} days ago';
    } else if (difference.inDays < 30) {
      final weeks = (difference.inDays / 7).floor();
      return '$weeks week${weeks == 1 ? '' : 's'} ago';
    } else {
      return '${date.day}/${date.month}/${date.year}';
    }
  }

  String _formatDateTitle(DateTime date) {
    // Format: "January 15, 2024" or "Jan 15, 2024"
    final months = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December'
    ];
    
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('View Analysis'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(),
            )
          : _analyses.isEmpty
              ? _buildEmptyState()
              : _buildAnalysesList(),
    );
  }

  Widget _buildEmptyState() {
    return SingleChildScrollView(
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20.0),
            color: Theme.of(context).colorScheme.inversePrimary.withOpacity(0.1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'View Analysis',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Browse your saved video analyses',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Colors.grey[700],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 100),
          Icon(
            Icons.analytics_outlined,
            size: 80,
            color: Colors.grey[400],
          ),
          const SizedBox(height: 24),
          Text(
            'No analyses yet',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: Colors.grey[600],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Analyze a video to see results here',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Colors.grey[500],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAnalysesList() {
    return SingleChildScrollView(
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
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Saved Analyses',
                                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '${_analyses.length} ${_analyses.length == 1 ? 'analysis' : 'analyses'}',
                                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                  color: Colors.grey[700],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.grey[300]!),
                          ),
                          child: DropdownButton<String>(
                            value: _selectedFilter,
                            underline: const SizedBox(),
                            icon: Icon(Icons.filter_list, color: Theme.of(context).colorScheme.primary),
                            items: const [
                              DropdownMenuItem(value: 'Newest', child: Text('Newest')),
                              DropdownMenuItem(value: 'Oldest', child: Text('Oldest')),
                              DropdownMenuItem(value: 'Ball', child: Text('Ball')),
                              DropdownMenuItem(value: 'Position', child: Text('Position')),
                              DropdownMenuItem(value: 'Performance', child: Text('Performance')),
                            ],
                            onChanged: (value) {
                              if (value != null) {
                                setState(() {
                                  _selectedFilter = value;
                                });
                                _applyFilter();
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // Date Picker Row
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () async {
                              final DateTime? picked = await showDatePicker(
                                context: context,
                                initialDate: _selectedDate ?? DateTime.now(),
                                firstDate: DateTime(2020),
                                lastDate: DateTime(2030),
                              );
                              if (picked != null) {
                                setState(() {
                                  _selectedDate = picked;
                                });
                                _applyFilter();
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.grey[300]!),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.calendar_today,
                                    size: 20,
                                    color: Theme.of(context).colorScheme.primary,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      _selectedDate == null
                                          ? 'Select Date'
                                          : '${_formatDateTitle(_selectedDate!)}',
                                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                        color: _selectedDate == null
                                            ? Colors.grey[600]
                                            : Colors.black87,
                                      ),
                                    ),
                                  ),
                                  if (_selectedDate != null)
                                    IconButton(
                                      icon: const Icon(Icons.clear, size: 18),
                                      color: Colors.grey[600],
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(),
                                      onPressed: () {
                                        setState(() {
                                          _selectedDate = null;
                                        });
                                        _applyFilter();
                                      },
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Analyses List
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: Column(
              children: _filteredAnalyses.map((analysis) {
                return _buildAnalysisCard(analysis);
              }).toList(),
            ),
          ),

          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildAnalysisCard(AnalysisData analysis) {
    final analysisTypes = <String>[];
    if (analysis.ballAnalysis) analysisTypes.add('Ball');
    if (analysis.positionAnalysis) analysisTypes.add('Position');
    if (analysis.performanceAnalysis) analysisTypes.add('Performance');

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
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
      child: InkWell(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => SavedAnalysisDetailPage(analysis: analysis),
            ),
          );
        },
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.inversePrimary.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.pool,
                  color: Theme.of(context).colorScheme.primary,
                  size: 30,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _formatDateTitle(analysis.dateCreated),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${analysis.sessionType} • ${analysisTypes.join(', ')}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.grey[600],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _formatDate(analysis.dateCreated),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.grey[500],
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                color: Colors.grey[400],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SavedAnalysisDetailPage extends StatefulWidget {
  final AnalysisData analysis;
  final bool readOnly;

  const SavedAnalysisDetailPage({
    super.key,
    required this.analysis,
    this.readOnly = false,
  });

  @override
  State<SavedAnalysisDetailPage> createState() => _SavedAnalysisDetailPageState();
}

class _SavedAnalysisDetailPageState extends State<SavedAnalysisDetailPage> {
  late AnalysisData _analysis;
  VideoPlayerController? _videoController;
  bool _isInitializing = false;
  bool _hasError = false;
  String? _errorMessage;
  bool _isVideoPlaying = false;
  bool _isCoach = false;

  static const _sessionTypes = [
    'Game',
    'Scrimmage',
    'Practice',
    'Training',
    'Tournament',
    'Match',
  ];

  @override
  void initState() {
    super.initState();
    _analysis = widget.analysis;
    UserStorage.getUserRole().then((r) {
      if (mounted) setState(() => _isCoach = r == 'Coach');
    });
    if (_analysis.videoPath != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Future.delayed(const Duration(milliseconds: 100), () {
          if (mounted) {
            _initializeVideo();
          }
        });
      });
    }
  }

  bool _isNetworkPath(String path) {
    final t = path.trim().toLowerCase();
    return t.startsWith('http://') || t.startsWith('https://');
  }

  Future<void> _initializeVideo() async {
    final path = _analysis.videoPath;
    if (!mounted || path == null) return;

    setState(() {
      _isInitializing = true;
      _hasError = false;
      _errorMessage = null;
    });

    try {
      if (_isNetworkPath(path)) {
        _videoController =
            VideoPlayerController.networkUrl(Uri.parse(path.trim()));
        await _videoController!.initialize().timeout(
          const Duration(seconds: 20),
          onTimeout: () {
            throw Exception('Video initialization timed out');
          },
        );
      } else {
        final file = File(path);
        final fileExists = await file.exists().timeout(
          const Duration(seconds: 2),
          onTimeout: () => false,
        );

        if (!fileExists) {
          throw Exception('Video file not found');
        }

        if (!mounted) return;

        _videoController = VideoPlayerController.file(file);
        await _videoController!.initialize().timeout(
          const Duration(seconds: 10),
          onTimeout: () {
            throw Exception('Video initialization timed out');
          },
        );
      }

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

      if (mounted) {
        setState(() {
          _isInitializing = false;
        });
      }
    } catch (e) {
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

  List<_MetricItem> _ballMetrics() {
    final m = _analysis.ballAnalysisResults;
    if (m.isEmpty) {
      return [
        _MetricItem(label: 'Total Passes', value: '-', unit: ''),
        _MetricItem(label: 'Successful Passes', value: '-', unit: ''),
        _MetricItem(label: 'Total Shots', value: '-', unit: ''),
        _MetricItem(label: 'Goals Scored', value: '-', unit: ''),
        _MetricItem(label: 'Average Ball Speed', value: '-', unit: ' m/s'),
      ];
    }
    return [
      _MetricItem(
          label: 'Total Passes', value: '${m['totalPasses'] ?? '-'}', unit: ''),
      _MetricItem(
          label: 'Successful Passes',
          value: '${m['successfulPasses'] ?? '-'}',
          unit: ''),
      _MetricItem(
          label: 'Total Shots', value: '${m['totalShots'] ?? '-'}', unit: ''),
      _MetricItem(
          label: 'Goals Scored', value: '${m['goalsScored'] ?? '-'}', unit: ''),
      _MetricItem(
          label: 'Average Ball Speed',
          value: '${m['averageBallSpeed'] ?? '-'}',
          unit: ' m/s'),
    ];
  }

  List<_MetricItem> _positionMetrics() {
    final m = _analysis.positionAnalysisResults;
    if (m.isEmpty) {
      return [
        _MetricItem(label: 'Average Field Coverage', value: '-', unit: '%'),
        _MetricItem(label: 'Time in Offensive Zone', value: '-', unit: '%'),
        _MetricItem(label: 'Time in Defensive Zone', value: '-', unit: '%'),
        _MetricItem(label: 'Position Changes', value: '-', unit: ''),
        _MetricItem(label: 'Formation Efficiency', value: '-', unit: '%'),
      ];
    }
    return [
      _MetricItem(
          label: 'Average Field Coverage',
          value: '${m['averageFieldCoverage'] ?? '-'}',
          unit: '%'),
      _MetricItem(
          label: 'Time in Offensive Zone',
          value: '${m['timeInOffensiveZone'] ?? '-'}',
          unit: '%'),
      _MetricItem(
          label: 'Time in Defensive Zone',
          value: '${m['timeInDefensiveZone'] ?? '-'}',
          unit: '%'),
      _MetricItem(
          label: 'Position Changes',
          value: '${m['positionChanges'] ?? '-'}',
          unit: ''),
      _MetricItem(
          label: 'Formation Efficiency',
          value: '${m['formationEfficiency'] ?? '-'}',
          unit: '%'),
    ];
  }

  List<_MetricItem> _performanceMetrics() {
    final m = _analysis.performanceAnalysisResults;
    if (m.isEmpty) {
      return [
        _MetricItem(label: 'Average Speed', value: '-', unit: ' m/s'),
        _MetricItem(label: 'Max Speed', value: '-', unit: ' m/s'),
        _MetricItem(label: 'Total Distance Covered', value: '-', unit: ' m'),
        _MetricItem(label: 'Agility Score', value: '-', unit: '/10'),
        _MetricItem(label: 'Endurance Rating', value: '-', unit: '%'),
      ];
    }
    return [
      _MetricItem(
          label: 'Average Speed', value: '${m['averageSpeed'] ?? '-'}', unit: ' m/s'),
      _MetricItem(label: 'Max Speed', value: '${m['maxSpeed'] ?? '-'}', unit: ' m/s'),
      _MetricItem(
          label: 'Total Distance Covered',
          value: '${m['totalDistanceCovered'] ?? '-'}',
          unit: ' m'),
      _MetricItem(
          label: 'Agility Score', value: '${m['agilityScore'] ?? '-'}', unit: '/10'),
      _MetricItem(
          label: 'Endurance Rating',
          value: '${m['enduranceRating'] ?? '-'}',
          unit: '%'),
    ];
  }

  Future<void> _showCoachEditSheet() async {
    if (widget.readOnly || !_isCoach) return;

    var chosenSession = _sessionTypes.contains(_analysis.sessionType)
        ? _analysis.sessionType
        : 'Game';
    final reportCtrl =
        TextEditingController(text: _analysis.textAnalysisReport ?? '');

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
            left: 16,
            right: 16,
            top: 16,
          ),
          child: StatefulBuilder(
            builder: (ctx, setModal) {
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Update for team',
                      style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: chosenSession,
                      decoration: const InputDecoration(
                        labelText: 'Session type',
                        border: OutlineInputBorder(),
                      ),
                      items: _sessionTypes
                          .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setModal(() => chosenSession = v);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: reportCtrl,
                      maxLines: 8,
                      decoration: const InputDecoration(
                        labelText: 'Analysis report / notes',
                        alignLabelWithHint: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final sheetNav = Navigator.of(ctx);
                        final text = reportCtrl.text.trim();
                        final updated = _analysis.copyWith(
                          sessionType: chosenSession,
                          textAnalysisReport:
                              text.isEmpty ? _analysis.textAnalysisReport : text,
                        );
                        await AnalysisStorage.updateAnalysis(updated);
                        await TeamCatalogService.publishFromAnalysis(
                          updated,
                          textAnalysisReport: updated.textAnalysisReport,
                        );
                        if (!mounted) return;
                        if (ctx.mounted) {
                          sheetNav.pop();
                        }
                        setState(() => _analysis = updated);
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Saved. Your team will see this update.',
                            ),
                          ),
                        );
                      },
                      child: const Text('Save & sync to team'),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
    reportCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Analysis Details'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      floatingActionButton: (!widget.readOnly && _isCoach)
          ? FloatingActionButton.extended(
              onPressed: _showCoachEditSheet,
              icon: const Icon(Icons.edit),
              label: const Text('Edit'),
            )
          : null,
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20.0),
              color: Theme.of(context).colorScheme.inversePrimary.withOpacity(0.1),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Analysis Details',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Session Type: ${_analysis.sessionType}',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Colors.grey[700],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Video: ${_analysis.videoName}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.grey[600],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            if (_analysis.videoPath != null)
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
                      child: GestureDetector(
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
                            else if (_isInitializing)
                              const Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  CircularProgressIndicator(),
                                  SizedBox(height: 16),
                                  Text('Loading video...'),
                                ],
                              )
                            else if (_hasError)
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
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16.0),
                                    child: Text(
                                      _errorMessage ?? 'Error loading video',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: Colors.red,
                                          ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ],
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
                                    _analysis.videoName,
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
                    ),
                    const SizedBox(height: 32),
                  ],
                ),
              ),

            if (_analysis.textAnalysisReport != null &&
                _analysis.textAnalysisReport!.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Written report',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.grey[300]!),
                      ),
                      child: SelectableText(
                        _analysis.textAnalysisReport!,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              height: 1.45,
                            ),
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Analysis Results',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),

                  if (_analysis.ballAnalysis) ...[
                    _buildAnalysisResultCard(
                      context,
                      icon: Icons.sports_soccer,
                      title: 'Ball Analysis',
                      metrics: _ballMetrics(),
                    ),
                    const SizedBox(height: 16),
                  ],

                  if (_analysis.positionAnalysis) ...[
                    _buildAnalysisResultCard(
                      context,
                      icon: Icons.location_on,
                      title: 'Position Analysis',
                      metrics: _positionMetrics(),
                    ),
                    const SizedBox(height: 16),
                  ],

                  if (_analysis.performanceAnalysis) ...[
                    _buildAnalysisResultCard(
                      context,
                      icon: Icons.speed,
                      title: 'Performance Analysis',
                      metrics: _performanceMetrics(),
                    ),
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
