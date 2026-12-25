import 'package:audio_output_picker/audio_output_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/appearance_config.dart';
import '../models/download_item.dart';
import '../models/lyrics.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import '../providers/local_media_provider.dart';
import '../services/app_audio_handler.dart';
import '../services/audio_output_service.dart';
import '../services/backup_service.dart';
import '../services/database_service.dart';
import '../services/download_manager.dart';
import '../services/dsp_service.dart';
import '../services/lyrics_service.dart';
import '../services/network_quality_monitor.dart';
import '../services/track_resolver.dart';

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

final _dbChangesProvider = StreamProvider<void>((ref) async* {
  yield null;
  yield* ref.watch(databaseServiceProvider).changes;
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
