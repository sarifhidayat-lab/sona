import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/download_item.dart';
import '../../models/visualizer_style.dart';
import '../../services/app_audio_handler.dart';
import '../../state/providers.dart';
import '../screens/now_playing_screen.dart';
import 'audio_visualizer.dart';
import 'f1_widgets.dart';
import 'glass_surface.dart';
import 'queue_sheet.dart';
import 'sona_artwork.dart';

/// Persistent Right-Hand Drive (RHD) Cockpit Now-Playing Deck positioned on the
/// driver's side of a landscape car headunit. Features oversized (>=56dp)
/// glove-friendly transport controls, high-contrast typography, and one-tap
/// access to full-screen Now Playing, Queue, Favorite, and Mute.
class HeadunitCockpitDeck extends ConsumerStatefulWidget {
  const HeadunitCockpitDeck({super.key});

  @override
  ConsumerState<HeadunitCockpitDeck> createState() =>
      _HeadunitCockpitDeckState();
}

class _HeadunitCockpitDeckState extends ConsumerState<HeadunitCockpitDeck> {
  double? _dragFraction;

  @override
  Widget build(BuildContext context) {
    final handler = ref.watch(audioHandlerProvider);
    final snap = ref.watch(playbackSnapshotProvider).value ?? handler.snapshot;
    final favKeys = ref.watch(favoriteKeysProvider);
    final downloads = ref.watch(downloadsProvider).value ?? const [];
    final accent = Theme.of(context).colorScheme.primary;
    final track = snap.currentTrack;

    if (track == null) {
      return GlassSurface(
        borderRadius: 14,
        showCarbonWeave: true,
        accentStripe: true,
        padding: const EdgeInsets.all(20),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.directions_car_filled_rounded,
                size: 48,
                color: accent.withValues(alpha: 0.7),
              ),
              const SizedBox(height: 12),
              Text(
                'SONA RHD COCKPIT',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.4,
                  color: accent,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Select any track on the left\nto start playback.',
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    final isFav = favKeys.contains(track.key);
    final dlItem = downloads.where((d) => d.trackId == track.key).firstOrNull;
    final isDownloaded = dlItem?.status == DownloadStatus.completed;
    final isDownloading = dlItem?.status == DownloadStatus.downloading ||
        dlItem?.status == DownloadStatus.queued;
    final durationMs = snap.duration.inMilliseconds;
    final liveProgress = durationMs > 0
        ? (snap.position.inMilliseconds / durationMs).clamp(0.0, 1.0)
        : 0.0;
    final progress = _dragFraction ?? liveProgress;
    final displayPos = _dragFraction != null && durationMs > 0
        ? Duration(milliseconds: (_dragFraction! * durationMs).round())
        : snap.position;

    return GlassSurface(
      borderRadius: 14,
      showCarbonWeave: true,
      accentStripe: true,
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          // Status & expand row
          Row(
            children: [
              F1StatusDot(
                active: snap.isPlaying,
                color: snap.error != null ? Colors.amber : const Color(0xFF10B981),
                size: 7,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  (snap.activeQualityLabel.isNotEmpty
                          ? snap.activeQualityLabel
                          : track.source.badge)
                      .toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Queue',
                iconSize: 24,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: const Icon(Icons.queue_music_rounded),
                onPressed: () => QueueSheet.show(context),
              ),
              IconButton(
                tooltip: 'Expand Now Playing',
                iconSize: 24,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: const Icon(Icons.open_in_full_rounded),
                onPressed: () => NowPlayingScreen.open(context),
              ),
            ],
          ),

          const SizedBox(height: 6),

          // Artwork + Title/Artist (tap to open full Now Playing)
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => NowPlayingScreen.open(context),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxHeight < 170;
                  if (compact) {
                    return Row(
                      children: [
                        _DeckArtwork(url: track.artworkUrl, size: 74, accent: accent),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _DeckTrackInfo(
                            title: track.title,
                            artist: track.artist,
                            error: snap.error,
                          ),
                        ),
                      ],
                    );
                  }
                  final artSize = (constraints.maxHeight - 76).clamp(84.0, 180.0);
                  return Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _DeckArtwork(url: track.artworkUrl, size: artSize, accent: accent),
                      const SizedBox(height: 10),
                      _DeckTrackInfo(
                        title: track.title,
                        artist: track.artist,
                        error: snap.error,
                        centered: true,
                      ),
                    ],
                  );
                },
              ),
            ),
          ),

          const SizedBox(height: 8),

          if (ref.watch(visualizerStyleProvider) != VisualizerStyle.off) ...[
            const AudioVisualizer(
              mode: AudioVisualizerMode.compact,
              bandCount: 20,
              height: 22,
            ),
            const SizedBox(height: 6),
          ],

          // High-visibility interactive RPM progress bar + scrub slider
          F1TelemetryProgressBar(
            progress: progress,
            segments: 24,
            height: 5,
            accentColor: accent,
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
            ),
            child: Slider(
              value: progress,
              onChanged: durationMs > 0
                  ? (v) => setState(() => _dragFraction = v)
                  : null,
              onChangeEnd: durationMs > 0
                  ? (v) {
                      setState(() => _dragFraction = null);
                      handler.seek(
                        Duration(milliseconds: (v * durationMs).round()),
                      );
                    }
                  : null,
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _fmt(displayPos),
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                _fmt(snap.duration),
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Oversized glove-friendly primary transport cluster (>=56dp)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _BigTransportButton(
                icon: Icons.skip_previous_rounded,
                tooltip: 'Previous',
                onPressed: handler.skipToPrevious,
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: SizedBox(
                    height: 62,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: snap.isPlaying ? handler.pause : handler.play,
                      child: snap.isBuffering
                          ? const SizedBox(
                              width: 26,
                              height: 26,
                              child: CircularProgressIndicator(
                                strokeWidth: 3,
                                color: Colors.white,
                              ),
                            )
                          : Icon(
                              snap.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 38,
                              color: Colors.white,
                            ),
                    ),
                  ),
                ),
              ),
              _BigTransportButton(
                icon: Icons.skip_next_rounded,
                tooltip: 'Next',
                onPressed: handler.skipToNext,
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Secondary RHD quick controls (Mute, Favorite, Download, Shuffle, Repeat)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _MiniDeckIcon(
                icon: snap.isMuted
                    ? Icons.volume_off_rounded
                    : Icons.volume_up_rounded,
                active: snap.isMuted,
                accent: accent,
                tooltip: snap.isMuted ? 'Unmute' : 'Mute',
                onPressed: handler.toggleMute,
              ),
              _MiniDeckIcon(
                icon: isFav
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                active: isFav,
                accent: accent,
                tooltip: 'Favorite',
                onPressed: () =>
                    ref.read(databaseServiceProvider).toggleFavorite(track),
              ),
              _MiniDeckIcon(
                icon: isDownloaded
                    ? Icons.offline_pin_rounded
                    : (isDownloading
                        ? Icons.downloading_rounded
                        : Icons.download_rounded),
                active: isDownloaded || isDownloading,
                accent: isDownloaded ? const Color(0xFF10B981) : accent,
                tooltip: isDownloaded
                    ? 'Saved offline'
                    : (isDownloading ? 'Downloading…' : 'Download offline'),
                onPressed: () async {
                  await ref.read(downloadManagerProvider).enqueue(track);
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        isDownloaded
                            ? '"${track.title}" already saved offline'
                            : 'Queued "${track.title}" for download',
                      ),
                    ),
                  );
                },
              ),
              _MiniDeckIcon(
                icon: Icons.shuffle_rounded,
                active: snap.shuffle,
                accent: accent,
                tooltip: 'Shuffle',
                onPressed: handler.toggleShuffle,
              ),
              _MiniDeckIcon(
                icon: snap.repeatMode == RepeatMode.one
                    ? Icons.repeat_one_rounded
                    : Icons.repeat_rounded,
                active: snap.repeatMode != RepeatMode.off,
                accent: accent,
                tooltip: 'Repeat',
                onPressed: handler.cycleRepeatMode,
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

class _DeckArtwork extends StatelessWidget {
  const _DeckArtwork({
    required this.url,
    required this.size,
    required this.accent,
  });

  final String? url;
  final double size;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.45), width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: SonaArtwork(
        url: url,
        width: size,
        height: size,
        isThumbnail: true,
        cacheDimension: 260,
        placeholder: const Icon(
          Icons.music_note_rounded,
          size: 40,
        ),
      ),
    );
  }
}

class _DeckTrackInfo extends StatelessWidget {
  const _DeckTrackInfo({
    required this.title,
    required this.artist,
    this.error,
    this.centered = false,
  });

  final String title;
  final String artist;
  final String? error;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          artist,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(fontSize: 13.5),
        ),
        if (error != null) ...[
          const SizedBox(height: 4),
          const Text(
            'Stream unavailable — tap to retry',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              color: Colors.amber,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ],
    );
  }
}

class _BigTransportButton extends StatelessWidget {
  const _BigTransportButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: 60,
      height: 62,
      child: Material(
        color: isDark
            ? Colors.white.withValues(alpha: 0.09)
            : Colors.black.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onPressed,
          child: Tooltip(
            message: tooltip,
            child: Icon(icon, size: 34),
          ),
        ),
      ),
    );
  }
}

class _MiniDeckIcon extends StatelessWidget {
  const _MiniDeckIcon({
    required this.icon,
    required this.active,
    required this.accent,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final bool active;
  final Color accent;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: IconButton(
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 40, minHeight: 46),
        iconSize: 23,
        icon: Icon(icon, color: active ? accent : null),
        onPressed: onPressed,
      ),
    );
  }
}
