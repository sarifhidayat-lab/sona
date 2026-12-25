import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' as mk;

import '../core/crossfade_curve.dart';
import '../core/shuffle_order.dart';
import '../models/download_item.dart';
import '../models/stream_info.dart';
import '../models/track.dart';
import '../models/yt_engine_mode.dart';
import 'database_service.dart';
import 'download_manager.dart';
import 'dsp_service.dart';
import 'home_widget_service.dart';
import 'local_stream_proxy.dart';
import 'network_quality_monitor.dart';
import 'track_resolver.dart';

enum RepeatMode {
  off,
  all,
  one;

  static RepeatMode fromName(String? name) => RepeatMode.values.firstWhere(
        (m) => m.name == name,
        orElse: () => RepeatMode.off,
      );
}

class PlaybackSnapshot {
  const PlaybackSnapshot({
    this.currentTrack,
    this.queue = const [],
    this.currentIndex = -1,
    this.isPlaying = false,
    this.isBuffering = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.shuffle = false,
    this.repeatMode = RepeatMode.off,
    this.activeQualityLabel = '',
    this.volume = 1.0,
    this.isMuted = false,
    this.gaplessEnabled = true,
    this.crossfadeSeconds = 0,
    this.playbackSpeed = 1.0,
    this.sleepTimerRemaining,
    this.sleepTimerEndOfTrack = false,
    this.error,
  });

  final Track? currentTrack;
  final List<Track> queue;
  final int currentIndex;
  final bool isPlaying;
  final bool isBuffering;
  final Duration position;
  final Duration duration;
  final bool shuffle;
  final RepeatMode repeatMode;
  final String activeQualityLabel;
  final double volume;
  final bool isMuted;
  final bool gaplessEnabled;
  final int crossfadeSeconds;
  final double playbackSpeed;
  final Duration? sleepTimerRemaining;
  final bool sleepTimerEndOfTrack;
  final String? error;

  bool get hasSleepTimer =>
      sleepTimerRemaining != null || sleepTimerEndOfTrack;
}

/// Self-contained headless-safe audio handler powered by `media_kit` (`libmpv`
/// audio-only):
/// - Native playback for FLAC, WAV, ALAC, DSD (.dsf/.dff), MP3 & video audio
/// - Real-time `af` DSP chain (10/15/29-band EQ + dynaudnorm + alimiter)
/// - Gapless playback ON by default; lazy secondary player for equal-power
///   0-12s crossfade (disposed when crossfade is set back to 0)
/// - Fisher-Yates ShuffleOrder, Play Next, Queue Reordering, Session Restore
/// - Playback Speed (0.5x-2.0x) and Sleep Timer with gentle fade-out
/// - Explicit playback error reporting for manual source switching (no silent
///   auto-fallback)
class AppAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  AppAudioHandler({
    required this._db,
    required this._resolver,
    required this._networkMonitor,
    required this._downloadManager,
    required this._widgetService,
    required this._dsp,
  }) {
    _primary = _createAudioOnlyPlayer();
    _bindPrimaryStreams();
    unawaited(_loadPlaybackPrefs());
  }

  static const String _rootFavorites = 'folder:favorites';
  static const String _rootPlaylists = 'folder:playlists';
  static const String _rootDownloads = 'folder:downloads';
  static const String _rootRecent = 'folder:recent';

  final DatabaseService _db;
  final TrackResolver _resolver;
  final NetworkQualityMonitor _networkMonitor;
  final DownloadManager _downloadManager;
  final HomeWidgetService _widgetService;
  final LocalStreamProxy _streamProxy = LocalStreamProxy();
  static const MethodChannel _ytPlayerChannel =
      MethodChannel('com.local.sona/yt_extractor');
  final DspService _dsp;

  late mk.Player _primary;
  mk.Player? _secondary; // Lazily allocated ONLY when crossfadeSeconds > 0.

  final StreamController<PlaybackSnapshot> _snapshotController =
      StreamController<PlaybackSnapshot>.broadcast();
  final List<StreamSubscription<dynamic>> _primarySubs = [];
  StreamSubscription<String>? _afSub;
  StreamSubscription<NetworkTier>? _tierSub;

  Stream<PlaybackSnapshot> get snapshotStream => _snapshotController.stream;

  final List<Track> _queueTracks = [];
  final ShuffleOrder _shuffleOrder = ShuffleOrder();
  int _currentIndex = -1;
  bool _shuffle = false;
  RepeatMode _repeatMode = RepeatMode.off;
  StreamTiers? _currentTiers;
  QualityTier _currentTier = QualityTier.high;
  bool _playingOffline = false;
  YouTubeEngineMode _ytEngineMode = YouTubeEngineMode.auto;
  String? _ytFallbackAttemptedKey;

  YouTubeEngineMode get ytEngineMode => _ytEngineMode;

  Future<void> setYouTubeEngineMode(YouTubeEngineMode mode) async {
    _ytEngineMode = mode;
    await _db.setSetting(YouTubeEngineMode.settingKey, mode.storageValue);
    _emitSnapshot();
  }
  String _activeQualityLabel = '';
  String? _lastError;
  bool _isSwitching = false;
  bool _isCrossfading = false;
  bool _afUnsupported = Platform.isAndroid;
  bool _usingYtWebView = false;
  bool _ytEndedHandled = false;
  bool _hasLoadedCurrentInPlayer = false;
  Duration? _pendingRestorePosition;

  bool _isPlaying = false;
  bool _isBuffering = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _volume = 1.0;
  double _preMuteVolume = 1.0;
  bool _isMuted = false;
  bool _gaplessEnabled = true;
  int _crossfadeSeconds = 0;
  double _playbackSpeed = 1.0;

  // Sleep timer state
  Timer? _sleepTimer;
  Duration? _sleepTimerRemaining;
  bool _sleepTimerEndOfTrack = false;
  double? _sleepFadeBaseVolume;

  // Session save throttling
  DateTime _lastSessionSaveAt = DateTime.fromMillisecondsSinceEpoch(0);

  Track? get currentTrack =>
      (_currentIndex >= 0 && _currentIndex < _queueTracks.length)
          ? _queueTracks[_currentIndex]
          : null;

  PlaybackSnapshot get snapshot => PlaybackSnapshot(
        currentTrack: currentTrack,
        queue: List.unmodifiable(_queueTracks),
        currentIndex: _currentIndex,
        isPlaying: _isPlaying,
        isBuffering: _isBuffering,
        position: _position,
        duration: _duration > Duration.zero
            ? _duration
            : (currentTrack?.duration ?? Duration.zero),
        shuffle: _shuffle,
        repeatMode: _repeatMode,
        activeQualityLabel: _activeQualityLabel,
        volume: _isMuted ? 0.0 : _volume,
        isMuted: _isMuted,
        gaplessEnabled: _gaplessEnabled,
        crossfadeSeconds: _crossfadeSeconds,
        playbackSpeed: _playbackSpeed,
        sleepTimerRemaining: _sleepTimerRemaining,
        sleepTimerEndOfTrack: _sleepTimerEndOfTrack,
        error: _lastError,
      );

  mk.Player _createAudioOnlyPlayer() {
    final player = mk.Player(
      configuration: const mk.PlayerConfiguration(
        osc: false,
        title: 'Sona',
        bufferSize: 16 * 1024 * 1024,
        logLevel: mk.MPVLogLevel.error,
      ),
    );
    _applyAudioOnlyProps(player);
    unawaited(_applyAfChain(player, _dsp.state.afChain));
    unawaited(player.setRate(_playbackSpeed));
    return player;
  }

  void _applyAudioOnlyProps(mk.Player player) {
    final platform = player.platform;
    if (platform is mk.NativePlayer) {
      unawaited(platform.setProperty('vid', 'no'));
      unawaited(platform.setProperty('audio-buffer', '0.5'));
      unawaited(
        platform.setProperty('gapless-audio', _gaplessEnabled ? 'yes' : 'no'),
      );
    }
  }

  Future<void> _applyAfChain(mk.Player player, String afChain) async {
    final platform = player.platform;
    if (platform is mk.NativePlayer) {
      try {
        // media_kit_libs_audio on Android omits lavfi filters (dynaudnorm,
        // alimiter, equalizer); passing them causes mpv to abort playback with
        // "Audio filter initialized failed!".
        await platform.setProperty('af', _afUnsupported ? '' : afChain);
      } catch (_) {}
    }
  }

  Future<void> _loadPlaybackPrefs() async {
    final gapless = await _db.getSetting('gapless_enabled');
    _gaplessEnabled = gapless == null ? true : gapless == '1';
    final cf = await _db.getSetting('crossfade_sec');
    _crossfadeSeconds = int.tryParse(cf ?? '0')?.clamp(0, 12) ?? 0;
    final speed = await _db.getSetting('playback_speed');
    _playbackSpeed = (double.tryParse(speed ?? '1.0') ?? 1.0).clamp(0.5, 2.0);
    final engineRaw = await _db.getSetting(YouTubeEngineMode.settingKey);
    _ytEngineMode = YouTubeEngineMode.fromStorage(engineRaw);
    _applyAudioOnlyProps(_primary);
    await _primary.setRate(_playbackSpeed);
    await restoreSession();
    _emitSnapshot();
  }

  /// Restores the last persisted queue, track, and position paused so the
  /// user can resume immediately on launch.
  Future<void> restoreSession() async {
    if (_queueTracks.isNotEmpty) return;
    final saved = await _db.loadPlaybackSession();
    if (saved == null || saved.queue.isEmpty) return;

    _queueTracks
      ..clear()
      ..addAll(saved.queue);
    _currentIndex = saved.currentIndex.clamp(0, _queueTracks.length - 1);
    _shuffle = saved.shuffle;
    _repeatMode = RepeatMode.fromName(saved.repeatMode);
    _position = saved.position;
    _pendingRestorePosition = saved.position;
    _hasLoadedCurrentInPlayer = false;
    if (_shuffle) {
      _shuffleOrder.rebuild(_queueTracks.length, currentIndex: _currentIndex);
    }
    queue.add(_queueTracks.map(_trackToMediaItem).toList());
    _syncMediaItem();
    _emitSnapshot();
  }

  void _persistSession({bool force = false}) {
    final now = DateTime.now();
    if (!force && now.difference(_lastSessionSaveAt) < const Duration(seconds: 10)) {
      return;
    }
    _lastSessionSaveAt = now;
    unawaited(
      _db.savePlaybackSession(
        queue: List<Track>.from(_queueTracks),
        currentIndex: _currentIndex,
        position: _position,
        shuffle: _shuffle,
        repeatMode: _repeatMode.name,
      ),
    );
  }

  void _bindPrimaryStreams() {
    for (final s in _primarySubs) {
      unawaited(s.cancel());
    }
    _primarySubs.clear();

    _primarySubs.add(_primary.stream.playing.listen((playing) {
      _isPlaying = playing;
      if (!playing) _persistSession(force: true);
      _broadcastPlaybackState();
      _emitSnapshot();
      unawaited(_widgetService.update(
        track: currentTrack,
        isPlaying: playing,
        qualityLabel: _activeQualityLabel,
      ));
    }));

    _primarySubs.add(_primary.stream.buffering.listen((buffering) {
      _isBuffering = buffering;
      if (buffering && !_isSwitching && !_playingOffline) {
        _networkMonitor.reportStall();
      }
      _broadcastPlaybackState();
      _emitSnapshot();
    }));

    _primarySubs.add(_primary.stream.position.listen((pos) {
      _position = pos;
      _maybeStartCrossfade(pos);
      if (_isPlaying) _persistSession();
      _broadcastPlaybackState();
      _emitSnapshot();
    }));

    _primarySubs.add(_primary.stream.duration.listen((dur) {
      _duration = dur;
      _syncMediaItem();
      _emitSnapshot();
    }));

    _primarySubs.add(_primary.stream.completed.listen((completed) {
      if (completed && !_isCrossfading) {
        unawaited(_onTrackCompleted());
      }
    }));

    // Capture playback-time errors (e.g. YouTube HTTP 403) so the UI can offer
    // Retry or manual Switch Source instead of failing silently.
    _primarySubs.add(_primary.stream.error.listen((err) {
      final msg = err.trim();
      if (msg.isEmpty) return;
      debugPrint('[Sona/mpv ERROR] $msg');
      if (msg.contains('Audio filter') && !_afUnsupported) {
        _afUnsupported = true;
        unawaited(_applyAfChain(_primary, ''));
        if (_secondary != null) unawaited(_applyAfChain(_secondary!, ''));
        unawaited(_loadAndPlayCurrent(seekTo: _position));
        return;
      }
      final track = currentTrack;
      if (Platform.isAndroid &&
          track != null &&
          track.source == MusicSource.youtubeMusic &&
          !_playingOffline &&
          !_usingYtWebView &&
          _ytEngineMode == YouTubeEngineMode.auto &&
          _ytFallbackAttemptedKey != track.key) {
        _ytFallbackAttemptedKey = track.key;
        debugPrint(
          '[Sona/play] Direct YT stream failed mid-playback ($msg); '
          'falling back to WebView at ${_position.inSeconds}s',
        );
        unawaited(_startYtWebViewPlayback(track, seekTo: _position));
        return;
      }
      _lastError = msg;
      _isBuffering = false;
      _emitSnapshot();
    }));

    _primarySubs.add(_primary.stream.log.listen((log) {
      if (log.level == 'error' || log.level == 'fatal' || log.level == 'warn') {
        debugPrint('[Sona/mpv ${log.level}] ${log.prefix}: ${log.text}');
      }
    }));

    _afSub ??= _dsp.afChainStream.listen((af) {
      unawaited(_applyAfChain(_primary, af));
      if (_secondary != null) unawaited(_applyAfChain(_secondary!, af));
    });

    _tierSub ??= _networkMonitor.tierStream.listen((netTier) {
      unawaited(_handleNetworkTierChange(netTier));
    });

    unawaited(_widgetService.init(onAction: (action) {
      switch (action) {
        case 'play_pause':
          if (_isPlaying) {
            unawaited(pause());
          } else {
            unawaited(play());
          }
          break;
        case 'next':
          unawaited(skipToNext());
          break;
        case 'previous':
          unawaited(skipToPrevious());
          break;
      }
    }));

    if (Platform.isAndroid) {
      _ytPlayerChannel.setMethodCallHandler((call) async {
        if (call.method != 'onYtState' || !_usingYtWebView) return;
        final args = call.arguments as Map?;
        if (args == null) return;
        if (args['videoId'] != currentTrack?.id) return;

        final wasPlaying = _isPlaying;
        _isPlaying = args['playing'] == true;
        _isBuffering = args['buffering'] == true;
        final posMs = (args['positionMs'] as num?)?.toInt() ?? 0;
        final durMs = (args['durationMs'] as num?)?.toInt() ?? 0;
        _position = Duration(milliseconds: posMs);
        if (durMs > 0) _duration = Duration(milliseconds: durMs);
        if (_isPlaying) _lastError = null;
        _emitSnapshot();

        if (wasPlaying != _isPlaying) {
          unawaited(_widgetService.update(
            track: currentTrack,
            isPlaying: _isPlaying,
            qualityLabel: _activeQualityLabel,
          ));
        }

        if (args['ended'] == true && !_ytEndedHandled && !_isSwitching) {
          _ytEndedHandled = true;
          unawaited(_onTrackCompleted());
        }
      });
    }
  }

  // ---- Playback Settings ----

  Future<void> setGaplessEnabled(bool enabled) async {
    _gaplessEnabled = enabled;
    await _db.setSetting('gapless_enabled', enabled ? '1' : '0');
    _applyAudioOnlyProps(_primary);
    _emitSnapshot();
  }

  Future<void> setCrossfadeSeconds(int seconds) async {
    final clamped = seconds.clamp(0, 12);
    _crossfadeSeconds = clamped;
    await _db.setSetting('crossfade_sec', clamped.toString());
    if (clamped == 0 && _secondary != null) {
      final old = _secondary;
      _secondary = null;
      await old?.dispose();
    }
    _emitSnapshot();
  }

  Future<void> setPlaybackSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 2.0).toDouble();
    _playbackSpeed = clamped;
    await _db.setSetting('playback_speed', clamped.toStringAsFixed(2));
    await _primary.setRate(clamped);
    await _secondary?.setRate(clamped);
    if (_usingYtWebView) {
      unawaited(_ytPlayerChannel.invokeMethod('ytSetRate', {'rate': clamped}));
    }
    _emitSnapshot();
  }

  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0.0, 1.0);
    if (_volume > 0) _isMuted = false;
    final effective = _isMuted ? 0.0 : _volume;
    await _primary.setVolume(effective * 100.0);
    if (_usingYtWebView) {
      unawaited(
        _ytPlayerChannel.invokeMethod('ytSetVolume', {'volume': effective}),
      );
    }
    _emitSnapshot();
  }

  /// Instant one-tap mute/unmute restoring exact prior volume.
  Future<void> toggleMute() async {
    if (_isMuted) {
      _isMuted = false;
      _volume = _preMuteVolume > 0 ? _preMuteVolume : 1.0;
      await _primary.setVolume(_volume * 100.0);
      if (_usingYtWebView) {
        unawaited(
          _ytPlayerChannel.invokeMethod('ytSetVolume', {'volume': _volume}),
        );
      }
    } else {
      _preMuteVolume = _volume > 0 ? _volume : 1.0;
      _isMuted = true;
      await _primary.setVolume(0.0);
      if (_usingYtWebView) {
        unawaited(
          _ytPlayerChannel.invokeMethod('ytSetVolume', {'volume': 0.0}),
        );
      }
    }
    _emitSnapshot();
  }

  // ---- Sleep Timer ----

  void setSleepTimer(Duration? duration, {bool endOfTrack = false}) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _restoreSleepFadeVolumeIfNeeded();

    if (endOfTrack) {
      _sleepTimerEndOfTrack = true;
      _sleepTimerRemaining = null;
      _emitSnapshot();
      return;
    }

    _sleepTimerEndOfTrack = false;
    if (duration == null || duration <= Duration.zero) {
      _sleepTimerRemaining = null;
      _emitSnapshot();
      return;
    }

    _sleepTimerRemaining = duration;
    _sleepFadeBaseVolume = null;
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final rem = _sleepTimerRemaining;
      if (rem == null) {
        cancelSleepTimer();
        return;
      }
      final next = rem - const Duration(seconds: 1);
      if (next <= Duration.zero) {
        _sleepTimer?.cancel();
        _sleepTimer = null;
        _sleepTimerRemaining = null;
        unawaited(_finishSleepTimer());
        return;
      }
      _sleepTimerRemaining = next;

      // Gentle 10-second fade-out before pausing.
      if (next.inSeconds <= 10 && !_isMuted && _isPlaying) {
        _sleepFadeBaseVolume ??= _volume;
        final t = (10 - next.inSeconds) / 10.0;
        final gains = CrossfadeCurve.equalPower(t);
        unawaited(_primary.setVolume(_sleepFadeBaseVolume! * gains.outgoing * 100.0));
      }
      _emitSnapshot();
    });
    _emitSnapshot();
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepTimerRemaining = null;
    _sleepTimerEndOfTrack = false;
    _restoreSleepFadeVolumeIfNeeded();
    _emitSnapshot();
  }

  void _restoreSleepFadeVolumeIfNeeded() {
    if (_sleepFadeBaseVolume != null) {
      final base = _sleepFadeBaseVolume!;
      _sleepFadeBaseVolume = null;
      if (!_isMuted) {
        unawaited(_primary.setVolume(base * 100.0));
      }
    }
  }

  Future<void> _finishSleepTimer() async {
    await pause();
    _restoreSleepFadeVolumeIfNeeded();
    _emitSnapshot();
  }

  // ---- Queue Management ----

  Future<void> playTracks(
    List<Track> tracks, {
    int startIndex = 0,
    bool? shuffle,
  }) async {
    if (tracks.isEmpty) return;
    _queueTracks
      ..clear()
      ..addAll(tracks);
    if (shuffle != null) _shuffle = shuffle;
    _currentIndex = startIndex.clamp(0, _queueTracks.length - 1);
    if (_shuffle) {
      _shuffleOrder.rebuild(_queueTracks.length, currentIndex: _currentIndex);
    } else {
      _shuffleOrder.clear();
    }
    queue.add(_queueTracks.map(_trackToMediaItem).toList());
    _persistSession(force: true);
    await _loadAndPlayCurrent();
  }

  Future<void> enqueueTrack(Track track) async {
    _queueTracks.add(track);
    if (_shuffle) {
      _shuffleOrder.onInsert(_queueTracks.length - 1, playNext: false);
    }
    queue.add(_queueTracks.map(_trackToMediaItem).toList());
    if (_currentIndex == -1) {
      _currentIndex = 0;
      _persistSession(force: true);
      await _loadAndPlayCurrent();
    } else {
      _persistSession(force: true);
      _emitSnapshot();
    }
  }

  /// Inserts [track] immediately after the currently playing track.
  Future<void> playNext(Track track) async {
    if (_queueTracks.isEmpty || _currentIndex == -1) {
      await playTracks([track]);
      return;
    }
    final insertIndex = (_currentIndex + 1).clamp(0, _queueTracks.length);
    _queueTracks.insert(insertIndex, track);
    if (_shuffle) {
      _shuffleOrder.onInsert(insertIndex, playNext: true);
    }
    queue.add(_queueTracks.map(_trackToMediaItem).toList());
    _persistSession(force: true);
    _emitSnapshot();
  }

  /// Reorders the queue from [oldIndex] to [newIndex] (Flutter ReorderableListView
  /// semantics: if `newIndex > oldIndex`, `newIndex` is adjusted by `-1`).
  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _queueTracks.length) return;
    var target = newIndex;
    if (target > oldIndex) target--;
    target = target.clamp(0, _queueTracks.length - 1);
    if (oldIndex == target) return;

    final moved = _queueTracks.removeAt(oldIndex);
    _queueTracks.insert(target, moved);

    if (_currentIndex == oldIndex) {
      _currentIndex = target;
    } else if (oldIndex < _currentIndex && target >= _currentIndex) {
      _currentIndex--;
    } else if (oldIndex > _currentIndex && target <= _currentIndex) {
      _currentIndex++;
    }

    if (_shuffle) {
      _shuffleOrder.onMove(oldIndex, target);
    }
    queue.add(_queueTracks.map(_trackToMediaItem).toList());
    _persistSession(force: true);
    _emitSnapshot();
  }

  /// Manually swaps a track in the queue (e.g. YouTube Music <-> SoundCloud)
  /// without disturbing queue order.
  Future<void> replaceTrackAt(
    int index,
    Track replacement, {
    bool playIfCurrent = true,
  }) async {
    if (index < 0 || index >= _queueTracks.length) return;
    _queueTracks[index] = replacement;
    queue.add(_queueTracks.map(_trackToMediaItem).toList());
    _persistSession(force: true);
    if (index == _currentIndex && playIfCurrent) {
      await _loadAndPlayCurrent();
    } else {
      _emitSnapshot();
    }
  }

  Future<void> retryCurrent() => _loadAndPlayCurrent();

  Future<void> removeFromQueue(int index) async {
    if (index < 0 || index >= _queueTracks.length) return;
    _queueTracks.removeAt(index);
    if (_shuffle) {
      _shuffleOrder.onRemove(index);
    }
    queue.add(_queueTracks.map(_trackToMediaItem).toList());
    if (_queueTracks.isEmpty) {
      _currentIndex = -1;
      _persistSession(force: true);
      await stop();
      return;
    }
    if (index < _currentIndex) {
      _currentIndex--;
      _persistSession(force: true);
      _emitSnapshot();
    } else if (index == _currentIndex) {
      _currentIndex = _currentIndex.clamp(0, _queueTracks.length - 1);
      _persistSession(force: true);
      await _loadAndPlayCurrent();
    } else {
      _persistSession(force: true);
      _emitSnapshot();
    }
  }

  void clearQueue() {
    _queueTracks.clear();
    _shuffleOrder.clear();
    _currentIndex = -1;
    _hasLoadedCurrentInPlayer = false;
    queue.add(const []);
    _persistSession(force: true);
    unawaited(stop());
  }

  void toggleShuffle() {
    _shuffle = !_shuffle;
    if (_shuffle) {
      _shuffleOrder.rebuild(_queueTracks.length, currentIndex: _currentIndex);
    } else {
      _shuffleOrder.clear();
    }
    _persistSession(force: true);
    _emitSnapshot();
  }

  void cycleRepeatMode() {
    _repeatMode = switch (_repeatMode) {
      RepeatMode.off => RepeatMode.all,
      RepeatMode.all => RepeatMode.one,
      RepeatMode.one => RepeatMode.off,
    };
    _persistSession(force: true);
    _emitSnapshot();
  }

  int? _peekNextIndex({bool wrap = false}) {
    if (_queueTracks.isEmpty) return null;
    if (_shuffle) {
      if (_shuffleOrder.isEmpty) {
        _shuffleOrder.rebuild(_queueTracks.length, currentIndex: _currentIndex);
      }
      return _shuffleOrder.peekNext(wrap: wrap);
    }
    if (_currentIndex + 1 < _queueTracks.length) return _currentIndex + 1;
    if (wrap) return 0;
    return null;
  }

  int? _advanceIndex({bool wrap = false}) {
    if (_queueTracks.isEmpty) return null;
    if (_shuffle) {
      if (_shuffleOrder.isEmpty) {
        _shuffleOrder.rebuild(_queueTracks.length, currentIndex: _currentIndex);
      }
      return _shuffleOrder.moveNext(wrap: wrap);
    }
    if (_currentIndex + 1 < _queueTracks.length) return _currentIndex + 1;
    if (wrap) return 0;
    return null;
  }

  // ---- Crossfade ----

  void _maybeStartCrossfade(Duration pos) {
    if (_crossfadeSeconds <= 0 || _isCrossfading || !_isPlaying) return;
    if (_sleepTimerEndOfTrack || _repeatMode == RepeatMode.one) return;
    if (_duration <= Duration(seconds: _crossfadeSeconds + 2)) return;
    final nextIdx = _peekNextIndex(wrap: _repeatMode == RepeatMode.all);
    if (nextIdx == null) return;
    final remaining = _duration - pos;
    if (remaining <= Duration(seconds: _crossfadeSeconds) &&
        remaining > const Duration(milliseconds: 500)) {
      unawaited(_performCrossfade());
    }
  }

  Future<void> _performCrossfade() async {
    _isCrossfading = true;
    final nextIndex = _advanceIndex(wrap: _repeatMode == RepeatMode.all);
    if (nextIndex == null) {
      _isCrossfading = false;
      return;
    }
    final nextTrack = _queueTracks[nextIndex];
    try {
      final media = await _resolveMediaForTrack(nextTrack);
      if (media == null) {
        _isCrossfading = false;
        return;
      }

      _secondary ??= _createAudioOnlyPlayer();
      final incoming = _secondary!;
      final outgoing = _primary;
      await incoming.setRate(_playbackSpeed);
      await incoming.setVolume(0);
      await incoming.open(media.media, play: true);

      const steps = 20;
      final stepDelay = Duration(
        milliseconds: ((_crossfadeSeconds * 1000) / steps).round(),
      );
      final targetVol = _isMuted ? 0.0 : _volume * 100.0;

      for (var i = 1; i <= steps; i++) {
        await Future<void>.delayed(stepDelay);
        final gains = CrossfadeCurve.equalPower(i / steps);
        await outgoing.setVolume(targetVol * gains.outgoing);
        await incoming.setVolume(targetVol * gains.incoming);
      }

      await outgoing.stop();
      // Swap active roles cleanly.
      _primary = incoming;
      _secondary = outgoing;
      _currentIndex = nextIndex;
      _activeQualityLabel = media.label;
      _playingOffline = media.isOffline;
      _currentTiers = media.tiers;
      _hasLoadedCurrentInPlayer = true;
      _bindPrimaryStreams();
      _syncMediaItem();
      _persistSession(force: true);
      unawaited(_db.recordHistory(nextTrack));
    } catch (_) {
      // Fall back to normal completion transition.
    } finally {
      _isCrossfading = false;
      _emitSnapshot();
    }
  }

  Future<({mk.Media media, String label, bool isOffline, StreamTiers? tiers})?>
      _resolveMediaForTrack(Track track) async {
    // Local file directly (FLAC / WAV / ALAC / DSD / MP3 / video audio)
    if (track.source == MusicSource.local) {
      final uri = Uri.parse(track.sourceUrl);
      final path = uri.isScheme('file') ? uri.toFilePath() : track.sourceUrl;
      final ext = path.contains('.') ? path.split('.').last.toUpperCase() : 'FILE';
      return (
        media: mk.Media(path),
        label: 'Local • $ext',
        isOffline: true,
        tiers: null,
      );
    }

    // Offline downloaded copy
    final dl = await _db.getDownload(track.key);
    if (dl != null && dl.status == DownloadStatus.completed) {
      final path = _offlinePath(dl);
      if (path != null) {
        return (
          media: mk.Media(path),
          label: 'Offline • ${dl.format.toUpperCase()}',
          isOffline: true,
          tiers: null,
        );
      }
    }

    // Online stream resolution
    final tiers = await _resolver.resolveStreamTiers(track);
    final tier = _networkMonitor.currentTier == NetworkTier.slow
        ? QualityTier.low
        : QualityTier.high;
    final info = tiers.forTier(tier);
    final label = tier == QualityTier.low && tiers.hasMultipleTiers
        ? 'Adaptive Low • ${info.label}'
        : info.label;
    final media = await _buildMediaForStream(info);
    return (
      media: media,
      label: label,
      isOffline: false,
      tiers: tiers,
    );
  }

  Future<mk.Media> _buildMediaForStream(StreamInfo info) async {
    if (info.isHls) {
      final proxied = await _streamProxy.registerHls(
        playlistUrl: info.url,
        headers: info.headers ?? const {},
        container: info.container,
      );
      return mk.Media(proxied.toString());
    }
    return mk.Media(info.url.toString(), httpHeaders: info.headers);
  }

  Future<void> _startYtWebViewPlayback(Track track, {Duration? seekTo}) async {
    await _primary.pause();
    _usingYtWebView = true;
    _ytEndedHandled = false;
    _playingOffline = false;
    _currentTiers = null;
    _lastError = null;
    _isBuffering = true;
    _position = seekTo ?? Duration.zero;
    _duration = track.duration;
    _activeQualityLabel = 'YT Audio • WebView';
    _emitSnapshot();

    await _ytPlayerChannel.invokeMethod('ytLoad', {
      'videoId': track.id,
      'play': true,
      'volume': _isMuted ? 0.0 : _volume,
      'rate': _playbackSpeed,
    });
    if (seekTo != null && seekTo > Duration.zero) {
      await _ytPlayerChannel.invokeMethod(
        'ytSeek',
        {'positionMs': seekTo.inMilliseconds},
      );
    }
    _persistSession(force: true);
    unawaited(_db.recordHistory(track));
  }

  Future<void> _loadAndPlayCurrent({Duration? seekTo}) async {
    final track = currentTrack;
    if (track == null) return;

    _lastError = null;
    _isSwitching = true;
    _hasLoadedCurrentInPlayer = true;
    _pendingRestorePosition = null;
    _ytFallbackAttemptedKey = null;
    _networkMonitor.notifySeekOrSwitch();
    _downloadManager.setCurrentlyPlayingTrack(track.key);
    _syncMediaItem();
    _emitSnapshot();

    var hasOffline = false;
    if (Platform.isAndroid && track.source == MusicSource.youtubeMusic) {
      final dl = await _db.getDownload(track.key);
      hasOffline = dl != null &&
          dl.status == DownloadStatus.completed &&
          _offlinePath(dl) != null;
    }

    try {
      // If user explicitly forced WebView on Android for online YT Music:
      if (Platform.isAndroid &&
          track.source == MusicSource.youtubeMusic &&
          !hasOffline &&
          _ytEngineMode == YouTubeEngineMode.webView) {
        await _startYtWebViewPlayback(track, seekTo: seekTo);
        return;
      }

      if (_usingYtWebView) {
        _usingYtWebView = false;
        unawaited(_ytPlayerChannel.invokeMethod('ytStop'));
      }

      final resolved = await _resolveMediaForTrack(track);
      if (resolved == null) {
        throw StateError('Unable to resolve ${track.title}');
      }
      _playingOffline = resolved.isOffline;
      _currentTiers = resolved.tiers;
      _currentTier = _networkMonitor.currentTier == NetworkTier.slow
          ? QualityTier.low
          : QualityTier.high;
      _activeQualityLabel = resolved.label;
      debugPrint('[Sona/play] Opening ${track.source.name} (${track.id}): ${resolved.label}');
      await _primary.setVolume(_isMuted ? 0.0 : _volume * 100.0);
      await _primary.setRate(_playbackSpeed);
      await _primary.open(resolved.media, play: true);
      if (seekTo != null && seekTo > Duration.zero) {
        await _primary.seek(seekTo);
      }
      _persistSession(force: true);
      unawaited(_db.recordHistory(track));
    } catch (e, st) {
      // On Android in Auto mode, seamlessly fall back to the WebView YouTube
      // engine if Direct InnerTube + PO Token fails (403 / SABR-only / timeout).
      if (Platform.isAndroid &&
          track.source == MusicSource.youtubeMusic &&
          !hasOffline &&
          _ytEngineMode == YouTubeEngineMode.auto &&
          _ytFallbackAttemptedKey != track.key) {
        _ytFallbackAttemptedKey = track.key;
        debugPrint(
          '[Sona/play] Direct YT failed ($e); falling back to WebView engine',
        );
        try {
          await _startYtWebViewPlayback(track, seekTo: seekTo);
          return;
        } catch (wvErr) {
          _lastError = wvErr.toString();
          _activeQualityLabel = 'Unavailable';
        }
      } else {
        // No automatic SoundCloud fallback: surface the error cleanly so the
        // user can tap Retry or manually Switch Source.
        debugPrint('[Sona/play ERROR] ${track.source.name} (${track.id}): $e\n$st');
        _lastError = e.toString();
        _activeQualityLabel = 'Unavailable';
      }
    } finally {
      _isSwitching = false;
      _emitSnapshot();
      unawaited(_widgetService.update(
        track: currentTrack,
        isPlaying: _isPlaying,
        qualityLabel: _activeQualityLabel,
      ));
    }
  }

  String? _offlinePath(DownloadItem dl) {
    if (Platform.isAndroid && dl.mediaUri != null && dl.mediaUri!.isNotEmpty) {
      return dl.mediaUri;
    }
    if (dl.filePath != null && dl.filePath!.isNotEmpty) {
      if (File(dl.filePath!).existsSync()) return dl.filePath;
    }
    return null;
  }

  Future<void> _handleNetworkTierChange(NetworkTier netTier) async {
    if (_playingOffline || _isSwitching || _isCrossfading) return;
    final tiers = _currentTiers;
    if (tiers == null || !tiers.hasMultipleTiers) return;

    final desired =
        netTier == NetworkTier.slow ? QualityTier.low : QualityTier.high;
    if (desired == _currentTier) return;

    final info = tiers.forTier(desired);
    final pos = _position;
    final wasPlaying = _isPlaying;

    _isSwitching = true;
    _networkMonitor.notifySeekOrSwitch();
    try {
      final media = await _buildMediaForStream(info);
      await _primary.open(
        media,
        play: wasPlaying,
      );
      await _primary.seek(pos);
      await _primary.setRate(_playbackSpeed);
      _currentTier = desired;
      _activeQualityLabel = desired == QualityTier.low
          ? 'Adaptive Low • ${info.label}'
          : info.label;
    } catch (_) {
    } finally {
      _isSwitching = false;
      _emitSnapshot();
    }
  }

  Future<void> _onTrackCompleted() async {
    if (_sleepTimerEndOfTrack) {
      _sleepTimerEndOfTrack = false;
      await pause();
      _emitSnapshot();
      return;
    }
    if (_repeatMode == RepeatMode.one) {
      await seek(Duration.zero);
      await play();
      return;
    }
    final next = _advanceIndex(wrap: _repeatMode == RepeatMode.all);
    if (next != null) {
      _currentIndex = next;
      await _loadAndPlayCurrent();
    }
  }

  // ---- BaseAudioHandler controls ----

  @override
  Future<void> play() async {
    if (!_hasLoadedCurrentInPlayer && currentTrack != null) {
      await _loadAndPlayCurrent(seekTo: _pendingRestorePosition);
      return;
    }
    if (_usingYtWebView) {
      await _ytPlayerChannel.invokeMethod('ytPlay');
      return;
    }
    await _primary.play();
  }

  @override
  Future<void> pause() async {
    _persistSession(force: true);
    if (_usingYtWebView) {
      await _ytPlayerChannel.invokeMethod('ytPause');
      _isPlaying = false;
      _emitSnapshot();
      return;
    }
    await _primary.pause();
  }

  @override
  Future<void> stop() async {
    if (_usingYtWebView) {
      _usingYtWebView = false;
      unawaited(_ytPlayerChannel.invokeMethod('ytStop'));
    }
    await _primary.stop();
    await _secondary?.stop();
    _downloadManager.setCurrentlyPlayingTrack(null);
    _emitSnapshot();
  }

  @override
  Future<void> seek(Duration position) async {
    _networkMonitor.notifySeekOrSwitch();
    _position = position;
    if (!_hasLoadedCurrentInPlayer && currentTrack != null) {
      _pendingRestorePosition = position;
      _emitSnapshot();
      return;
    }
    if (_usingYtWebView) {
      await _ytPlayerChannel.invokeMethod(
        'ytSeek',
        {'positionMs': position.inMilliseconds},
      );
      _emitSnapshot();
      return;
    }
    await _primary.seek(position);
  }

  @override
  Future<void> skipToNext() async {
    if (_queueTracks.isEmpty) return;
    final next = _advanceIndex(wrap: true);
    if (next == null) return;
    _currentIndex = next;
    await _loadAndPlayCurrent();
  }

  @override
  Future<void> skipToPrevious() async {
    if (_position > const Duration(seconds: 3)) {
      await seek(Duration.zero);
      return;
    }
    if (_queueTracks.isEmpty) return;
    if (_shuffle) {
      final prev = _shuffleOrder.movePrevious(wrap: true);
      if (prev != null) {
        _currentIndex = prev;
        await _loadAndPlayCurrent();
      }
      return;
    }
    _currentIndex =
        (_currentIndex - 1 + _queueTracks.length) % _queueTracks.length;
    await _loadAndPlayCurrent();
  }

  // ---- Android Auto MediaBrowserService ----

  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async {
    if (parentMediaId == AudioService.browsableRootId) {
      return const [
        MediaItem(id: _rootFavorites, title: 'Favorites', playable: false),
        MediaItem(id: _rootPlaylists, title: 'Playlists', playable: false),
        MediaItem(id: _rootDownloads, title: 'Downloads', playable: false),
        MediaItem(id: _rootRecent, title: 'Recent', playable: false),
      ];
    }
    if (parentMediaId == _rootFavorites) {
      return (await _db.getFavorites()).map(_trackToMediaItem).toList();
    }
    if (parentMediaId == _rootDownloads) {
      final dls = await _db.getAllDownloads();
      return dls
          .where((d) => d.status == DownloadStatus.completed)
          .map((d) => _trackToMediaItem(d.track))
          .toList();
    }
    if (parentMediaId == _rootRecent) {
      return (await _db.getHistory()).map(_trackToMediaItem).toList();
    }
    if (parentMediaId == _rootPlaylists) {
      final pls = await _db.getPlaylists();
      return pls
          .map((pl) => MediaItem(
                id: 'playlist:${pl.id}',
                title: pl.name,
                playable: false,
              ))
          .toList();
    }
    if (parentMediaId.startsWith('playlist:')) {
      final id = parentMediaId.substring('playlist:'.length);
      return (await _db.getPlaylistTracks(id)).map(_trackToMediaItem).toList();
    }
    return const [];
  }

  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    final all = [
      ...await _db.getFavorites(),
      ...(await _db.getAllDownloads())
          .where((d) => d.status == DownloadStatus.completed)
          .map((d) => d.track),
      ...await _db.getHistory(),
    ];
    final idx = all.indexWhere((t) => t.key == mediaId);
    if (idx != -1) {
      await playTracks([all[idx]]);
    }
  }

  @override
  Future<List<MediaItem>> search(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    final bundle = await _resolver.search(query, limit: 12);
    return bundle.tracks.map(_trackToMediaItem).toList();
  }

  @override
  Future<void> playFromSearch(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    final bundle = await _resolver.search(query, limit: 10);
    if (bundle.tracks.isNotEmpty) {
      await playTracks(bundle.tracks);
    }
  }

  MediaItem _trackToMediaItem(Track t) => MediaItem(
        id: t.key,
        title: t.title,
        artist: t.artist,
        album: t.album ?? t.source.label,
        duration: t.duration > Duration.zero ? t.duration : null,
        artUri: t.artworkUrl != null && t.artworkUrl!.isNotEmpty
            ? Uri.tryParse(t.artworkUrl!)
            : null,
      );

  void _syncMediaItem() {
    final t = currentTrack;
    if (t == null) return;
    mediaItem.add(
      _trackToMediaItem(t).copyWith(
        duration: _duration > Duration.zero
            ? _duration
            : (t.duration > Duration.zero ? t.duration : null),
      ),
    );
  }

  void _broadcastPlaybackState() {
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          _isPlaying ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.stop,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: _isBuffering
            ? AudioProcessingState.buffering
            : (_isPlaying
                ? AudioProcessingState.ready
                : AudioProcessingState.idle),
        playing: _isPlaying,
        updatePosition: _position,
      ),
    );
  }

  void _emitSnapshot() {
    if (!_snapshotController.isClosed) _snapshotController.add(snapshot);
  }

  Future<void> dispose() async {
    _sleepTimer?.cancel();
    for (final s in _primarySubs) {
      await s.cancel();
    }
    await _afSub?.cancel();
    await _tierSub?.cancel();
    await _snapshotController.close();
    if (_usingYtWebView) {
      _usingYtWebView = false;
      unawaited(_ytPlayerChannel.invokeMethod('ytStop'));
    }
    await _primary.dispose();
    await _secondary?.dispose();
    await _streamProxy.dispose();
  }
}
