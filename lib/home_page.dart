import 'package:flutter/material.dart';
import 'dart:async' show unawaited;
import 'dart:io';
import 'models/analysis_data.dart';
import 'services/analysis_storage.dart';
import 'services/pending_team_sync.dart';
import 'services/user_storage.dart';
import 'view_analysis_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<AnalysisData> _recentAnalyses = [];
  bool _isLoadingAnalyses = true;
  String? _profilePicturePath;
  String? _userRole;

  @override
  void initState() {
    super.initState();
    unawaited(PendingTeamSync.trySyncToFirestore());
    _loadRecentAnalyses();
    _loadProfilePicture();
    _loadUserRole();
  }

  Future<void> _loadUserRole() async {
    final role = await UserStorage.getUserRole();
    if (mounted) {
      setState(() => _userRole = role);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loadRecentAnalyses();
    _loadProfilePicture();
    _loadUserRole();
  }


  Future<void> _loadProfilePicture() async {
    final profilePicture = await UserStorage.getProfilePicture();
    if (mounted) {
      setState(() {
        _profilePicturePath = profilePicture;
      });
    }
  }

  Future<void> _loadRecentAnalyses() async {
    final analyses = await AnalysisStorage.getSavedAnalyses();
    // Sort by newest first and take the 3 most recent
    analyses.sort((a, b) => b.dateCreated.compareTo(a.dateCreated));
    
    if (mounted) {
      setState(() {
        _recentAnalyses = analyses.take(3).toList();
        _isLoadingAnalyses = false;
      });
    }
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
    final months = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December'
    ];
    
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }

  String _getAnalysisTypes(AnalysisData analysis) {
    final types = <String>[];
    if (analysis.ballAnalysis) types.add('Ball');
    if (analysis.positionAnalysis) types.add('Position');
    if (analysis.performanceAnalysis) types.add('Performance');
    return types.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Home'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        elevation: 0,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16.0),
            child: GestureDetector(
              onTap: () async {
                await Navigator.pushNamed(context, '/profile');
                // Reload profile picture when returning from profile page
                _loadProfilePicture();
              },
              child: CircleAvatar(
                radius: 18,
                backgroundColor: Theme.of(context).colorScheme.primary,
                backgroundImage: _profilePicturePath != null
                    ? FileImage(File(_profilePicturePath!))
                    : null,
                child: _profilePicturePath == null
                    ? const Icon(
                        Icons.person,
                        color: Colors.white,
                        size: 20,
                      )
                    : null,
              ),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Welcome Section
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20.0),
              color: Theme.of(context).colorScheme.inversePrimary.withOpacity(0.1),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Welcome back!',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _userRole == 'Player'
                        ? 'Open Team catalogue for videos and analyses from your coach.'
                        : 'Analyze your sports videos and improve your game',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Colors.grey[700],
                    ),
                  ),
                ],
              ),
            ),
            
            const SizedBox(height: 24),
            
            // Quick Actions Section
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Quick Actions',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),

                  if (_userRole == 'Coach' || _userRole == 'Player') ...[
                    _buildActionCard(
                      context,
                      icon: Icons.groups,
                      title: 'Team catalogue',
                      subtitle: _userRole == 'Player'
                          ? 'Videos and analyses shared by your coach'
                          : 'Shared with everyone on your team (live updates)',
                      onTap: () {
                        Navigator.pushNamed(context, '/team-catalog');
                      },
                    ),
                    const SizedBox(height: 12),
                  ],

                  if (_userRole != 'Player') ...[
                    _buildActionCard(
                      context,
                      icon: Icons.video_library,
                      title: 'Upload Video',
                      subtitle: 'Analyze a new sports video',
                      onTap: () async {
                        await Navigator.pushNamed(context, '/upload-video');
                        _loadRecentAnalyses();
                      },
                    ),
                    const SizedBox(height: 12),
                    _buildActionCard(
                      context,
                      icon: Icons.videocam,
                      title: 'Record Video',
                      subtitle: 'Record and analyze in real-time',
                      onTap: () async {
                        await Navigator.pushNamed(context, '/record-video');
                        _loadRecentAnalyses();
                      },
                    ),
                    const SizedBox(height: 12),
                  ],

                  _buildActionCard(
                    context,
                    icon: Icons.analytics,
                    title: 'View Analysis',
                    subtitle: _userRole == 'Player'
                        ? 'Analyses saved on this device'
                        : 'Browse your past analyses',
                    onTap: () {
                      Navigator.pushNamed(context, '/view-analysis');
                    },
                  ),
                ],
              ),
            ),
            
            const SizedBox(height: 32),
            
            // Recent Analyses Section
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Recent Analyses',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  
                  // Recent Analysis Cards
                  if (_isLoadingAnalyses)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32.0),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  else if (_recentAnalyses.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(24.0),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.grey[300]!),
                      ),
                      child: Center(
                        child: Column(
                          children: [
                            Icon(
                              Icons.analytics_outlined,
                              size: 48,
                              color: Colors.grey[400],
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'No analyses yet',
                              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                                color: Colors.grey[600],
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Analyze a video to see it here',
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: Colors.grey[500],
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    ..._recentAnalyses.asMap().entries.map((entry) {
                      final index = entry.key;
                      final analysis = entry.value;
                      return Padding(
                        padding: EdgeInsets.only(bottom: index < _recentAnalyses.length - 1 ? 12 : 0),
                        child: _buildRecentAnalysisCard(
                          context,
                          analysis: analysis,
                        ),
                      );
                    }).toList(),
                ],
              ),
            ),
            
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  Widget _buildActionCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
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
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.inversePrimary.withOpacity(0.2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                icon,
                color: Theme.of(context).colorScheme.primary,
                size: 28,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.grey[600],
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
    );
  }

  Widget _buildRecentAnalysisCard(
    BuildContext context, {
    required AnalysisData analysis,
  }) {
    final analysisTypes = _getAnalysisTypes(analysis);
    
    return InkWell(
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => SavedAnalysisDetailPage(analysis: analysis),
          ),
        );
        // Reload recent analyses when returning
        _loadRecentAnalyses();
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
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
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${analysis.sessionType} • $analysisTypes',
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
    );
  }

}
