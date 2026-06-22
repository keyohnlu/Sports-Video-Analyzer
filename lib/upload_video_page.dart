import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'models/analysis_data.dart';
import 'services/analysis_storage.dart';
import 'services/team_catalog_service.dart';

class UploadVideoPage extends StatefulWidget {
  const UploadVideoPage({super.key});

  @override
  State<UploadVideoPage> createState() => _UploadVideoPageState();
}

/// Current step in the AI upload / analysis pipeline.
enum AnalysisProgressPhase {
  idle,
  uploadingFile,
  analyzing,
  saving,
  complete,
}

/// How the coach wants the uploaded video to be analysed.
enum AnalysisMode {
  /// Coach writes the analysis themselves in a textbox; AI is skipped.
  manual,

  /// Backend AI service produces the report (existing behaviour).
  ai,
}

class _UploadVideoPageState extends State<UploadVideoPage> {
  PlatformFile? _pickedVideo;
  String _selectedSessionType = 'Game';
  bool _isUploading = false;

  /// Disables Browse while the system picker / import is running.
  bool _pickInProgress = false;

  /// Shown under Browse while the OS copies the chosen video into app storage.
  String? _pickStatusMessage;

  /// Estimated import progress while the OS copies the chosen video (0.0–1.0).
  double _pickImportProgress = 0.0;
  int _pickImportElapsedSec = 0;
  Timer? _pickImportTimer;
  DateTime? _pickImportStartedAt;

  AnalysisMode _analysisMode = AnalysisMode.ai;
  final TextEditingController _manualReportController = TextEditingController();

  bool _ballAnalysis = true;
  bool _positionAnalysis = true;
  bool _performanceAnalysis = true;

  /// Plain-text report from POST /api/analyze-video when successful.
  String? _analysisReport;

  /// User-facing error when the request fails or the API returns success: false.
  String? _analysisError;

  /// Last API URL used (helps debug “could not reach server” on devices).
  String? _lastAnalysisUrl;

  /// Timestamped lines shown while uploading / analyzing (newest last).
  final List<String> _uploadLog = [];
  final ScrollController _logScrollController = ScrollController();

  /// Overall progress 0.0–1.0 (upload + server analysis + save).
  double _uploadProgress = 0.0;
  String _progressMessage = '';
  AnalysisProgressPhase _progressPhase = AnalysisProgressPhase.idle;

  /// File-upload progress 0.0–1.0 (bytes sent ÷ file size).
  double _fileUploadProgress = 0.0;
  int _fileBytesSent = 0;
  int _fileBytesTotal = 0;
  double _fileUploadSpeedBps = 0.0;
  DateTime? _fileUploadStartedAt;
  DateTime? _lastFileUploadUiTick;
  int _lastFileUploadLogPercent = -1;

  /// Active backend job id (polled for server-side progress).
  String? _activeJobId;
  int _serverLogsMerged = 0;

  @override
  void dispose() {
    _pickImportTimer?.cancel();
    _manualReportController.dispose();
    _logScrollController.dispose();
    _pickInProgress = false;
    _pickStatusMessage = null;
    super.dispose();
  }

  void _startPickImportTimer() {
    _pickImportTimer?.cancel();
    _pickImportStartedAt = DateTime.now();
    _pickImportElapsedSec = 0;
    _pickImportProgress = 0.02;
    _pickImportTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_pickInProgress) return;
      final elapsed =
          DateTime.now().difference(_pickImportStartedAt!).inSeconds;
      setState(() {
        _pickImportElapsedSec = elapsed;
        // OS copy has no byte callback — slow estimate caps at 90% until done.
        _pickImportProgress = (elapsed / 120 * 0.90).clamp(0.02, 0.90);
      });
    });
  }

  void _stopPickImportTimer({bool complete = false}) {
    _pickImportTimer?.cancel();
    _pickImportTimer = null;
    if (!mounted) return;
    if (complete) {
      setState(() => _pickImportProgress = 1.0);
    }
  }

  String _formatElapsed(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '${m.toString().padLeft(1, '0')}:${s.toString().padLeft(2, '0')}';
  }

  Widget _buildFileImportProgressPanel(BuildContext context) {
    final percent = (_pickImportProgress * 100).round().clamp(0, 100);
    final status = _pickStatusMessage ?? 'Importing video…';

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.orange.shade50,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.orange.shade200),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.downloading, size: 20, color: Colors.orange.shade800),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Importing video',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: Colors.orange.shade900,
                        ),
                  ),
                ),
                Text(
                  _pickImportProgress >= 0.99 ? '100%' : '~$percent%',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: Colors.orange.shade800,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: _pickImportProgress,
                minHeight: 10,
                backgroundColor: Colors.orange.shade100,
                color: Colors.orange.shade600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              status,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Colors.orange.shade900,
                    fontWeight: FontWeight.w500,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              'Elapsed: ${_formatElapsed(_pickImportElapsedSec)} · '
              'Large files from Downloads can take 1–3 minutes',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Colors.orange.shade800,
                  ),
            ),
          ],
        ),
      ),
    );
  }

  final List<String> _sessionTypes = [
    'Game',
    'Scrimmage',
    'Practice',
    'Training',
    'Tournament',
    'Match',
  ];

  static const List<String> _videoExtensions = [
    'mp4',
    'mov',
    'avi',
    'mkv',
    'webm',
    'mpeg',
    'mpg',
    'wmv',
    'flv',
    'm4v',
    '3gp',
  ];

  /// Base URL for the Flask backend (no trailing slash).
  ///
  /// Uses [dotenv] `ANALYSIS_API_BASE_URL` when set. Otherwise:
  /// - **Android:** `http://10.0.2.2:5000` so the **emulator** reaches the host PC
  ///   (`127.0.0.1` on the phone is the phone itself, not your computer).
  /// - **Others:** `http://127.0.0.1:5000` (works for desktop and iOS Simulator on Mac).
  ///
  /// On a **physical phone**, set `ANALYSIS_API_BASE_URL` to `http://<your-pc-lan-ip>:5000`.
  String _analysisApiBaseUrl() {
    final fromEnv = dotenv.env['ANALYSIS_API_BASE_URL']?.trim();
    if (fromEnv != null && fromEnv.isNotEmpty) {
      return fromEnv.endsWith('/') ? fromEnv.substring(0, fromEnv.length - 1) : fromEnv;
    }
    if (kIsWeb) {
      return 'http://127.0.0.1:5000';
    }
    if (Platform.isAndroid) {
      return 'http://10.0.2.2:5000';
    }
    return 'http://127.0.0.1:5000';
  }

  Uri _uploadVideoUri() {
    final base = _analysisApiBaseUrl();
    return Uri.parse('$base/api/upload-video');
  }

  Uri _analysisStatusUri(String jobId) {
    final base = _analysisApiBaseUrl();
    return Uri.parse('$base/api/analysis-status/$jobId');
  }

  /// HTTP client with a finite connection timeout so unreachable servers fail fast.
  http.Client _newAnalysisHttpClient() {
    if (kIsWeb) {
      return http.Client();
    }
    final ioHttp = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..idleTimeout = const Duration(minutes: 35);
    return IOClient(ioHttp);
  }

  void _setProgress(
    double value,
    String message, {
    AnalysisProgressPhase? phase,
  }) {
    if (!mounted) return;
    setState(() {
      _uploadProgress = value.clamp(0.0, 1.0);
      _progressMessage = message;
      if (phase != null) {
        _progressPhase = phase;
      }
    });
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String _formatSpeed(double bytesPerSecond) {
    if (bytesPerSecond <= 0) return '';
    if (bytesPerSecond < 1024 * 1024) {
      return '${(bytesPerSecond / 1024).toStringAsFixed(1)} KB/s';
    }
    return '${(bytesPerSecond / (1024 * 1024)).toStringAsFixed(1)} MB/s';
  }

  void _resetFileUploadTracking({required int totalBytes}) {
    _fileUploadProgress = 0.0;
    _fileBytesSent = 0;
    _fileBytesTotal = totalBytes;
    _fileUploadSpeedBps = 0.0;
    _fileUploadStartedAt = DateTime.now();
    _lastFileUploadUiTick = null;
    _lastFileUploadLogPercent = -1;
  }

  void _onFileUploadBytes(int sent, int total) {
    if (total <= 0) return;

    final now = DateTime.now();
    final started = _fileUploadStartedAt ?? now;
    final elapsed = now.difference(started).inMilliseconds;
    if (elapsed > 0) {
      _fileUploadSpeedBps = sent * 1000 / elapsed;
    }

    _fileBytesSent = sent;
    _fileBytesTotal = total;
    _fileUploadProgress = (sent / total).clamp(0.0, 1.0);

    final percent = (_fileUploadProgress * 100).round().clamp(0, 100);
    final speed = _formatSpeed(_fileUploadSpeedBps);
    final shouldRefreshUi = _lastFileUploadUiTick == null ||
        now.difference(_lastFileUploadUiTick!) >=
            const Duration(milliseconds: 200);

    if (shouldRefreshUi && mounted) {
      _lastFileUploadUiTick = now;
      setState(() {
        _progressPhase = AnalysisProgressPhase.uploadingFile;
        _uploadProgress = _fileUploadProgress * _uploadPhaseEnd;
        _progressMessage = speed.isEmpty
            ? 'Uploading video… $percent%'
            : 'Uploading video… $percent% ($speed)';
      });
    }

    final logMilestone = percent >= _lastFileUploadLogPercent + 10;
    if (logMilestone || (percent == 100 && _lastFileUploadLogPercent < 100)) {
      _lastFileUploadLogPercent = percent == 100 ? 100 : (percent ~/ 10) * 10;
      final speedSuffix = speed.isEmpty ? '' : ' · $speed';
      _logUpload(
        'Upload: ${_formatBytes(sent)} / ${_formatBytes(total)} ($percent%)$speedSuffix',
      );
    }
  }

  Widget _buildFileUploadProgressPanel(BuildContext context) {
    final percent = (_fileUploadProgress * 100).round().clamp(0, 100);
    final speed = _formatSpeed(_fileUploadSpeedBps);
    final sentLabel = _formatBytes(_fileBytesSent);
    final totalLabel =
        _fileBytesTotal > 0 ? _formatBytes(_fileBytesTotal) : '…';

    return Card(
      elevation: 0,
      color: Colors.blue.shade50,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.blue.shade200),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.cloud_upload, size: 22, color: Colors.blue.shade700),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Uploading video file',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: Colors.blue.shade900,
                        ),
                  ),
                ),
                Text(
                  '$percent%',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: Colors.blue.shade800,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: _fileUploadProgress > 0 ? _fileUploadProgress : null,
                minHeight: 12,
                backgroundColor: Colors.blue.shade100,
                color: Colors.blue.shade600,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '$sentLabel of $totalLabel transferred'
              '${speed.isEmpty ? '' : ' · $speed'}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Colors.blue.shade900,
                    fontWeight: FontWeight.w500,
                  ),
            ),
          ],
        ),
      ),
    );
  }

  void _logUpload(String message) {
    final time = TimeOfDay.now().format(context);
    final line = '$time — $message';
    debugPrint('[upload] $line');
    if (!mounted) return;
    setState(() {
      _uploadLog.add(line);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_logScrollController.hasClients) return;
      _logScrollController.animateTo(
        _logScrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  void _mergeServerLogs(List<dynamic>? serverLog) {
    if (serverLog == null || !mounted) return;
    for (var i = _serverLogsMerged; i < serverLog.length; i++) {
      final line = serverLog[i];
      if (line is String && line.isNotEmpty) {
        _logUpload('Server: $line');
      }
    }
    _serverLogsMerged = serverLog.length;
  }

  Widget _buildProgressPanel(BuildContext context) {
    if (_progressPhase == AnalysisProgressPhase.uploadingFile) {
      return _buildFileUploadProgressPanel(context);
    }

    final percent = (_uploadProgress * 100).round().clamp(0, 100);
    final title = switch (_progressPhase) {
      AnalysisProgressPhase.analyzing => 'Running AI analysis',
      AnalysisProgressPhase.saving => 'Saving and sharing',
      AnalysisProgressPhase.complete => 'Complete',
      _ => 'Overall progress',
    };
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.35),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.35),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.hourglass_top,
                  size: 20,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      if (_progressMessage.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          _progressMessage,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: Colors.grey.shade700,
                              ),
                        ),
                      ],
                    ],
                  ),
                ),
                Text(
                  '$percent%',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: _uploadProgress > 0 ? _uploadProgress : null,
                minHeight: 10,
                backgroundColor: Colors.grey.shade300,
              ),
            ),
            if (_activeJobId != null) ...[
              const SizedBox(height: 8),
              Text(
                'Job $_activeJobId',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.grey.shade600,
                      fontFamily: 'monospace',
                    ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildUploadLogPanel(BuildContext context) {
    return Card(
      elevation: 0,
      color: Colors.grey.shade100,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.grey.shade300),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.receipt_long, size: 20, color: Colors.grey.shade700),
                const SizedBox(width: 8),
                Text(
                  'Progress log',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: ListView.builder(
                controller: _logScrollController,
                shrinkWrap: true,
                itemCount: _uploadLog.length,
                itemBuilder: (context, index) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      _uploadLog[index],
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontFamily: 'monospace',
                            height: 1.35,
                          ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _userFacingError(Object error) {
    if (error is StateError) {
      return error.message;
    }
    final text = error.toString();
    const statePrefix = 'StateError: ';
    if (text.startsWith(statePrefix)) {
      return text.substring(statePrefix.length);
    }
    const formatPrefix = 'FormatException: ';
    if (text.startsWith(formatPrefix)) {
      return text.substring(formatPrefix.length);
    }
    return text;
  }

  void _showUploadSnack(String message, {bool isError = true}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red : Colors.green,
        duration: Duration(seconds: isError ? 8 : 4),
      ),
    );
  }

  String _analysisServerUnreachableMessage() {
    final base = _analysisApiBaseUrl();
    final health = '$base/api/health';
    return 'Cannot reach the analysis server at:\n$health\n\n'
        '• Start the backend on your computer:\n'
        '  cd backend\n'
        '  python app.py\n'
        '• Physical phone/tablet: add to the project .env file:\n'
        '  ANALYSIS_API_BASE_URL=http://YOUR_PC_LAN_IP:5000\n'
        '  (same Wi‑Fi as the device; find IP with ipconfig on Windows)\n'
        '• Android emulator: use http://10.0.2.2:5000 (default)\n'
        '• This PC / iOS Simulator: use http://127.0.0.1:5000 (default)';
  }

  static const _videoTypeGroup = XTypeGroup(
    label: 'Video',
    extensions: _videoExtensions,
  );

  PlatformFile? _platformFileFromXFile(XFile? xFile) {
    if (xFile == null) return null;
    final path = xFile.path;
    return PlatformFile(
      name: xFile.name,
      path: path.isNotEmpty ? path : null,
      size: 0,
    );
  }

  /// Desktop / web file dialog via [file_selector] (returns a path only).
  Future<PlatformFile?> _openVideoWithFileSelector() async {
    final xFile = await openFile(acceptedTypeGroups: const [_videoTypeGroup]);
    return _platformFileFromXFile(xFile);
  }

  Future<void> _prepareFilePicker() async {
    try {
      await FilePicker.platform.clearTemporaryFiles();
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 400));
  }

  /// Phones: [file_picker] copies the chosen file to a cache path without loading
  /// the whole video into RAM. ([file_selector] on Android loads the entire file
  /// as bytes and crashes the app on large videos.)
  Future<PlatformFile?> _openVideoWithFilePicker({bool retryAfterBusy = false}) async {
    await _prepareFilePicker();

    Future<FilePickerResult?> pick({
      required FileType type,
      List<String>? allowedExtensions,
    }) {
      return FilePicker.platform.pickFiles(
        type: type,
        allowedExtensions: allowedExtensions,
        allowMultiple: false,
        allowCompression: false,
        withData: false,
        withReadStream: false,
      );
    }

    FilePickerResult? result;
    try {
      result = await pick(type: FileType.video);
    } on PlatformException catch (e) {
      if (e.code == 'already_active' && !retryAfterBusy) {
        await _prepareFilePicker();
        return _openVideoWithFilePicker(retryAfterBusy: true);
      }
      if (e.code != 'invalid_format_type') rethrow;
      try {
        result = await pick(
          type: FileType.custom,
          allowedExtensions: _videoExtensions,
        );
      } on PlatformException catch (e2) {
        if (e2.code == 'already_active' && !retryAfterBusy) {
          await _prepareFilePicker();
          return _openVideoWithFilePicker(retryAfterBusy: true);
        }
        if (e2.code != 'invalid_format_type') rethrow;
        result = await pick(type: FileType.any);
      }
    }

    if (result == null || result.files.isEmpty) return null;
    return result.files.single;
  }

  /// Ensures [_pickedVideo] has a stable local path the upload pipeline can read.
  Future<PlatformFile?> _finalizePickedVideo(PlatformFile raw) async {
    if (!_isLikelyVideoFile(raw)) {
      return null;
    }

    final path = await _resolveLocalVideoPath(raw);
    if (path == null || path.isEmpty) {
      return null;
    }

    var size = raw.size;
    if (!kIsWeb && size <= 0) {
      try {
        size = await File(path).length().timeout(const Duration(seconds: 15));
      } catch (_) {
        size = 0;
      }
    }

    return PlatformFile(
      name: raw.name,
      path: path,
      size: size,
      bytes: raw.bytes,
    );
  }

  /// Files & downloads — safe per platform.
  Future<PlatformFile?> _openVideoFromFilesAndDownloads() async {
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      return _openVideoWithFilePicker();
    }
    return _openVideoWithFileSelector();
  }

  /// Gallery picker — often faster on phones than copying from Downloads.
  Future<PlatformFile?> _openVideoFromGallery() async {
    final xFile = await ImagePicker().pickVideo(
      source: ImageSource.gallery,
      maxDuration: const Duration(hours: 4),
    );
    return _platformFileFromXFile(xFile);
  }

  String? _extensionFromPathOrName(String? value) {
    if (value == null || value.isEmpty) return null;
    final dot = value.lastIndexOf('.');
    if (dot < 0 || dot >= value.length - 1) return null;
    return value.substring(dot + 1).toLowerCase();
  }

  bool _isVideoExtension(String? nameOrPath) {
    final ext = _extensionFromPathOrName(nameOrPath);
    return ext != null && _videoExtensions.contains(ext);
  }

  /// Validates without touching the filesystem (avoids hangs on OneDrive, etc.).
  bool _isLikelyVideoFile(PlatformFile file) {
    if (_isVideoExtension(file.name)) return true;
    if (_isVideoExtension(file.path)) return true;
    final ext = file.extension?.toLowerCase();
    if (ext != null && ext != file.name.toLowerCase() && _videoExtensions.contains(ext)) {
      return true;
    }
    if (kIsWeb) return file.bytes != null && file.bytes!.isNotEmpty;
    return (file.path != null && file.path!.isNotEmpty) || file.name.isNotEmpty;
  }

  /// Returns a local filesystem path suitable for upload and Firebase Storage.
  Future<String?> _resolveLocalVideoPath(PlatformFile file) async {
    final path = file.path;
    if (path != null && path.isNotEmpty) {
      return path;
    }

    final bytes = file.bytes;
    if (bytes != null && bytes.isNotEmpty) {
      final ext = _extensionFromFileName(file.name);
      final dir = await Directory.systemTemp.createTemp('coach_video_upload_');
      final tempFile = File('${dir.path}/video$ext');
      await tempFile.writeAsBytes(bytes, flush: true);
      return tempFile.path;
    }

    return path;
  }

  String _extensionFromFileName(String name) {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot >= name.length - 1) return '.mp4';
    final ext = name.substring(dot).toLowerCase();
    if (ext.length > 6) return '.mp4';
    return ext;
  }

  Future<http.MultipartFile> _multipartVideoFile(
    PlatformFile file,
    String path,
  ) async {
    if (!kIsWeb && path.isNotEmpty) {
      return http.MultipartFile.fromPath(
        'video',
        path,
        filename: file.name,
      );
    }
    final bytes = file.bytes;
    if (bytes != null && bytes.isNotEmpty) {
      return http.MultipartFile.fromBytes(
        'video',
        bytes,
        filename: file.name,
      );
    }
    throw StateError('Video file is not readable on this device.');
  }

  /// Upload occupies 0–30% of the overall progress bar.
  static const double _uploadPhaseEnd = 0.30;
  /// Server analysis (polled) occupies 30–92%.
  static const double _serverPhaseEnd = 0.92;

  Stream<List<int>> _byteStreamWithProgress({
    required Stream<List<int>> source,
    required int totalBytes,
    required void Function(int sent, int total) onBytesSent,
  }) {
    var sent = 0;
    return source.map((chunk) {
      sent += chunk.length;
      onBytesSent(sent, totalBytes);
      return chunk;
    });
  }

  Future<http.MultipartFile> _multipartVideoFileWithProgress({
    required PlatformFile file,
    required String path,
    required int totalBytes,
    required void Function(int sent, int total) onBytesSent,
  }) async {
    if (!kIsWeb && path.isNotEmpty && totalBytes > 0) {
      final stream = _byteStreamWithProgress(
        source: File(path).openRead(),
        totalBytes: totalBytes,
        onBytesSent: onBytesSent,
      );
      return http.MultipartFile(
        'video',
        stream,
        totalBytes,
        filename: file.name,
      );
    }

    final bytes = file.bytes;
    if (bytes != null && bytes.isNotEmpty) {
      const chunkSize = 256 * 1024;
      final controller = StreamController<List<int>>();
      unawaited(() async {
        try {
          var sent = 0;
          for (var offset = 0; offset < bytes.length; offset += chunkSize) {
            final end = offset + chunkSize < bytes.length
                ? offset + chunkSize
                : bytes.length;
            final chunk = bytes.sublist(offset, end);
            sent += chunk.length;
            onBytesSent(sent, bytes.length);
            controller.add(chunk);
            await Future<void>.delayed(const Duration(milliseconds: 8));
          }
          await controller.close();
        } catch (e, st) {
          if (!controller.isClosed) {
            await controller.close();
          }
          Error.throwWithStackTrace(e, st);
        }
      }());
      return http.MultipartFile(
        'video',
        controller.stream,
        bytes.length,
        filename: file.name,
      );
    }

    return _multipartVideoFile(file, path);
  }

  Future<Map<String, dynamic>> _uploadVideoToServer({
    required http.Client client,
    required PlatformFile file,
    required String path,
  }) async {
    var totalBytes = file.size;
    if (!kIsWeb && totalBytes <= 0) {
      try {
        totalBytes = await File(path).length();
      } catch (_) {
        totalBytes = 0;
      }
    }

    _resetFileUploadTracking(totalBytes: totalBytes);
    _setProgress(
      0.0,
      'Connecting…',
      phase: AnalysisProgressPhase.uploadingFile,
    );
    _logUpload('Preparing upload of "${file.name}"');
    if (totalBytes > 0) {
      _logUpload('File size: ${_formatBytes(totalBytes)}');
    }
    _logUpload('Destination: ${_uploadVideoUri().origin}');

    final request = http.MultipartRequest('POST', _uploadVideoUri());
    request.files.add(
      await _multipartVideoFileWithProgress(
        file: file,
        path: path,
        totalBytes: totalBytes,
        onBytesSent: _onFileUploadBytes,
      ),
    );

    _logUpload('Sending video data…');
    final streamed = await client
        .send(request)
        .timeout(const Duration(minutes: 30));
    final body = await streamed.stream.bytesToString().timeout(
      const Duration(minutes: 2),
    );

    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw StateError(
        'Upload failed (HTTP ${streamed.statusCode}): $body',
      );
    }

    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Server returned invalid JSON after upload');
    }
    if (decoded['success'] != true) {
      final err = decoded['error'];
      throw StateError(
        err is String ? err : 'Upload was rejected by the server.',
      );
    }

    if (totalBytes > 0) {
      _onFileUploadBytes(totalBytes, totalBytes);
    }
    _logUpload(
      'Upload complete — ${_formatBytes(totalBytes)} sent to server',
    );
    _setProgress(
      _uploadPhaseEnd,
      'Upload complete — starting analysis…',
      phase: AnalysisProgressPhase.analyzing,
    );
    return decoded;
  }

  Future<Map<String, dynamic>> _pollAnalysisJob({
    required http.Client client,
    required String jobId,
  }) async {
    while (mounted) {
      await Future<void>.delayed(const Duration(seconds: 2));

      final response = await client
          .get(_analysisStatusUri(jobId))
          .timeout(const Duration(seconds: 20));
      final body = response.body;

      Map<String, dynamic>? status;
      try {
        final decoded = jsonDecode(body);
        if (decoded is Map<String, dynamic>) {
          status = decoded;
        }
      } catch (_) {
        status = null;
      }

      if (status == null || status['success'] != true) {
        _logUpload('Waiting for server status (retrying)…');
        continue;
      }

      _mergeServerLogs(status['log'] as List<dynamic>?);

      final serverPct = (status['progress'] as num?)?.toDouble() ?? 0.0;
      final mapped = _uploadPhaseEnd +
          (serverPct / 100.0) * (_serverPhaseEnd - _uploadPhaseEnd);
      final message = status['message'] as String? ?? 'Analyzing on server…';
      _setProgress(
        mapped,
        message,
        phase: AnalysisProgressPhase.analyzing,
      );

      if (_progressPhase == AnalysisProgressPhase.analyzing &&
          status['status'] == 'aggregating') {
        _setProgress(
          mapped,
          status['message'] as String? ?? 'Writing final game report…',
          phase: AnalysisProgressPhase.analyzing,
        );
      }

      final batchCurrent = status['batch_current'];
      final batchTotal = status['batch_total'];
      if (batchCurrent is int &&
          batchTotal is int &&
          batchTotal > 0 &&
          status['status'] == 'analyzing') {
        _setProgress(
          mapped,
          'OpenAI vision: batch $batchCurrent of $batchTotal',
        );
      }

      if (status['done'] == true) {
        if (status['status'] == 'error') {
          final err = status['error'] as String? ?? 'Analysis failed on server.';
          final message = err.startsWith('Analysis failed: ')
              ? err.substring('Analysis failed: '.length)
              : err;
          throw StateError(message);
        }
        _setProgress(
          _serverPhaseEnd,
          'Analysis complete on server',
          phase: AnalysisProgressPhase.analyzing,
        );
        return status;
      }
    }

    throw StateError('Analysis cancelled — page was closed.');
  }

  Future<PlatformFile?> _pickVideoWithChooser() async {
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      final choice = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Photo gallery'),
                subtitle: const Text('Fastest on phones — pick a saved video'),
                onTap: () => Navigator.pop(context, 'gallery'),
              ),
              ListTile(
                leading: const Icon(Icons.folder_open),
                title: const Text('Files & downloads'),
                subtitle: const Text('Downloads & file manager (large files may take a minute)'),
                onTap: () => Navigator.pop(context, 'files'),
              ),
            ],
          ),
        ),
      );
      if (choice == 'gallery') {
        return _openVideoFromGallery();
      }
      if (choice == 'files') {
        return _openVideoFromFilesAndDownloads();
      }
      return null;
    }
    return _openVideoFromFilesAndDownloads();
  }

  Future<void> _pickVideoFile() async {
    if (_pickInProgress) {
      _showUploadSnack(
        'Still importing your video. Wait until the import finishes.',
      );
      return;
    }
    if (_isUploading) {
      _showUploadSnack('Analysis is running. Please wait for it to finish.');
      return;
    }

    setState(() {
      _pickInProgress = true;
      _pickStatusMessage = 'Opening file picker…';
      _pickImportProgress = 0.02;
      _pickImportElapsedSec = 0;
    });
    _startPickImportTimer();

    PlatformFile? picked;
    try {
      setState(() => _pickStatusMessage = 'Waiting for you to choose a video…');
      final raw = await _pickVideoWithChooser().timeout(
        const Duration(minutes: 5),
        onTimeout: () {
          throw TimeoutException(
            'Importing the video took too long. Try Photo gallery, a smaller file, '
            'or save the video on this device first.',
          );
        },
      );
      if (!mounted) return;
      if (raw == null) {
        return;
      }

      setState(() {
        _pickStatusMessage = 'Copying video into app storage…';
        _pickImportProgress = 0.92;
      });
      picked = await _finalizePickedVideo(raw);
      _stopPickImportTimer(complete: true);
    } on TimeoutException catch (e) {
      await _prepareFilePicker();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message ?? e.toString()),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 6),
          ),
        );
      }
    } on PlatformException catch (e) {
      await _prepareFilePicker();
      if (!mounted) return;
      final String message;
      switch (e.code) {
        case 'invalid_format_type':
          message =
              'No app on this device can pick video files. Try Photo gallery instead.';
          break;
        case 'already_active':
          message =
              'The file picker was still busy. Wait a few seconds, then tap Browse again.';
          break;
        default:
          message = 'Could not open the file picker (${e.code}). Please try again.';
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), backgroundColor: Colors.red),
      );
    } catch (e) {
      await _prepareFilePicker();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not select a video. Please try again. (${e.runtimeType})',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      _stopPickImportTimer();
      if (mounted) {
        setState(() {
          _pickInProgress = false;
          _pickStatusMessage = null;
          _pickImportProgress = 0.0;
          _pickImportElapsedSec = 0;
        });
      }
    }

    if (!mounted) return;

    if (picked == null) {
      _showUploadSnack(
        'Could not use that file. Try Photo gallery or another video format.',
      );
      return;
    }

    setState(() {
      _pickedVideo = picked;
      _analysisReport = null;
      _analysisError = null;
    });
    _showUploadSnack(
      'Video ready: ${picked.name}',
      isError: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Upload Video'),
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
                    'Upload Video',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Choose a video file from your device to analyze your performance',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Colors.grey[700],
                        ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Video file selection (replaces former URL input)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Video File',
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
                              Icons.video_file,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(width: 12),
                            Text(
                              'Select video file',
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: (_isUploading || _pickInProgress)
                              ? null
                              : _pickVideoFile,
                          icon: _pickInProgress
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                  ),
                                )
                              : const Icon(Icons.folder_open),
                          label: Text(
                            _pickInProgress ? 'Importing video…' : 'Browse…',
                          ),
                        ),
                        if (_pickInProgress) _buildFileImportProgressPanel(context),
                        const SizedBox(height: 8),
                        Text(
                          kIsWeb || Platform.isWindows || Platform.isLinux || Platform.isMacOS
                              ? 'Supported: MP4, MOV, and other common video formats.'
                              : 'On phones, choose Photo gallery for the quickest import.',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: Colors.grey[600],
                              ),
                        ),
                      ],
                    ),
                  ),

                  if (_isUploading && _analysisMode == AnalysisMode.ai) ...[
                    const SizedBox(height: 16),
                    _buildProgressPanel(context),
                    if (_progressPhase == AnalysisProgressPhase.uploadingFile &&
                        _fileBytesTotal > 0) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Upload speed depends on Wi‑Fi and the connection to your PC running the backend.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Colors.grey.shade600,
                            ),
                      ),
                    ],
                  ],

                  if (_uploadLog.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _buildUploadLogPanel(context),
                  ],

                  const SizedBox(height: 24),

                  if (_pickedVideo != null) ...[
                    Text(
                      'Selected file',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 16),
                    _buildFilePreview(context),
                    const SizedBox(height: 24),
                  ],

                  // Analysis Options Section
                  Text(
                    'Analysis Options',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 16),

                  // Sport Selection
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

                  // Upload Button
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: !_isUploading ? _uploadVideo : null,
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 56),
                        backgroundColor: Theme.of(context).colorScheme.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      child: _isUploading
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
                                      ? 'Analyzing…'
                                      : 'Saving…',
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

                  if (_analysisError != null && _analysisError!.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    _buildErrorSection(context),
                  ],

                  if (_analysisReport != null && _analysisReport!.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    _buildReportSection(context),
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

  Widget _buildFilePreview(BuildContext context) {
    final name = _pickedVideo?.name ?? 'Unknown';
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.grey[200],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey[300]!),
      ),
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Icon(
            Icons.video_file,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              name,
              style: const TextStyle(fontSize: 13),
              overflow: TextOverflow.ellipsis,
              maxLines: 2,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 20),
            onPressed: _isUploading
                ? null
                : () {
                    setState(() {
                      _pickedVideo = null;
                      _analysisReport = null;
                      _analysisError = null;
                    });
                  },
          ),
        ],
      ),
    );
  }

  Widget _buildErrorSection(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.red.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline, color: Colors.red.shade800),
              const SizedBox(width: 8),
              Text(
                'Something went wrong',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Colors.red.shade900,
                      fontWeight: FontWeight.bold,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _analysisError!,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Colors.red.shade900,
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildReportSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Analysis report',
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
            boxShadow: [
              BoxShadow(
                color: Colors.grey.withOpacity(0.1),
                spreadRadius: 1,
                blurRadius: 4,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: SelectableText(
            _analysisReport!,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  height: 1.45,
                  color: Colors.grey[900],
                ),
          ),
        ),
      ],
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
            onSelectionChanged: _isUploading
                ? null
                : (selection) {
                    setState(() {
                      _analysisMode = selection.first;
                      _analysisError = null;
                    });
                  },
          ),
          const SizedBox(height: 8),
          Text(
            _analysisMode == AnalysisMode.ai
                ? 'Send the video to the AI service and generate a report automatically.'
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
            enabled: !_isUploading,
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

  Future<void> _saveManualAnalysis({
    required PlatformFile file,
    required String path,
  }) async {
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
      _isUploading = true;
      _analysisReport = null;
      _analysisError = null;
      _lastAnalysisUrl = null;
    });

    try {
      final id = DateTime.now().millisecondsSinceEpoch.toString();
      final analysis = AnalysisData(
        id: id,
        videoName: file.name,
        videoPath: path,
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
          preferredLocalVideoPath: path,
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
      setState(() {
        _analysisReport = manualText;
        _analysisError = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(snackMessage),
          backgroundColor: snackColor,
          duration: const Duration(seconds: 5),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _analysisError =
            'Could not save your analysis. Please try again. (${e.runtimeType})';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isUploading = false;
        });
      }
    }
  }

  Future<void> _uploadVideo() async {
    if (_pickInProgress) {
      _showUploadSnack(
        'A video is still being imported. Wait until Browse finishes.',
      );
      return;
    }
    if (_isUploading) return;

    final file = _pickedVideo;
    if (file == null) {
      _showUploadSnack('Please select a video file first (tap Browse).');
      return;
    }

    final path = await _resolveLocalVideoPath(file);
    if (!mounted) return;
    if (path == null || path.isEmpty) {
      _showUploadSnack(
        'Could not read the video file. Try choosing the file again.',
      );
      return;
    }

    if (_analysisMode == AnalysisMode.manual) {
      await _saveManualAnalysis(file: file, path: path);
      return;
    }

    final uploadUri = _uploadVideoUri();
    setState(() {
      _isUploading = true;
      _analysisReport = null;
      _analysisError = null;
      _lastAnalysisUrl = uploadUri.toString();
      _uploadLog.clear();
      _uploadProgress = 0.0;
      _progressMessage = 'Preparing…';
      _progressPhase = AnalysisProgressPhase.uploadingFile;
      _fileUploadProgress = 0.0;
      _fileBytesSent = 0;
      _fileBytesTotal = 0;
      _fileUploadSpeedBps = 0.0;
      _activeJobId = null;
      _serverLogsMerged = 0;
    });
    _logUpload('Starting AI analysis for "${file.name}"');
    _logUpload('Server: ${uploadUri.origin}');
    _showUploadSnack(
      'Connecting to the analysis server…',
      isError: false,
    );

    final client = _newAnalysisHttpClient();
    try {
      _setProgress(
        0.02,
        'Connecting to server…',
        phase: AnalysisProgressPhase.uploadingFile,
      );
      final uploadResult = await _uploadVideoToServer(
        client: client,
        file: file,
        path: path,
      );

      final jobId = uploadResult['job_id'];
      if (jobId is! String || jobId.isEmpty) {
        throw StateError('Server did not return a job id.');
      }

      if (!mounted) return;
      setState(() => _activeJobId = jobId);
      _logUpload('Upload complete — job $jobId started on server');
      _logUpload('Polling server for frame extraction and AI progress…');

      final status = await _pollAnalysisJob(client: client, jobId: jobId);
      if (!mounted) return;

      final report = status['report'];
      if (report is! String || report.trim().isEmpty) {
        _logUpload('Error: empty report from server');
        setState(() {
          _analysisError =
              'The analysis completed but no report text was returned. Please try again.';
        });
        return;
      }

      final trimmed = report.trim();
      final frameCount = status['frame_count'];
      final batchTotal = status['batch_total'];
      if (frameCount is int && batchTotal is int) {
        _logUpload('Server processed $frameCount frame(s) in $batchTotal batch(es)');
      }

      _setProgress(
        0.94,
        'Saving report on this device…',
        phase: AnalysisProgressPhase.saving,
      );
      _logUpload('Report ready (${trimmed.length} characters). Saving locally…');

      final id = DateTime.now().millisecondsSinceEpoch.toString();
      final analysis = AnalysisData(
        id: id,
        videoName: file.name,
        videoPath: path,
        sessionType: _selectedSessionType,
        dateCreated: DateTime.now(),
        ballAnalysis: _ballAnalysis,
        positionAnalysis: _positionAnalysis,
        performanceAnalysis: _performanceAnalysis,
        ballAnalysisResults: {},
        positionAnalysisResults: {},
        performanceAnalysisResults: {},
        textAnalysisReport: trimmed,
      );
      await AnalysisStorage.saveAnalysis(analysis);

      if (!mounted) return;
      setState(() {
        _analysisReport = trimmed;
        _analysisError = null;
      });

      try {
        _setProgress(
          0.96,
          'Sharing with your team…',
          phase: AnalysisProgressPhase.saving,
        );
        _logUpload('Sharing with your team (Firestore / Storage)…');
        final videoUploaded = await TeamCatalogService.publishFromAnalysis(
          analysis,
          textAnalysisReport: trimmed,
          preferredLocalVideoPath: path,
        ).timeout(const Duration(minutes: 15));
        if (!mounted) return;
        _setProgress(
          1.0,
          'Complete',
          phase: AnalysisProgressPhase.complete,
        );
        _logUpload(
          videoUploaded
              ? 'Team share complete (video + report).'
              : 'Report shared; video upload to Storage failed or timed out.',
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              TeamCatalogService.successMessage(
                videoUploaded: videoUploaded,
              ),
            ),
            backgroundColor: videoUploaded ? Colors.green : Colors.orange,
            duration: const Duration(seconds: 5),
          ),
        );
      } on TimeoutException {
        _setProgress(
          1.0,
          'Complete (team share timed out)',
          phase: AnalysisProgressPhase.complete,
        );
        _logUpload('Team share timed out (analysis is still saved locally).');
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Analysis is ready. Sharing the video with your team timed out; '
              'try again or use a shorter clip.',
            ),
            backgroundColor: Colors.orange,
            duration: Duration(seconds: 6),
          ),
        );
      } catch (e) {
        _setProgress(
          1.0,
          'Complete (team share failed)',
          phase: AnalysisProgressPhase.complete,
        );
        if (!mounted) return;
        _logUpload('Team share failed: $e');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Analysis is ready, but sharing with your team failed. '
              '${TeamCatalogService.failureMessage(e)}',
            ),
            backgroundColor: Colors.orange,
            duration: const Duration(seconds: 6),
          ),
        );
      }
      return;
    } on SocketException catch (_) {
      if (!mounted) return;
      final msg = _analysisServerUnreachableMessage();
      _logUpload('Error: cannot reach server (socket)');
      setState(() => _analysisError = msg);
      _showUploadSnack(
        'Cannot reach the analysis server. Is python app.py running?',
      );
    } on http.ClientException catch (_) {
      if (!mounted) return;
      final msg = _analysisServerUnreachableMessage();
      _logUpload('Error: cannot reach server (client)');
      setState(() => _analysisError = msg);
      _showUploadSnack(
        'Cannot reach the analysis server. Is python app.py running?',
      );
    } on StateError catch (e) {
      if (!mounted) return;
      final msg = _userFacingError(e);
      _logUpload('Analysis error: $msg');
      setState(() => _analysisError = msg);
      _showUploadSnack(msg);
    } on TimeoutException catch (_) {
      if (!mounted) return;
      const msg =
          'The request took too long. Try a shorter video or check that the backend is running.';
      _logUpload('Error: request timed out');
      setState(() => _analysisError = msg);
      _showUploadSnack(msg);
    } catch (e) {
      if (!mounted) return;
      final msg = _userFacingError(e);
      _logUpload('Error: $msg');
      setState(() => _analysisError = msg);
      _showUploadSnack(msg);
    } finally {
      client.close();
      if (mounted) {
        setState(() {
          _isUploading = false;
          if (_uploadProgress >= 1.0) {
            _progressMessage = 'Complete';
          }
        });
      }
    }
  }
}
