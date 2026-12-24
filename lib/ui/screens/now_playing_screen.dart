import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/app_audio_handler.dart';
import '../../services/audio_output_service.dart';
import '../../state/providers.dart';
import '../widgets/glass_surface.dart';
import '../widgets/queue_sheet.dart';
import '../widgets/sona_backdrop.dart';
import 'equalizer_screen.dart';

class NowPlayingScreen extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final handler = ref.watch(audioHandlerProvider);
    final snap = ref.watch(playbackSnapshotProvider).value ?? handler.snapshot;
    final appearance = ref.watch(appearanceProvider);
    final outputSvc = ref.watch(audioOutputServiceProvider);
    final outputDevice = ref.watch(outputDeviceProvider).value;
    final track = snap.currentTrack;

    if (track == null) {
      return const Scaffold(body: Center(child: Text('Nothing playing')));
    }

    final durationMs = snap.duration.inMilliseconds;
    final positionMs = snap.position.inMilliseconds.clamp(
      0,
      durationMs > 0 ? durationMs : 1,
    );
    final accent = appearance.accentColor;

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
              padding: const EdgeInsets.symmetric(horizontal: 22),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 30,
                        ),
                        onPressed: () => Navigator.pop(context),
                      ),
                      const Spacer(),
                      // Audio Output Quick Selector pill with device name + quality
                      GlassSurface(
                        borderRadius: 20,
                        blurSigma: 10,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        onTap: () => outputSvc.showOutputPicker(context),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              AudioOutputService.iconForType(outputDevice?.type),
                              size: 14,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _outputPillLabel(
                                outputDevice?.name,
                                snap.activeQualityLabel,
                              ),
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Queue',
                        icon: const Icon(Icons.queue_music_rounded),
                        onPressed: () => QueueSheet.show(context),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Hero(
                    tag: 'artwork_${track.key}',
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: track.artworkUrl != null &&
                                track.artworkUrl!.isNotEmpty
                            ? Image.network(
                                track.artworkUrl!,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => _fallbackArt(accent),
                              )
                            : _fallbackArt(accent),
                      ),
                    ),
                  ),
                  const Spacer(),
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
                            const SizedBox(height: 4),
                            Text(
                              track.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(fontSize: 15),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: snap.isMuted ? 'Unmute' : 'Quick mute',
                        icon: Icon(
                          snap.isMuted
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                          color: snap.isMuted ? Colors.redAccent : null,
                        ),
                        onPressed: handler.toggleMute,
                      ),
                      IconButton(
                        tooltip: 'Equalizer',
                        icon: const Icon(Icons.tune_rounded),
                        onPressed: () => EqualizerScreen.open(context),
                      ),
                      IconButton(
                        icon: const Icon(Icons.favorite_border_rounded),
                        onPressed: () =>
                            ref.read(databaseServiceProvider).toggleFavorite(track),
                      ),
                      IconButton(
                        icon: const Icon(Icons.download_rounded),
                        onPressed: () =>
                            ref.read(downloadManagerProvider).enqueue(track),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Slider(
                    value: durationMs > 0 ? positionMs / durationMs : 0.0,
                    onChanged: durationMs > 0
                        ? (v) => handler.seek(
                              Duration(milliseconds: (v * durationMs).round()),
                            )
                        : null,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _fmt(snap.position),
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        Text(
                          _fmt(snap.duration),
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  GlassSurface(
                    borderRadius: 36,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          icon: Icon(
                            Icons.shuffle_rounded,
                            color: snap.shuffle ? accent : null,
                          ),
                          onPressed: handler.toggleShuffle,
                        ),
                        IconButton(
                          icon: const Icon(Icons.skip_previous_rounded, size: 32),
                          onPressed: handler.skipToPrevious,
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            shape: const CircleBorder(),
                            padding: const EdgeInsets.all(16),
                            backgroundColor: accent,
                          ),
                          onPressed: snap.isPlaying
                              ? handler.pause
                              : handler.play,
                          child: Icon(
                            snap.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 34,
                            color: Colors.white,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.skip_next_rounded, size: 32),
                          onPressed: handler.skipToNext,
                        ),
                        IconButton(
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
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _outputPillLabel(String? deviceName, String quality) {
    final name = (deviceName != null && deviceName.isNotEmpty)
        ? deviceName
        : 'Output';
    if (quality.isEmpty) return name;
    return '$name • $quality';
  }

  Widget _fallbackArt(Color accent) => Container(
        color: accent.withValues(alpha: 0.2),
        child: const Icon(Icons.music_note_rounded, size: 72),
      );

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}
