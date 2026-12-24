import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import 'services/app_audio_handler.dart';
import 'services/audio_output_service.dart';
import 'services/carplay_bridge.dart';
import 'services/database_service.dart';
import 'services/download_manager.dart';
import 'services/dsp_service.dart';
import 'services/home_widget_service.dart';
import 'services/network_quality_monitor.dart';
import 'services/track_resolver.dart';
import 'state/providers.dart';
import 'ui/screens/home_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  final db = DatabaseService.instance;
  final networkMonitor = NetworkQualityMonitor();
  final resolver = TrackResolver();
  final dsp = DspService(db);
  final audioOutput = AudioOutputService(dsp);
  final downloadManager = DownloadManager(
    db: db,
    resolver: resolver,
    networkMonitor: networkMonitor,
  );
  final widgetService = HomeWidgetService();

  await dsp.init();

  final audioHandler = await AudioService.init<AppAudioHandler>(
    builder: () => AppAudioHandler(
      db: db,
      resolver: resolver,
      networkMonitor: networkMonitor,
      downloadManager: downloadManager,
      widgetService: widgetService,
      dsp: dsp,
    ),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.local.sona.audio',
      androidNotificationChannelName: 'Sona Playback',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
    ),
  );

  unawaited(downloadManager.init());
  unawaited(audioOutput.init());
  unawaited(resolver.googleDrive.tryRestoreSession());

  final carPlay = CarPlayBridge(db: db, audioHandler: audioHandler);
  carPlay.init();

  runApp(
    ProviderScope(
      overrides: [
        databaseServiceProvider.overrideWithValue(db),
        networkMonitorProvider.overrideWithValue(networkMonitor),
        trackResolverProvider.overrideWithValue(resolver),
        downloadManagerProvider.overrideWithValue(downloadManager),
        dspServiceProvider.overrideWithValue(dsp),
        audioOutputServiceProvider.overrideWithValue(audioOutput),
        audioHandlerProvider.overrideWithValue(audioHandler),
      ],
      child: const SonaApp(),
    ),
  );
}

class SonaApp extends ConsumerWidget {
  const SonaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceProvider);
    return MaterialApp(
      title: 'Sona',
      debugShowCheckedModeBanner: false,
      theme: SonaTheme.fromConfig(appearance, Brightness.light),
      darkTheme: SonaTheme.fromConfig(appearance, Brightness.dark),
      themeMode: appearance.flutterThemeMode,
      home: const HomeScreen(),
    );
  }
}
