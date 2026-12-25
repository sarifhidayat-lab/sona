import 'package:audio_output_picker/audio_output_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/appearance_config.dart';
import '../models/download_item.dart';
import '../models/lyrics.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import '../models/visualizer_style.dart';
import '../providers/local_media_provider.dart';
import '../services/app_audio_handler.dart';
import '../services/audio_output_service.dart';
import '../services/backup_service.dart';
import '../services/database_service.dart';
import '../services/download_manager.dart';
import '../services/dsp_service.dart';
import '../services/lyrics_service.dart';
import '../services/network_quality_monitor.dart';
import '../services/recommendation_service.dart';
import '../services/track_resolver.dart';
import '../services/visualizer_service.dart';

final databaseServiceProvider = Provider<DatabaseService>(
  (ref) => DatabaseService.instance,
);

final networkMonitorProvider = Provider<NetworkQualityMonitor>(
  (ref) => throw UnimplementedError('Override in main()'),
);

final trackResolverProvider = Provider<TrackResolver>(
  (ref) => throw UnimplementedError('Override in main()'),
);

final downloadManagerProvider = Provider<DownloadManager>(
  (ref) => throw UnimplementedError('Override in main()'),
);

final dspServiceProvider = Provider<DspService>(
  (ref) => throw UnimplementedError('Override in main()'),
);

final audioOutputServiceProvider = Provider<AudioOutputService>(
  (ref) => throw UnimplementedError('Override in main()'),
);

final audioHandlerProvider = Provider<AppAudioHandler>(
  (ref) => throw UnimplementedError('Override in main()'),
);

final localMediaProvider = Provider<LocalMediaProvider>(
  (ref) => LocalMediaProvider(),
);

final backupServiceProvider = Provider<BackupService>(
  (ref) => BackupService(ref.watch(databaseServiceProvider)),
);

final lyricsServiceProvider = Provider<LyricsService>(
  (ref) => LyricsService(ref.watch(databaseServiceProvider)),
);

final trackLyricsProvider =
    FutureProvider.family<TrackLyrics?, Track>((ref, track) async {
  return ref.watch(lyricsServiceProvider).getLyrics(track);
});

final playbackSnapshotProvider = StreamProvider<PlaybackSnapshot>((ref) async* {
  final handler = ref.watch(audioHandlerProvider);
  yield handler.snapshot;
  yield* handler.snapshotStream;
});

final downloadsProvider = StreamProvider<List<DownloadItem>>((ref) async* {
  final dm = ref.watch(downloadManagerProvider);
  yield dm.items;
  yield* dm.stream;
});

final dspStateProvider = StreamProvider<DspState>((ref) async* {
  final dsp = ref.watch(dspServiceProvider);
  yield dsp.state;
  yield* dsp.stateStream;
});

final outputDeviceProvider = StreamProvider<AudioOutputDevice?>((ref) async* {
  final svc = ref.watch(audioOutputServiceProvider);
  yield svc.currentDevice;
  yield* svc.currentDeviceStream;
});

final _dbChangesProvider = StreamProvider<int>((ref) async* {
  var seq = 0;
  yield seq;
  await for (final _ in ref.watch(databaseServiceProvider).changes) {
    yield ++seq;
  }
});

final favoritesProvider = FutureProvider<List<Track>>((ref) async {
  ref.watch(_dbChangesProvider);
  return ref.watch(databaseServiceProvider).getFavorites();
});

final favoriteKeysProvider = Provider<Set<String>>((ref) {
  final favs = ref.watch(favoritesProvider).value ?? const [];
  return favs.map((t) => t.key).toSet();
});

final playlistsProvider = FutureProvider<List<UserPlaylist>>((ref) async {
  ref.watch(_dbChangesProvider);
  return ref.watch(databaseServiceProvider).getPlaylists();
});

final playlistTracksProvider =
    FutureProvider.family<List<Track>, String>((ref, playlistId) async {
  ref.watch(_dbChangesProvider);
  return ref.watch(databaseServiceProvider).getPlaylistTracks(playlistId);
});

final historyProvider = FutureProvider<List<Track>>((ref) async {
  ref.watch(_dbChangesProvider);
  return ref.watch(databaseServiceProvider).getHistory();
});

final searchHistoryProvider = FutureProvider<List<String>>((ref) async {
  ref.watch(_dbChangesProvider);
  return ref.watch(databaseServiceProvider).getSearchHistory();
});

final recommendationServiceProvider = Provider<RecommendationService>(
  (ref) => RecommendationService(ref.watch(trackResolverProvider).youtube),
);

class _RecommendationRefreshNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final recommendationRefreshTickProvider =
    NotifierProvider<_RecommendationRefreshNotifier, int>(
  _RecommendationRefreshNotifier.new,
);

final recommendationsProvider = FutureProvider<RecommendationBundle>((ref) async {
  final history = await ref.watch(historyProvider.future);
  final favorites = await ref.watch(favoritesProvider.future);
  final tick = ref.watch(recommendationRefreshTickProvider);
  final svc = ref.watch(recommendationServiceProvider);
  return svc.getRecommendations(
    history: history,
    favorites: favorites,
    forceRefresh: tick > 0,
  );
});

final networkTierProvider = StreamProvider<NetworkTier>((ref) async* {
  final monitor = ref.watch(networkMonitorProvider);
  yield monitor.currentTier;
  yield* monitor.tierStream;
});

// Appearance (Theme Mode + AMOLED + F1 Livery Accent + Background)
class AppearanceNotifier extends Notifier<AppearanceConfig> {
  @override
  AppearanceConfig build() {
    Future.microtask(_load);
    return const AppearanceConfig();
  }

  Future<void> reload() => _load();

  Future<void> _load() async {
    final db = ref.read(databaseServiceProvider);
    final mode = await db.getSetting('theme_mode');
    final accent = await db.getSetting('accent_hex');
    final bg = await db.getSetting('bg_mode');
    final path = await db.getSetting('bg_image_path');
    final blur = await db.getSetting('bg_blur_sigma');
    final dim = await db.getSetting('bg_dim_opacity');

    state = AppearanceConfig(
      themeMode: SonaThemeMode.fromName(mode),
      accentHex: int.tryParse(accent ?? '') ?? 0xFFE10600,
      backgroundMode: SonaBackgroundMode.fromName(bg),
      customImagePath: path,
      blurSigma: double.tryParse(blur ?? '') ?? 36,
      dimOpacity: double.tryParse(dim ?? '') ?? 0.62,
    );
  }

  Future<void> update(AppearanceConfig next) async {
    state = next;
    final db = ref.read(databaseServiceProvider);
    await db.setSetting('theme_mode', next.themeMode.name);
    await db.setSetting('accent_hex', next.accentHex.toString());
    await db.setSetting('bg_mode', next.backgroundMode.name);
    await db.setSetting('bg_image_path', next.customImagePath ?? '');
    await db.setSetting('bg_blur_sigma', next.blurSigma.toStringAsFixed(1));
    await db.setSetting('bg_dim_opacity', next.dimOpacity.toStringAsFixed(2));
  }
}

final appearanceProvider =
    NotifierProvider<AppearanceNotifier, AppearanceConfig>(
  AppearanceNotifier.new,
);

final visualizerServiceProvider = Provider<VisualizerService>(
  (ref) => VisualizerService(),
);

class VisualizerStyleNotifier extends Notifier<VisualizerStyle> {
  @override
  VisualizerStyle build() {
    Future.microtask(_load);
    return VisualizerStyle.bars;
  }

  Future<void> _load() async {
    final raw = await ref
        .read(databaseServiceProvider)
        .getSetting(VisualizerStyle.styleSettingKey);
    state = VisualizerStyle.fromStorage(raw);
  }

  Future<void> setStyle(VisualizerStyle next) async {
    state = next;
    await ref
        .read(databaseServiceProvider)
        .setSetting(VisualizerStyle.styleSettingKey, next.storageValue);
  }

  Future<void> cycleActive() => setStyle(state.nextActive());
}

final visualizerStyleProvider =
    NotifierProvider<VisualizerStyleNotifier, VisualizerStyle>(
  VisualizerStyleNotifier.new,
);

class VisualizerRealFftNotifier extends Notifier<bool> {
  @override
  bool build() {
    Future.microtask(_load);
    return false;
  }

  Future<void> _load() async {
    final db = ref.read(databaseServiceProvider);
    final svc = ref.read(visualizerServiceProvider);
    final raw = await db.getSetting(VisualizerStyle.realFftSettingKey);
    if (raw == '1' && await svc.hasPermission()) {
      await svc.setEnabled(true);
      state = true;
    } else {
      state = false;
    }
  }

  /// Requests `RECORD_AUDIO` only when enabling. Returns `true` if active.
  Future<bool> setEnabled(bool enable) async {
    final db = ref.read(databaseServiceProvider);
    final svc = ref.read(visualizerServiceProvider);
    if (!enable) {
      await svc.setEnabled(false);
      await db.setSetting(VisualizerStyle.realFftSettingKey, '0');
      state = false;
      return false;
    }
    var granted = await svc.hasPermission();
    if (!granted) {
      granted = await svc.requestPermission();
    }
    if (!granted) {
      await db.setSetting(VisualizerStyle.realFftSettingKey, '0');
      state = false;
      return false;
    }
    final started = await svc.setEnabled(true);
    await db.setSetting(
      VisualizerStyle.realFftSettingKey,
      started ? '1' : '0',
    );
    state = started;
    return started;
  }
}

final visualizerRealFftProvider =
    NotifierProvider<VisualizerRealFftNotifier, bool>(
  VisualizerRealFftNotifier.new,
);
