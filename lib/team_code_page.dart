import 'dart:async' show Timer, unawaited;

import 'package:flutter/material.dart';

import 'services/pending_team_sync.dart';

class TeamCodePageArgs {
  const TeamCodePageArgs({
    required this.teamCode,
    this.cloudSyncPending = false,
  });

  final String teamCode;
  final bool cloudSyncPending;
}

class TeamCodePage extends StatefulWidget {
  const TeamCodePage({super.key});

  @override
  State<TeamCodePage> createState() => _TeamCodePageState();
}

class _TeamCodePageState extends State<TeamCodePage> {
  Timer? _syncTimer;
  bool _ready = false;
  bool _showPendingBanner = false;
  String _teamCode = '';
  String? _parseError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _readRouteArgs();
    });
  }

  void _readRouteArgs() {
    if (!mounted) {
      return;
    }
    final raw = ModalRoute.of(context)?.settings.arguments;
    if (raw is TeamCodePageArgs) {
      setState(() {
        _teamCode = raw.teamCode;
        _showPendingBanner = raw.cloudSyncPending;
        _ready = true;
      });
      if (raw.cloudSyncPending) {
        _startSyncTimer();
      }
    } else if (raw is String) {
      setState(() {
        _teamCode = raw;
        _ready = true;
      });
      unawaited(_refreshPendingAndMaybeStartTimer());
    } else {
      setState(() {
        _parseError = 'Missing team code';
        _ready = true;
      });
    }
  }

  Future<void> _refreshPendingAndMaybeStartTimer() async {
    final p = await PendingTeamSync.hasPending;
    if (!mounted) {
      return;
    }
    setState(() {
      _showPendingBanner = p;
    });
    if (p) {
      _startSyncTimer();
    }
  }

  void _startSyncTimer() {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(const Duration(seconds: 6), (_) async {
      if (!mounted) {
        return;
      }
      if (!_showPendingBanner) {
        return;
      }
      final done = await PendingTeamSync.trySyncToFirestore();
      if (done && mounted) {
        setState(() {
          _showPendingBanner = false;
        });
        _syncTimer?.cancel();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Team is synced to the cloud. You can share this code with players.',
            ),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    super.dispose();
  }

  void _goHome(BuildContext context) {
    Navigator.pushReplacementNamed(context, '/home');
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }
    if (_parseError != null) {
      return Scaffold(
        appBar: AppBar(
          backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(_parseError!),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Close',
            onPressed: () => _goHome(context),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_showPendingBanner) ...[
              Card(
                color: Colors.orange.shade100,
                child: Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: Text(
                    'Cloud sync is pending. In the Firebase console, open Build → Firestore and create the database. '
                    'This bar clears when the team is in the cloud.',
                    style: TextStyle(
                      color: Colors.orange.shade900,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            const Text(
              'THIS IS YOUR TEAM CODE:',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 24),
            SelectableText(
              _teamCode.isEmpty ? '——' : _teamCode,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    letterSpacing: 4,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
