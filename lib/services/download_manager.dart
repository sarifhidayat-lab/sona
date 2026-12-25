import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/filename_sanitizer.dart';
import '../models/download_item.dart';
import '../models/stream_info.dart';
import '../models/track.dart';
import '../models/yt_engine_mode.dart';
import 'database_service.dart';
import 'network_quality_monitor.dart';
import 'track_resolver.dart';

/// Offline download manager supporting:
/// - Up to 3 concurrent downloads
/// - User-visible Music/Sona (Android MediaStore IS_PENDING) & Documents/Sona (iOS Files)
/// - Throttled SQLite persistence (writes only on state change or every 2s)
/// - Automatic highest-quality upgrade when network returns to fast/normal
///   with deferred swap if the target track is currently playing.
class DownloadManager {
  DownloadManager({
    required DatabaseService db,
    required TrackResolver resolver,
    required NetworkQualityMonitor networkMonitor,
    this.maxConcurrent = 3,
    http.Client? httpClient,
  })  : _db = db,
        _resolver = resolver,
        _networkMonitor = networkMonitor,
        _http = httpClient ?? http.Client();

  static const MethodChannel _mediaStore =
      MethodChannel('com.local.sona/media_store');
  static const MethodChannel _ytRecorder =
      MethodChannel('com.local.sona/yt_recorder');
  static const int _hlsConcurrency = 6;
  static const int _rangeChunkCount = 4;
  static const int _minSplitBytes = 512 * 1024;

  final Map<String, Completer<({bool ok, int bytes, String? error})>>
      _ytRecCompleters = {};
  final Map<String, Future<void> Function(int bytes, double progress)>
      _ytRecProgressCallbacks = {};
  final Set<String> _activeYtRecKeys = {};

  final DatabaseService _db;
  final TrackResolver _resolver;
  final NetworkQualityMonitor _networkMonitor;
  final http.Client _http;
  final int maxConcurrent;

  final Map<String, DownloadItem> _items = {};
  final Set<String> _activeKeys = {};
  final Set<String> _pausedKeys = {};
  final Set<String> _canceledKeys = {};
  final StreamController<List<DownloadItem>> _controller =
      StreamController<List<DownloadItem>>.broadcast();

  StreamSubscription<NetworkTier>? _tierSub;
  String? _currentlyPlayingTrackKey;
  DateTime _lastEmitAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _initialized = false;

  Stream<List<DownloadItem>> get stream => _controller.stream;
  List<DownloadItem> get items =>
      _items.values.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    if (Platform.isAndroid) {
      _ytRecorder.setMethodCallHandler((call) async {
        final args = call.arguments as Map?;
        if (args == null) return;
        final recId = args['recId'] as String?;
        if (recId == null) return;
        if (call.method == 'onYtRecordProgress') {
          final bytes = (args['bytes'] as num?)?.toInt() ?? 0;
          final progress = (args['progress'] as num?)?.toDouble() ?? 0.0;
          final cb = _ytRecProgressCallbacks[recId];
          if (cb != null) unawaited(cb(bytes, progress));
        } else if (call.method == 'onYtRecordComplete') {
          final ok = args['ok'] == true;
          final bytes = (args['bytes'] as num?)?.toInt() ?? 0;
          final error = args['error'] as String?;
          final completer = _ytRecCompleters.remove(recId);
          _ytRecProgressCallbacks.remove(recId);
          if (completer != null && !completer.isCompleted) {
            completer.complete((ok: ok, bytes: bytes, error: error));
          }
        }
      });
    }
    final saved = await _db.getAllDownloads();
    for (final item in saved) {
      // Any downloading task interrupted by app kill resumes as paused/queued.
      final restored = item.status == DownloadStatus.downloading
          ? item.copyWith(status: DownloadStatus.queued)
          : item;
      _items[item.trackId] = restored;
    }
    _emit(force: true);

    _tierSub = _networkMonitor.tierStream.listen((tier) {
      if (tier == NetworkTier.fast) {
        unawaited(_enqueuePendingUpgrades());
      }
    });

    _pumpQueue();
  }

  /// Tracks the currently playing key so background quality upgrades defer
  /// atomic file swaps while that file is open in AVPlayer / ExoPlayer.
  void setCurrentlyPlayingTrack(String? trackKey) {
    final prev = _currentlyPlayingTrackKey;
    _currentlyPlayingTrackKey = trackKey;
    if (prev != null && prev != trackKey) {
      unawaited(_enqueuePendingUpgrades());
    }
  }

  Future<String> getDownloadLocationLabel() async {
    if (Platform.isAndroid) return 'Music/Sona';
    if (Platform.isIOS) return 'Files → On My iPhone → Sona';
    final dir = await getApplicationDocumentsDirectory();
    return p.join(dir.path, 'Sona');
  }

  Future<void> enqueue(Track track) async {
    final key = track.key;
    final existing = _items[key];
    if (existing != null && existing.status == DownloadStatus.completed) {
      if (!existing.upgradePending) return;
    }

    _pausedKeys.remove(key);
    _canceledKeys.remove(key);

    final item = DownloadItem(
      trackId: key,
      track: track,
      status: DownloadStatus.queued,
      progress: existing?.progress ?? 0,
      bytesReceived: existing?.bytesReceived ?? 0,
      totalBytes: existing?.totalBytes ?? 0,
      filePath: existing?.filePath,
      mediaUri: existing?.mediaUri,
      createdAt: existing?.createdAt ?? DateTime.now(),
    );
    _items[key] = item;
    await _db.upsertDownload(item);
    _emit(force: true);
    _pumpQueue();
  }

  Future<void> enqueueAll(List<Track> tracks) async {
    for (final t in tracks) {
      await enqueue(t);
    }
  }

  Future<void> pause(String trackKey) async {
    _pausedKeys.add(trackKey);
    if (_activeYtRecKeys.contains(trackKey)) {
      unawaited(_ytRecorder.invokeMethod('pause', {'recId': trackKey}));
    }
    final item = _items[trackKey];
    if (item == null) return;
    final updated = item.copyWith(status: DownloadStatus.paused);
    _items[trackKey] = updated;
    await _db.upsertDownload(updated);
    _emit(force: true);
  }

  Future<void> resume(String trackKey) async {
    _pausedKeys.remove(trackKey);
    if (_activeYtRecKeys.contains(trackKey)) {
      unawaited(_ytRecorder.invokeMethod('resume', {'recId': trackKey}));
      final item = _items[trackKey];
      if (item != null) {
        final updated =
            item.copyWith(status: DownloadStatus.downloading, clearError: true);
        _items[trackKey] = updated;
        await _db.upsertDownload(updated);
        _emit(force: true);
      }
      return;
    }
    final item = _items[trackKey];
    if (item == null) return;
    final updated =
        item.copyWith(status: DownloadStatus.queued, clearError: true);
    _items[trackKey] = updated;
    await _db.upsertDownload(updated);
    _emit(force: true);
    _pumpQueue();
  }

  Future<void> cancel(String trackKey) async {
    _canceledKeys.add(trackKey);
    _pausedKeys.remove(trackKey);
    if (_activeYtRecKeys.remove(trackKey)) {
      unawaited(_ytRecorder.invokeMethod('cancel', {'recId': trackKey}));
      final completer = _ytRecCompleters.remove(trackKey);
      _ytRecProgressCallbacks.remove(trackKey);
      if (completer != null && !completer.isCompleted) {
        completer.complete((ok: false, bytes: 0, error: 'Canceled'));
      }
    }
    final item = _items.remove(trackKey);
    if (item != null) {
      await _cleanupTempArtifacts(item);
    }
    await _db.deleteDownload(trackKey);
    _emit(force: true);
  }

  Future<void> delete(String trackKey) async {
    _canceledKeys.add(trackKey);
    _pausedKeys.remove(trackKey);
    final item = _items.remove(trackKey);
    if (item != null) {
      await _cleanupTempArtifacts(item);
      if (Platform.isAndroid && item.mediaUri != null) {
        try {
          await _mediaStore.invokeMethod('delete', {'uri': item.mediaUri});
        } catch (_) {}
      } else if (item.filePath != null) {
        final f = File(item.filePath!);
        if (await f.exists()) await f.delete();
      }
    }
    await _db.deleteDownload(trackKey);
    _emit(force: true);
  }

  Future<void> pauseAll() async {
    for (final item in _items.values.toList()) {
      if (item.status == DownloadStatus.downloading ||
          item.status == DownloadStatus.queued) {
        await pause(item.trackId);
      }
    }
  }

  Future<void> resumeAll() async {
    for (final item in _items.values.toList()) {
      if (item.status == DownloadStatus.paused ||
          item.status == DownloadStatus.failed) {
        await resume(item.trackId);
      }
    }
  }

  Future<void> _cleanupTempArtifacts(DownloadItem item) async {
    try {
      final docsDir = await getApplicationDocumentsDirectory();
      final tempDir = Directory(p.join(docsDir.path, 'Sona'));
      if (!await tempDir.exists()) return;
      final base = FilenameSanitizer.sanitizeTrackFilename(
        artist: item.track.artist,
        title: item.track.title,
        extension: item.format.isNotEmpty ? item.format : 'm4a',
      );
      final targetPath = p.join(tempDir.path, base);
      final part = File('$targetPath.part');
      if (await part.exists()) await part.delete();
      final chunksDir = Directory('$targetPath.chunks');
      if (await chunksDir.exists()) await chunksDir.delete(recursive: true);
      if (item.filePath != null) {
        final altPart = File('${item.filePath}.part');
        if (await altPart.exists()) await altPart.delete();
        final altChunks = Directory('${item.filePath}.chunks');
        if (await altChunks.exists()) await altChunks.delete(recursive: true);
      }
    } catch (_) {}
  }

  Future<void> _enqueuePendingUpgrades() async {
    final wifiOnly = (await _db.getSetting('upgrade_wifi_only')) == '1';
    if (wifiOnly && _networkMonitor.currentTier != NetworkTier.fast) {
      return;
    }
    final pending = await _db.getUpgradePendingDownloads();
    for (final item in pending) {
      if (_activeKeys.contains(item.trackId)) continue;
      if (_currentlyPlayingTrackKey == item.trackId) continue;
      _items[item.trackId] = item.copyWith(status: DownloadStatus.queued);
    }
    _emit(force: true);
    _pumpQueue();
  }

  void _pumpQueue() {
    while (_activeKeys.length < maxConcurrent) {
      final next = _items.values
          .where((i) =>
              i.status == DownloadStatus.queued &&
              !_activeKeys.contains(i.trackId) &&
              !_pausedKeys.contains(i.trackId) &&
              !(Platform.isAndroid &&
                  i.track.source == MusicSource.youtubeMusic &&
                  _activeYtRecKeys.isNotEmpty))
          .toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

      if (next.isEmpty) break;
      final item = next.first;
      _activeKeys.add(item.trackId);
      unawaited(_runDownload(item));
    }
  }

  Future<void> _runDownload(DownloadItem initial) async {
    final key = initial.trackId;
    var current = initial.copyWith(
      status: DownloadStatus.downloading,
      clearError: true,
    );
    _items[key] = current;
    await _db.upsertDownload(current);
    _emit(force: true);

    final ytMode = YouTubeEngineMode.fromStorage(
      await _db.getSetting(YouTubeEngineMode.settingKey),
    );
    File? tempPartFile;
    Directory? tempChunksDir;

    try {
      // If user forced WebView on Android, use silent background WebView
      // MSE recording directly.
      if (Platform.isAndroid &&
          current.track.source == MusicSource.youtubeMusic &&
          ytMode == YouTubeEngineMode.webView) {
        await _runYouTubeWebViewRecording(current);
        return;
      }

      final tiers =
          await _resolver.resolveStreamTiers(current.track, forceRefresh: true);
      final targetTier = _networkMonitor.currentTier == NetworkTier.slow
          ? QualityTier.low
          : QualityTier.high;
      final info = tiers.forTier(targetTier);
      final isHighest = targetTier == QualityTier.high || !tiers.hasMultipleTiers;

      final filename = FilenameSanitizer.sanitizeTrackFilename(
        artist: current.track.artist,
        title: current.track.title,
        extension: info.container,
      );

      final docsDir = await getApplicationDocumentsDirectory();
      final tempDir = Directory(p.join(docsDir.path, 'Sona'));
      if (!await tempDir.exists()) await tempDir.create(recursive: true);

      final targetPath = p.join(tempDir.path, filename);
      final partFile = File('$targetPath.part');
      final chunksDir = Directory('$targetPath.chunks');
      tempPartFile = partFile;
      tempChunksDir = chunksDir;
      final isUpgrade = initial.filePath != null || initial.mediaUri != null;

      var totalBytes = 0;
      var received = 0;
      var lastDbWrite = DateTime.now();

      Future<void> reportProgress(int bytes, int total, double progress) async {
        received = bytes;
        totalBytes = total;
        current = current.copyWith(
          bytesReceived: bytes,
          totalBytes: total > 0 ? total : bytes,
          progress: progress.clamp(0.0, 1.0),
          format: info.container,
          bitrate: info.bitrate,
        );
        _items[key] = current;
        _emit();
        final now = DateTime.now();
        if (now.difference(lastDbWrite) >= const Duration(seconds: 2)) {
          lastDbWrite = now;
          await _db.upsertDownload(current);
        }
      }

      if (info.isHls) {
        final ok = await _downloadHlsParallel(
          key: key,
          info: info,
          chunksDir: chunksDir,
          partFile: partFile,
          onProgress: (bytes, progress) => reportProgress(bytes, bytes, progress),
        );
        if (!ok) return;
      } else {
        final ok = await _downloadDirectParallel(
          key: key,
          info: info,
          chunksDir: chunksDir,
          partFile: partFile,
          onProgress: reportProgress,
        );
        if (!ok) return;
      }

      // Defer swap only when replacing an existing offline file currently open.
      while (isUpgrade && _currentlyPlayingTrackKey == key) {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (_canceledKeys.contains(key)) {
          if (await partFile.exists()) await partFile.delete();
          return;
        }
      }

      String? mediaUri;
      String finalPath = targetPath;

      if (Platform.isAndroid) {
        // Commit into user-visible Music/Sona via MediaStore IS_PENDING = 1 -> 0.
        mediaUri = await _mediaStore.invokeMethod<String>(
          'saveAudioFile',
          {
            'sourcePath': partFile.path,
            'displayName': filename,
            'mimeType': _mimeForContainer(info.container),
          },
        );
        if (await partFile.exists()) await partFile.delete();
        finalPath = 'Music/Sona/$filename';
      } else {
        // iOS Files app: atomic rename inside Documents/Sona/.
        final destFile = File(targetPath);
        if (await destFile.exists()) await destFile.delete();
        await partFile.rename(targetPath);
      }

      current = current.copyWith(
        status: DownloadStatus.completed,
        progress: 1.0,
        bytesReceived: received,
        totalBytes: totalBytes > 0 ? totalBytes : received,
        filePath: finalPath,
        mediaUri: mediaUri,
        format: info.container,
        bitrate: info.bitrate,
        isHighestQuality: isHighest,
        upgradePending: !isHighest,
        clearError: true,
      );
      _items[key] = current;
      await _db.upsertDownload(current);
      _emit(force: true);
    } catch (e) {
      if (_canceledKeys.contains(key) || _pausedKeys.contains(key)) return;
      debugPrint('[Sona/download ERROR] $key: $e');

      // On Android in Auto mode, clean up partial temp files and fall back to
      // silent WebView MSE recording when direct HTTP download fails.
      if (Platform.isAndroid &&
          current.track.source == MusicSource.youtubeMusic &&
          ytMode == YouTubeEngineMode.auto) {
        try {
          if (tempPartFile != null && await tempPartFile.exists()) {
            await tempPartFile.delete();
          }
          if (tempChunksDir != null && await tempChunksDir.exists()) {
            await tempChunksDir.delete(recursive: true);
          }
        } catch (_) {}
        debugPrint(
          '[Sona/download] Direct YT download failed ($e); '
          'falling back to WebView MSE recorder',
        );
        await _runYouTubeWebViewRecording(current);
        return;
      }

      final rawErr = e.toString();
      final friendlyError = (current.track.source == MusicSource.youtubeMusic &&
              rawErr.contains('403'))
          ? 'YouTube blocked direct download (403). Switch to Auto/WebView in Settings or use SoundCloud.'
          : rawErr;
      current = current.copyWith(
        status: DownloadStatus.failed,
        error: friendlyError,
      );
      _items[key] = current;
      await _db.upsertDownload(current);
      _emit(force: true);
    } finally {
      _activeKeys.remove(key);
      _pumpQueue();
    }
  }

  Future<void> _runYouTubeWebViewRecording(DownloadItem initial) async {
    final key = initial.trackId;
    var current = initial;
    final filename = FilenameSanitizer.sanitizeTrackFilename(
      artist: current.track.artist,
      title: current.track.title,
      extension: 'mka',
    );
    final docsDir = await getApplicationDocumentsDirectory();
    final tempDir = Directory(p.join(docsDir.path, 'Sona'));
    if (!await tempDir.exists()) await tempDir.create(recursive: true);
    final partFile = File(p.join(tempDir.path, '$filename.part'));

    var lastDbWrite = DateTime.now();
    final completer = Completer<({bool ok, int bytes, String? error})>();
    _ytRecCompleters[key] = completer;
    _activeYtRecKeys.add(key);
    _ytRecProgressCallbacks[key] = (bytes, progress) async {
      current = current.copyWith(
        bytesReceived: bytes,
        totalBytes: bytes,
        progress: progress.clamp(0.0, 0.99),
        format: 'opus',
        bitrate: 160,
      );
      _items[key] = current;
      _emit();
      final now = DateTime.now();
      if (now.difference(lastDbWrite) >= const Duration(seconds: 2)) {
        lastDbWrite = now;
        await _db.upsertDownload(current);
      }
    };

    try {
      await _ytRecorder.invokeMethod('start', {
        'recId': key,
        'videoId': current.track.id,
        'outputPath': partFile.path,
      });

      final res = await completer.future;
      if (_canceledKeys.contains(key)) {
        if (await partFile.exists()) await partFile.delete();
        return;
      }
      if (!res.ok) {
        if (await partFile.exists()) await partFile.delete();
        throw StateError(res.error ?? 'YouTube background capture failed');
      }

      final mediaUri = await _mediaStore.invokeMethod<String>(
        'saveAudioFile',
        {
          'sourcePath': partFile.path,
          'displayName': filename,
          'mimeType': 'audio/x-matroska',
        },
      );
      if (await partFile.exists()) await partFile.delete();

      current = current.copyWith(
        status: DownloadStatus.completed,
        progress: 1.0,
        bytesReceived: res.bytes,
        totalBytes: res.bytes,
        filePath: 'Music/Sona/$filename',
        mediaUri: mediaUri,
        format: 'opus',
        bitrate: 160,
        isHighestQuality: true,
        upgradePending: false,
        clearError: true,
      );
      _items[key] = current;
      await _db.upsertDownload(current);
      _emit(force: true);
    } finally {
      _activeYtRecKeys.remove(key);
      _ytRecCompleters.remove(key);
      _ytRecProgressCallbacks.remove(key);
    }
  }

  /// Downloads HLS segments in parallel (`_hlsConcurrency` workers) into
  /// resumable per-segment files inside [chunksDir], then stitches them in
  /// exact order into [partFile].
  Future<bool> _downloadHlsParallel({
    required String key,
    required StreamInfo info,
    required Directory chunksDir,
    required File partFile,
    required Future<void> Function(int bytes, double progress) onProgress,
  }) async {
    final headers = info.headers ?? const <String, String>{};
    final playlistResp = await _http
        .get(info.url, headers: headers)
        .timeout(const Duration(seconds: 12));
    if (playlistResp.statusCode != 200) {
      throw HttpException(
        'HLS playlist failed (${playlistResp.statusCode})',
        uri: info.url,
      );
    }

    Uri? initUrl;
    final segments = <Uri>[];
    final mapRegex = RegExp(r'URI="([^"]+)"');
    for (final rawLine in playlistResp.body.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXT-X-MAP:')) {
        final m = mapRegex.firstMatch(line);
        if (m != null) initUrl = info.url.resolve(m.group(1)!);
        continue;
      }
      if (line.startsWith('#')) continue;
      segments.add(info.url.resolve(line));
    }
    if (segments.isEmpty) {
      throw StateError('Empty HLS playlist');
    }

    final urls = <Uri>[
      if (initUrl != null) initUrl,
      ...segments,
    ];
    if (!await chunksDir.exists()) await chunksDir.create(recursive: true);

    var completedCount = 0;
    var totalReceived = 0;
    final pendingIndices = <int>[];

    // Resume support: keep already-downloaded segments on disk.
    for (var i = 0; i < urls.length; i++) {
      final f = File(p.join(chunksDir.path, 'seg_$i.bin'));
      if (await f.exists()) {
        final len = await f.length();
        if (len > 0) {
          completedCount++;
          totalReceived += len;
          continue;
        }
      }
      pendingIndices.add(i);
    }
    if (completedCount > 0) {
      await onProgress(totalReceived, completedCount / urls.length);
    }

    var cursor = 0;
    Object? workerError;

    Future<void> worker() async {
      while (true) {
        if (workerError != null ||
            _canceledKeys.contains(key) ||
            _pausedKeys.contains(key)) {
          return;
        }
        if (cursor >= pendingIndices.length) return;
        final idx = pendingIndices[cursor++];
        final segUrl = urls[idx];
        final segFile = File(p.join(chunksDir.path, 'seg_$idx.bin'));
        final segTmp = File(p.join(chunksDir.path, 'seg_$idx.tmp'));
        try {
          final req = http.Request('GET', segUrl);
          if (headers.isNotEmpty) req.headers.addAll(headers);
          final segResp =
              await _http.send(req).timeout(const Duration(seconds: 15));
          if (segResp.statusCode < 200 || segResp.statusCode >= 300) {
            await segResp.stream.drain();
            throw HttpException(
              'HLS segment $idx failed (${segResp.statusCode})',
              uri: segUrl,
            );
          }
          final sink = segTmp.openWrite();
          var segBytes = 0;
          try {
            await for (final chunk in segResp.stream) {
              if (_canceledKeys.contains(key) || _pausedKeys.contains(key)) {
                await sink.close();
                if (await segTmp.exists()) await segTmp.delete();
                return;
              }
              sink.add(chunk);
              segBytes += chunk.length;
            }
          } finally {
            await sink.flush();
            await sink.close();
          }
          if (await segFile.exists()) await segFile.delete();
          await segTmp.rename(segFile.path);
          completedCount++;
          totalReceived += segBytes;
          await onProgress(totalReceived, completedCount / urls.length);
        } catch (e) {
          workerError ??= e;
          return;
        }
      }
    }

    final workerCount = pendingIndices.length < _hlsConcurrency
        ? pendingIndices.length
        : _hlsConcurrency;
    if (workerCount > 0) {
      await Future.wait(List.generate(workerCount, (_) => worker()));
    }

    if (_canceledKeys.contains(key)) {
      if (await chunksDir.exists()) await chunksDir.delete(recursive: true);
      if (await partFile.exists()) await partFile.delete();
      return false;
    }
    if (_pausedKeys.contains(key)) {
      return false;
    }
    if (workerError != null) throw workerError!;

    // Stitch segments in exact order into partFile.
    final outSink = partFile.openWrite();
    try {
      for (var i = 0; i < urls.length; i++) {
        final f = File(p.join(chunksDir.path, 'seg_$i.bin'));
        await outSink.addStream(f.openRead());
      }
    } finally {
      await outSink.flush();
      await outSink.close();
    }
    if (await chunksDir.exists()) await chunksDir.delete(recursive: true);
    return true;
  }

  /// Splits progressive HTTP downloads into `_rangeChunkCount` parallel
  /// resumable byte-range workers when the server advertises `Accept-Ranges`
  /// and file size >= `_minSplitBytes`, falling back to single-stream otherwise.
  Future<bool> _downloadDirectParallel({
    required String key,
    required StreamInfo info,
    required Directory chunksDir,
    required File partFile,
    required Future<void> Function(int bytes, int total, double progress)
        onProgress,
  }) async {
    final headers = info.headers ?? const <String, String>{};
    int totalBytes = 0;
    bool supportsRanges = false;

    try {
      final probe = http.Request('HEAD', info.url);
      if (headers.isNotEmpty) probe.headers.addAll(headers);
      final headResp =
          await _http.send(probe).timeout(const Duration(seconds: 8));
      await headResp.stream.drain();
      if (headResp.statusCode >= 200 && headResp.statusCode < 300) {
        totalBytes = headResp.contentLength ?? 0;
        supportsRanges =
            (headResp.headers['accept-ranges']?.toLowerCase() ?? '') == 'bytes';
      }
    } catch (_) {}

    if (!supportsRanges || totalBytes < _minSplitBytes) {
      return _downloadSingleStream(
        key: key,
        info: info,
        partFile: partFile,
        onProgress: onProgress,
      );
    }

    if (!await chunksDir.exists()) await chunksDir.create(recursive: true);
    final chunkSize = (totalBytes / _rangeChunkCount).ceil();
    final chunkReceived = List<int>.filled(_rangeChunkCount, 0);
    Object? workerError;

    // Pre-populate existing chunk lengths for instant resume.
    for (var i = 0; i < _rangeChunkCount; i++) {
      final f = File(p.join(chunksDir.path, 'chunk_$i.bin'));
      if (await f.exists()) {
        chunkReceived[i] = await f.length();
      }
    }
    final initialSum = chunkReceived.fold<int>(0, (a, b) => a + b);
    if (initialSum > 0) {
      await onProgress(initialSum, totalBytes, initialSum / totalBytes);
    }

    Future<void> fetchRange(int idx) async {
      final start = idx * chunkSize;
      if (start >= totalBytes) return;
      final end = ((idx + 1) * chunkSize - 1).clamp(start, totalBytes - 1);
      final expectedLen = end - start + 1;
      final chunkFile = File(p.join(chunksDir.path, 'chunk_$idx.bin'));
      final existing = chunkReceived[idx];
      if (existing >= expectedLen) return;

      final req = http.Request('GET', info.url);
      if (headers.isNotEmpty) req.headers.addAll(headers);
      req.headers['Range'] = 'bytes=${start + existing}-$end';

      try {
        final resp = await _http.send(req).timeout(const Duration(seconds: 20));
        if (resp.statusCode != 206 && resp.statusCode != 200) {
          await resp.stream.drain();
          throw HttpException('Chunk $idx failed (${resp.statusCode})');
        }
        final sink = chunkFile.openWrite(
          mode: existing > 0 && resp.statusCode == 206
              ? FileMode.append
              : FileMode.write,
        );
        if (resp.statusCode == 200) chunkReceived[idx] = 0;
        try {
          await for (final data in resp.stream) {
            if (_canceledKeys.contains(key) || _pausedKeys.contains(key)) {
              await sink.close();
              return;
            }
            sink.add(data);
            chunkReceived[idx] += data.length;
            final sum = chunkReceived.fold<int>(0, (a, b) => a + b);
            await onProgress(sum, totalBytes, sum / totalBytes);
          }
        } finally {
          await sink.flush();
          await sink.close();
        }
      } catch (e) {
        workerError ??= e;
      }
    }

    await Future.wait(List.generate(_rangeChunkCount, fetchRange));

    if (_canceledKeys.contains(key)) {
      if (await chunksDir.exists()) await chunksDir.delete(recursive: true);
      if (await partFile.exists()) await partFile.delete();
      return false;
    }
    if (_pausedKeys.contains(key)) {
      return false;
    }
    if (workerError != null) throw workerError!;

    final outSink = partFile.openWrite();
    try {
      for (var i = 0; i < _rangeChunkCount; i++) {
        final f = File(p.join(chunksDir.path, 'chunk_$i.bin'));
        if (await f.exists()) {
          await outSink.addStream(f.openRead());
        }
      }
    } finally {
      await outSink.flush();
      await outSink.close();
    }
    if (await chunksDir.exists()) await chunksDir.delete(recursive: true);
    return true;
  }

  Future<bool> _downloadSingleStream({
    required String key,
    required StreamInfo info,
    required File partFile,
    required Future<void> Function(int bytes, int total, double progress)
        onProgress,
  }) async {
    final request = http.Request('GET', info.url);
    if (info.headers != null) request.headers.addAll(info.headers!);

    final streamed = await _http.send(request);
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw HttpException('Download failed (${streamed.statusCode})');
    }

    final totalBytes = streamed.contentLength ?? 0;
    var received = 0;
    var windowStart = DateTime.now();
    var windowBytes = 0;
    final sink = partFile.openWrite();

    try {
      await for (final chunk in streamed.stream) {
        if (_canceledKeys.contains(key)) {
          await sink.close();
          if (await partFile.exists()) await partFile.delete();
          return false;
        }
        if (_pausedKeys.contains(key)) {
          await sink.close();
          return false;
        }
        sink.add(chunk);
        received += chunk.length;
        windowBytes += chunk.length;
        final now = DateTime.now();
        final elapsed = now.difference(windowStart);
        if (elapsed.inMilliseconds >= 500) {
          _networkMonitor.reportSample(bytes: windowBytes, elapsed: elapsed);
          windowStart = now;
          windowBytes = 0;
        }
        final progress =
            totalBytes > 0 ? (received / totalBytes).clamp(0.0, 1.0) : 0.0;
        await onProgress(received, totalBytes, progress);
      }
    } finally {
      await sink.flush();
      await sink.close();
    }
    return true;
  }

  String _mimeForContainer(String container) => switch (container.toLowerCase()) {
        'm4a' || 'mp4' || 'aac' => 'audio/mp4',
        'webm' => 'audio/webm',
        'opus' || 'ogg' => 'audio/ogg',
        'flac' => 'audio/flac',
        'wav' => 'audio/wav',
        _ => 'audio/mpeg',
      };

  void _emit({bool force = false}) {
    if (_controller.isClosed) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastEmitAt).inMilliseconds < 100) return;
    _lastEmitAt = now;
    _controller.add(items);
  }

  void dispose() {
    _tierSub?.cancel();
    _controller.close();
  }
}
