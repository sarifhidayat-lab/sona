import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/filename_sanitizer.dart';
import '../models/download_item.dart';
import '../models/stream_info.dart';
import '../models/track.dart';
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
    final item = _items[trackKey];
    if (item == null) return;
    final updated = item.copyWith(status: DownloadStatus.paused);
    _items[trackKey] = updated;
    await _db.upsertDownload(updated);
    _emit(force: true);
  }

  Future<void> resume(String trackKey) async {
    _pausedKeys.remove(trackKey);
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
    final item = _items.remove(trackKey);
    if (item != null && item.filePath != null) {
      final f = File('${item.filePath}.part');
      if (await f.exists()) await f.delete();
    }
    await _db.deleteDownload(trackKey);
    _emit(force: true);
  }

  Future<void> delete(String trackKey) async {
    _canceledKeys.add(trackKey);
    final item = _items.remove(trackKey);
    if (item != null) {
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
              !_pausedKeys.contains(i.trackId))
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

    try {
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

      final request = http.Request('GET', info.url);
      if (info.headers != null) request.headers.addAll(info.headers!);

      final streamed = await _http.send(request);
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        throw HttpException('Download failed (${streamed.statusCode})');
      }

      final totalBytes = streamed.contentLength ?? 0;
      var received = 0;
      final sink = partFile.openWrite();
      var lastDbWrite = DateTime.now();
      var windowStart = DateTime.now();
      var windowBytes = 0;

      try {
        await for (final chunk in streamed.stream) {
          if (_canceledKeys.contains(key)) {
            await sink.close();
            if (await partFile.exists()) await partFile.delete();
            return;
          }
          if (_pausedKeys.contains(key)) {
            await sink.close();
            return;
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

          final progress = totalBytes > 0
              ? (received / totalBytes).clamp(0.0, 1.0)
              : 0.0;
          current = current.copyWith(
            bytesReceived: received,
            totalBytes: totalBytes,
            progress: progress,
            format: info.container,
            bitrate: info.bitrate,
          );
          _items[key] = current;
          _emit();

          // Throttle SQLite writes to at most once every 2 seconds.
          if (now.difference(lastDbWrite) >= const Duration(seconds: 2)) {
            lastDbWrite = now;
            await _db.upsertDownload(current);
          }
        }
      } finally {
        await sink.flush();
        await sink.close();
      }

      // Defer swap if upgrading a file currently playing.
      while (_currentlyPlayingTrackKey == key) {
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
      current = current.copyWith(
        status: DownloadStatus.failed,
        error: e.toString(),
      );
      _items[key] = current;
      await _db.upsertDownload(current);
      _emit(force: true);
    } finally {
      _activeKeys.remove(key);
      _pumpQueue();
    }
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
