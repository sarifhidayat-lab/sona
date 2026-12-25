import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/track.dart';
import '../../models/visualizer_style.dart';
import '../../services/app_audio_handler.dart';
import '../../services/audio_output_service.dart';
import '../../state/providers.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/audio_visualizer.dart';
import '../widgets/f1_widgets.dart';
import '../widgets/glass_surface.dart';
import '../widgets/headunit_layout.dart';
import '../widgets/lyrics_view.dart';
import '../widgets/queue_sheet.dart';
import '../widgets/sona_artwork.dart';
import '../widgets/sona_backdrop.dart';
import '../widgets/switch_source_sheet.dart';
import 'equalizer_screen.dart';

class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const NowPlayingScreen(),
      ),
    );
  }

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  double? _dragFraction;
  bool _showLyrics = false;
  bool _showVisualizer = false;

  void _showSpeedSheet(AppAudioHandler handler, double current) {
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: GlassSurface(
            borderRadius: 12,
            accentStripe: true,
            showCarbonWeave: true,
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const F1SectionHeader(title: 'Playback Speed'),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: speeds.map((s) {
                    final selected = (current - s).abs() < 0.01;
                    return F1TelemetryBadge(
                      label: '${s}x',
                      active: selected,
                      onTap: () {
                        handler.setPlaybackSpeed(s);
                        Navigator.pop(ctx);
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showSleepTimerSheet(AppAudioHandler handler, PlaybackSnapshot snap) {
    const minutes = [15, 30, 45, 60];
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: GlassSurface(
            borderRadius: 12,
            accentStripe: true,
            showCarbonWeave: true,
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                F1SectionHeader(
                  title: 'Sleep Timer',
                  subtitle: 'Gentle 10s fade-out before pause',
                  trailing: snap.hasSleepTimer
                      ? TextButton(
                          onPressed: () {
                            handler.cancelSleepTimer();
                            Navigator.pop(ctx);
                          },
                          child: const Text('Off'),
                        )
                      : null,
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ...minutes.map(
                      (m) => F1TelemetryBadge(
                        label: '${m}m',
                        icon: Icons.bedtime_outlined,
                        onTap: () {
                          handler.setSleepTimer(Duration(minutes: m));
                          Navigator.pop(ctx);
                        },
                      ),
                    ),
                    F1TelemetryBadge(
                      label: 'End of Track',
                      icon: Icons.flag_outlined,
                      active: snap.sleepTimerEndOfTrack,
                      onTap: () {
                        handler.setSleepTimer(null, endOfTrack: true);
                        Navigator.pop(ctx);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final handler = ref.watch(audioHandlerProvider);
    final snap = ref.watch(playbackSnapshotProvider).value ?? handler.snapshot;
    final appearance = ref.watch(appearanceProvider);
    final outputSvc = ref.watch(audioOutputServiceProvider);
    final outputDevice = ref.watch(outputDeviceProvider).value;
    final favKeys = ref.watch(favoriteKeysProvider);
    final track = snap.currentTrack;

    if (track == null) {
      return const Scaffold(body: Center(child: Text('Nothing playing')));
    }

    final isFav = favKeys.contains(track.key);
    final durationMs = snap.duration.inMilliseconds;
    final liveFraction = durationMs > 0
        ? (snap.position.inMilliseconds / durationMs).clamp(0.0, 1.0)
        : 0.0;
    final sliderFraction = _dragFraction ?? liveFraction;
    final displayPosition = _dragFraction != null && durationMs > 0
        ? Duration(milliseconds: (_dragFraction! * durationMs).round())
        : snap.position;
    final accent = Theme.of(context).colorScheme.primary;
    final canSwitchSource = track.source == MusicSource.youtubeMusic ||
        track.source == MusicSource.soundCloud;
    final isHeadunit = HeadunitLayout.isHeadunit(context);

    if (isHeadunit) {
      return Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            SonaBackdrop(
              config: appearance,
              artworkUrl: track.artworkUrl,
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                child: Row(
                  children: [
                    // LEFT (42%): Framed Artwork OR Auto-Scrolling Lyrics + Title
                    Expanded(
                      flex: 42,
                      child: Column(
                        children: [
                          Expanded(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 240),
                              child: _showLyrics
                                  ? LyricsView(
                                      key: ValueKey('lyrics_${track.key}'),
                                      track: track,
                                      position: snap.position,
                                      onSeek: handler.seek,
                                    )
                                  : _showVisualizer
                                      ? AudioVisualizer(
                                          key: ValueKey('viz_${track.key}'),
                                          mode: AudioVisualizerMode.full,
                                          allowTapToCycle: true,
                                          centerChild: _F1ArtworkFrame(
                                            track: track,
                                            accent: accent,
                                          ),
                                        )
                                      : Center(
                                          key: ValueKey('art_${track.key}'),
                                          child: _F1ArtworkFrame(
                                            track: track,
                                            accent: accent,
                                          ),
                                        ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(fontSize: 21),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(fontSize: 15),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 24),
                    // RIGHT (58%, RHD Driver Side): Controls, Scrubbing, Close Top-Right
                    Expanded(
                      flex: 58,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          // Top Bar — Close button on FAR RIGHT for RHD driver reach
                          Row(
                            children: [
                              Expanded(
                                child: GlassSurface(
                                  borderRadius: 10,
                                  blurSigma: 10,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  onTap: () => outputSvc.showOutputPicker(context),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      F1StatusDot(
                                        active: snap.isPlaying,
                                        color: snap.error != null
                                            ? Colors.amber
                                            : const Color(0xFF10B981),
                                        size: 7,
                                      ),
                                      const SizedBox(width: 8),
                                      Icon(
                                        AudioOutputService.iconForType(
                                          outputDevice?.type,
                                        ),
                                        size: 16,
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          _outputPillLabel(
                                            outputDevice?.name,
                                            snap.activeQualityLabel,
                                          ).toUpperCase(),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.8,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              IconButton(
                                tooltip: 'Queue',
                                iconSize: 28,
                                constraints: const BoxConstraints(
                                  minWidth: 56,
                                  minHeight: 56,
                                ),
                                icon: const Icon(Icons.queue_music_rounded),
                                onPressed: () => QueueSheet.show(context),
                              ),
                              const SizedBox(width: 4),
                              FilledButton.tonal(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(56, 56),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  padding: EdgeInsets.zero,
                                ),
                                onPressed: () => Navigator.pop(context),
                                child: const Icon(
                                  Icons.close_rounded,
                                  size: 28,
                                ),
                              ),
                            ],
                          ),

                          if (snap.error != null)
                            GlassSurface(
                              borderRadius: 10,
                              accentStripe: true,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.warning_amber_rounded,
                                    color: Colors.amber,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  const Expanded(
                                    child: Text(
                                      'Stream unavailable. Retry or switch source.',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: handler.retryCurrent,
                                    child: const Text('RETRY'),
                                  ),
                                  if (canSwitchSource)
                                    TextButton(
                                      onPressed: () => SwitchSourceSheet.show(
                                        context,
                                        track: track,
                                        queueIndex: snap.currentIndex,
                                      ),
                                      child: const Text('SWITCH'),
                                    ),
                                ],
                              ),
                            ),

                          // Thick glove-friendly RPM bar & scrub slider
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              F1TelemetryProgressBar(
                                progress: sliderFraction,
                                segments: 32,
                                height: 6,
                                accentColor: accent,
                              ),
                              SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 5,
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 11,
                                  ),
                                ),
                                child: Slider(
                                  value: sliderFraction,
                                  onChanged: durationMs > 0
                                      ? (v) => setState(() => _dragFraction = v)
                                      : null,
                                  onChangeEnd: durationMs > 0
                                      ? (v) {
                                          setState(() => _dragFraction = null);
                                          handler.seek(
                                            Duration(
                                              milliseconds:
                                                  (v * durationMs).round(),
                                            ),
                                          );
                                        }
                                      : null,
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      _fmt(displayPosition),
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      _fmt(snap.duration),
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),

                          // Oversized RHD Steering-Wheel Transport Cluster (>=60dp)
                          GlassSurface(
                            borderRadius: 14,
                            showCarbonWeave: true,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                IconButton(
                                  tooltip: 'Shuffle',
                                  iconSize: 28,
                                  constraints: const BoxConstraints(
                                    minWidth: 56,
                                    minHeight: 56,
                                  ),
                                  icon: Icon(
                                    Icons.shuffle_rounded,
                                    color: snap.shuffle ? accent : null,
                                  ),
                                  onPressed: handler.toggleShuffle,
                                ),
                                IconButton(
                                  tooltip: 'Previous',
                                  iconSize: 38,
                                  constraints: const BoxConstraints(
                                    minWidth: 64,
                                    minHeight: 64,
                                  ),
                                  icon: const Icon(Icons.skip_previous_rounded),
                                  onPressed: handler.skipToPrevious,
                                ),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    minimumSize: const Size(92, 68),
                                    backgroundColor: accent,
                                  ),
                                  onPressed: snap.isPlaying
                                      ? handler.pause
                                      : handler.play,
                                  child: Icon(
                                    snap.isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    size: 40,
                                    color: Colors.white,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Next',
                                  iconSize: 38,
                                  constraints: const BoxConstraints(
                                    minWidth: 64,
                                    minHeight: 64,
                                  ),
                                  icon: const Icon(Icons.skip_next_rounded),
                                  onPressed: handler.skipToNext,
                                ),
                                IconButton(
                                  tooltip: 'Repeat',
                                  iconSize: 28,
                                  constraints: const BoxConstraints(
                                    minWidth: 56,
                                    minHeight: 56,
                                  ),
                                  icon: Icon(
                                    snap.repeatMode == RepeatMode.one
                                        ? Icons.repeat_one_rounded
                                        : Icons.repeat_rounded,
                                    color: snap.repeatMode != RepeatMode.off
                                        ? accent
                                        : null,
                                  ),
                                  onPressed: handler.cycleRepeatMode,
                                ),
                              ],
                            ),
                          ),

                          // Quick-action wrap (no horizontal scroll needed)
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            alignment: WrapAlignment.end,
                            children: [
                              F1TelemetryBadge(
                                label: 'Lyrics',
                                icon: Icons.lyrics_outlined,
                                active: _showLyrics,
                                onTap: () => setState(() {
                                  _showLyrics = !_showLyrics;
                                  if (_showLyrics) _showVisualizer = false;
                                }),
                              ),
                              F1TelemetryBadge(
                                label: 'Viz',
                                icon: Icons.equalizer_rounded,
                                active: _showVisualizer,
                                onTap: () {
                                  if (ref.read(visualizerStyleProvider) ==
                                      VisualizerStyle.off) {
                                    ref
                                        .read(visualizerStyleProvider.notifier)
                                        .setStyle(VisualizerStyle.bars);
                                  }
                                  setState(() {
                                    _showVisualizer = !_showVisualizer;
                                    if (_showVisualizer) _showLyrics = false;
                                  });
                                },
                              ),
                              F1TelemetryBadge(
                                label: 'EQ',
                                icon: Icons.tune_rounded,
                                onTap: () => EqualizerScreen.open(context),
                              ),
                              F1TelemetryBadge(
                                label: '${snap.playbackSpeed}x',
                                icon: Icons.speed_rounded,
                                active: (snap.playbackSpeed - 1.0).abs() > 0.01,
                                onTap: () =>
                                    _showSpeedSheet(handler, snap.playbackSpeed),
                              ),
                              F1TelemetryBadge(
                                label: _sleepLabel(snap),
                                icon: Icons.bedtime_outlined,
                                active: snap.hasSleepTimer,
                                onTap: () => _showSleepTimerSheet(handler, snap),
                              ),
                              if (canSwitchSource)
                                F1TelemetryBadge(
                                  label: 'Switch',
                                  icon: Icons.swap_horiz_rounded,
                                  onTap: () => SwitchSourceSheet.show(
                                    context,
                                    track: track,
                                    queueIndex: snap.currentIndex,
                                  ),
                                ),
                              F1TelemetryBadge(
                                label: isFav ? 'Liked' : 'Like',
                                icon: isFav
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                active: isFav,
                                onTap: () => ref
                                    .read(databaseServiceProvider)
                                    .toggleFavorite(track),
                              ),
                              F1TelemetryBadge(
                                label: 'Save',
                                icon: Icons.download_rounded,
                                onTap: () async {
                                  await ref
                                      .read(downloadManagerProvider)
                                      .enqueue(track);
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Queued "${track.title}"'),
                                    ),
                                  );
                                },
                              ),
                              F1TelemetryBadge(
                                label: snap.isMuted ? 'Muted' : 'Mute',
                                icon: snap.isMuted
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                                active: snap.isMuted,
                                onTap: handler.toggleMute,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return GestureDetector(
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) > 420) {
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            SonaBackdrop(
              config: appearance,
              artworkUrl: track.artworkUrl,
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  children: [
                    // Top Telemetry Header Bar
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 30,
                          ),
                          onPressed: () => Navigator.pop(context),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Center(
                            child: GlassSurface(
                              borderRadius: 8,
                              blurSigma: 10,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 5,
                              ),
                              onTap: () => outputSvc.showOutputPicker(context),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  F1StatusDot(
                                    active: snap.isPlaying,
                                    color: snap.error != null
                                        ? Colors.amber
                                        : const Color(0xFF10B981),
                                    size: 6,
                                  ),
                                  const SizedBox(width: 6),
                                  Icon(
                                    AudioOutputService.iconForType(
                                      outputDevice?.type,
                                    ),
                                    size: 13,
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      _outputPillLabel(
                                        outputDevice?.name,
                                        snap.activeQualityLabel,
                                      ).toUpperCase(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.7,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: 'Queue',
                          icon: const Icon(Icons.queue_music_rounded),
                          onPressed: () => QueueSheet.show(context),
                        ),
                      ],
                    ),

                    // Error telemetry banner (no silent fallback)
                    if (snap.error != null) ...[
                      const SizedBox(height: 6),
                      GlassSurface(
                        borderRadius: 8,
                        accentStripe: true,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.warning_amber_rounded,
                              color: Colors.amber,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Stream unavailable. Retry or switch source.',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(fontSize: 11.5),
                              ),
                            ),
                            TextButton(
                              onPressed: handler.retryCurrent,
                              child: const Text('RETRY'),
                            ),
                            if (canSwitchSource)
                              TextButton(
                                onPressed: () => SwitchSourceSheet.show(
                                  context,
                                  track: track,
                                  queueIndex: snap.currentIndex,
                                ),
                                child: const Text('SWITCH'),
                              ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 10),

                    // Framed Artwork Housing OR Auto-Scrolling Lyrics OR Visualizer
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 240),
                        child: _showLyrics
                            ? LyricsView(
                                key: ValueKey('lyrics_${track.key}'),
                                track: track,
                                position: snap.position,
                                onSeek: handler.seek,
                              )
                            : _showVisualizer
                                ? AudioVisualizer(
                                    key: ValueKey('viz_${track.key}'),
                                    mode: AudioVisualizerMode.full,
                                    allowTapToCycle: true,
                                    centerChild: _F1ArtworkFrame(
                                      track: track,
                                      accent: accent,
                                    ),
                                  )
                                : Center(
                                    key: ValueKey('art_${track.key}'),
                                    child: _F1ArtworkFrame(
                                      track: track,
                                      accent: accent,
                                    ),
                                  ),
                      ),
                    ),

                    const SizedBox(height: 14),

                    // Track title + Favorite / Playlist / Mute / Download row
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                track.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(fontSize: 14),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: isFav ? 'Remove favorite' : 'Favorite',
                          icon: Icon(
                            isFav
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: isFav ? accent : null,
                          ),
                          onPressed: () => ref
                              .read(databaseServiceProvider)
                              .toggleFavorite(track),
                        ),
                        IconButton(
                          tooltip: 'Add to playlist',
                          icon: const Icon(Icons.playlist_add_rounded),
                          onPressed: () =>
                              AddToPlaylistSheet.show(context, track),
                        ),
                        IconButton(
                          tooltip: 'Download offline',
                          icon: const Icon(Icons.download_rounded),
                          onPressed: () async {
                            await ref
                                .read(downloadManagerProvider)
                                .enqueue(track);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Queued "${track.title}"'),
                              ),
                            );
                          },
                        ),
                      ],
                    ),

                    const SizedBox(height: 8),

                    if (!_showVisualizer &&
                        ref.watch(visualizerStyleProvider) !=
                            VisualizerStyle.off) ...[
                      const AudioVisualizer(
                        mode: AudioVisualizerMode.compact,
                        bandCount: 28,
                        height: 24,
                      ),
                      const SizedBox(height: 6),
                    ],

                    // Segmented F1 RPM Bar + Smooth Scrubbing Slider
                    F1TelemetryProgressBar(
                      progress: sliderFraction,
                      segments: 32,
                      height: 4,
                      accentColor: accent,
                    ),
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2.5,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 6,
                        ),
                      ),
                      child: Slider(
                        value: sliderFraction,
                        onChanged: durationMs > 0
                            ? (v) => setState(() => _dragFraction = v)
                            : null,
                        onChangeEnd: durationMs > 0
                            ? (v) {
                                setState(() => _dragFraction = null);
                                handler.seek(
                                  Duration(
                                    milliseconds: (v * durationMs).round(),
                                  ),
                                );
                              }
                            : null,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _fmt(displayPosition),
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                          ),
                          Text(
                            _fmt(snap.duration),
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 10),

                    // Steering-Wheel Transport Cluster
                    GlassSurface(
                      borderRadius: 12,
                      showCarbonWeave: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          IconButton(
                            tooltip: 'Shuffle',
                            icon: Icon(
                              Icons.shuffle_rounded,
                              color: snap.shuffle ? accent : null,
                            ),
                            onPressed: handler.toggleShuffle,
                          ),
                          IconButton(
                            tooltip: 'Previous',
                            icon: const Icon(
                              Icons.skip_previous_rounded,
                              size: 32,
                            ),
                            onPressed: handler.skipToPrevious,
                          ),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 22,
                                vertical: 14,
                              ),
                              backgroundColor: accent,
                            ),
                            onPressed: snap.isPlaying
                                ? handler.pause
                                : handler.play,
                            child: Icon(
                              snap.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 32,
                              color: Colors.white,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Next',
                            icon: const Icon(Icons.skip_next_rounded, size: 32),
                            onPressed: handler.skipToNext,
                          ),
                          IconButton(
                            tooltip: 'Repeat',
                            icon: Icon(
                              snap.repeatMode == RepeatMode.one
                                  ? Icons.repeat_one_rounded
                                  : Icons.repeat_rounded,
                              color: snap.repeatMode != RepeatMode.off
                                  ? accent
                                  : null,
                            ),
                            onPressed: handler.cycleRepeatMode,
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 10),

                    // F1 Telemetry Quick-Action Strip (Lyrics, EQ, Speed, Timer, Switch, Mute)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          F1TelemetryBadge(
                            label: 'Lyrics',
                            icon: Icons.lyrics_outlined,
                            active: _showLyrics,
                            onTap: () => setState(() {
                              _showLyrics = !_showLyrics;
                              if (_showLyrics) _showVisualizer = false;
                            }),
                          ),
                          const SizedBox(width: 8),
                          F1TelemetryBadge(
                            label: 'Viz',
                            icon: Icons.equalizer_rounded,
                            active: _showVisualizer,
                            onTap: () {
                              if (ref.read(visualizerStyleProvider) ==
                                  VisualizerStyle.off) {
                                ref
                                    .read(visualizerStyleProvider.notifier)
                                    .setStyle(VisualizerStyle.bars);
                              }
                              setState(() {
                                _showVisualizer = !_showVisualizer;
                                if (_showVisualizer) _showLyrics = false;
                              });
                            },
                          ),
                          const SizedBox(width: 8),
                          F1TelemetryBadge(
                            label: 'EQ',
                            icon: Icons.tune_rounded,
                            onTap: () => EqualizerScreen.open(context),
                          ),
                          const SizedBox(width: 8),
                          F1TelemetryBadge(
                            label: '${snap.playbackSpeed}x',
                            icon: Icons.speed_rounded,
                            active: (snap.playbackSpeed - 1.0).abs() > 0.01,
                            onTap: () =>
                                _showSpeedSheet(handler, snap.playbackSpeed),
                          ),
                          const SizedBox(width: 8),
                          F1TelemetryBadge(
                            label: _sleepLabel(snap),
                            icon: Icons.bedtime_outlined,
                            active: snap.hasSleepTimer,
                            onTap: () => _showSleepTimerSheet(handler, snap),
                          ),
                          if (canSwitchSource) ...[
                            const SizedBox(width: 8),
                            F1TelemetryBadge(
                              label: 'Switch',
                              icon: Icons.swap_horiz_rounded,
                              onTap: () => SwitchSourceSheet.show(
                                context,
                                track: track,
                                queueIndex: snap.currentIndex,
                              ),
                            ),
                          ],
                          const SizedBox(width: 8),
                          F1TelemetryBadge(
                            label: snap.isMuted ? 'Muted' : 'Mute',
                            icon: snap.isMuted
                                ? Icons.volume_off_rounded
                                : Icons.volume_up_rounded,
                            active: snap.isMuted,
                            onTap: handler.toggleMute,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _sleepLabel(PlaybackSnapshot snap) {
    if (snap.sleepTimerEndOfTrack) return 'End Track';
    final rem = snap.sleepTimerRemaining;
    if (rem == null) return 'Timer';
    return _fmt(rem);
  }

  String _outputPillLabel(String? deviceName, String quality) {
    final name = (deviceName != null && deviceName.isNotEmpty)
        ? deviceName
        : 'Output';
    if (quality.isEmpty) return name;
    return '$name • $quality';
  }

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

class _F1ArtworkFrame extends StatelessWidget {
  const _F1ArtworkFrame({required this.track, required this.accent});

  final Track track;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: accent.withValues(alpha: 0.45),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.45),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12.5),
          child: Hero(
            tag: 'artwork_${track.key}',
            child: SonaArtwork(
              url: track.artworkUrl,
              isThumbnail: false,
              cacheDimension: 544,
              placeholder: _fallback(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _fallback() => Container(
        color: accent.withValues(alpha: 0.16),
        child: const Icon(Icons.music_note_rounded, size: 72),
      );
}
