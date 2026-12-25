import 'package:flutter/material.dart';

import '../../services/app_audio_handler.dart';
import 'f1_widgets.dart';
import 'glass_surface.dart';

/// Detached floating F1 cockpit telemetry mini player docked above the nav bar.
/// Supports horizontal swipe to skip next / previous and Hero artwork transition.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({
    super.key,
    required this.snapshot,
    required this.onTap,
    required this.onTogglePlay,
    required this.onNext,
    this.onPrevious,
  });

  final PlaybackSnapshot snapshot;
  final VoidCallback onTap;
  final VoidCallback onTogglePlay;
  final VoidCallback onNext;
  final VoidCallback? onPrevious;

  @override
  Widget build(BuildContext context) {
    final track = snapshot.currentTrack;
    if (track == null) return const SizedBox.shrink();

    final accent = Theme.of(context).colorScheme.primary;
    final progress = snapshot.duration.inMilliseconds > 0
        ? (snapshot.position.inMilliseconds / snapshot.duration.inMilliseconds)
            .clamp(0.0, 1.0)
        : 0.0;

    return GestureDetector(
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (v < -250) {
          onNext();
        } else if (v > 250 && onPrevious != null) {
          onPrevious!();
        }
      },
      child: GlassSurface(
        margin: const EdgeInsets.symmetric(horizontal: 14),
        borderRadius: 10,
        accentStripe: true,
        showCarbonWeave: true,
        padding: const EdgeInsets.fromLTRB(12, 8, 6, 7),
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Hero(
                  tag: 'artwork_${track.key}',
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: track.artworkUrl != null &&
                              track.artworkUrl!.isNotEmpty
                          ? Image.network(
                              track.artworkUrl!,
                              fit: BoxFit.cover,
                              cacheWidth: 110,
                              cacheHeight: 110,
                              errorBuilder: (_, _, _) => const Icon(
                                Icons.music_note_rounded,
                                size: 22,
                              ),
                            )
                          : const Icon(Icons.music_note_rounded, size: 22),
                    ),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          F1StatusDot(
                            active: snapshot.isPlaying,
                            color: snapshot.error != null
                                ? Colors.amber
                                : accent,
                            size: 6,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        snapshot.activeQualityLabel.isNotEmpty
                            ? '${track.artist} • ${snapshot.activeQualityLabel}'
                            : track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(fontSize: 11),
                      ),
                    ],
                  ),
                ),
                if (snapshot.isBuffering)
                  const Padding(
                    padding: EdgeInsets.all(10),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else
                  IconButton(
                    icon: Icon(
                      snapshot.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 27,
                      color: accent,
                    ),
                    onPressed: onTogglePlay,
                  ),
                IconButton(
                  icon: const Icon(Icons.skip_next_rounded, size: 23),
                  onPressed: onNext,
                ),
              ],
            ),
            const SizedBox(height: 6),
            F1TelemetryProgressBar(
              progress: progress,
              segments: 28,
              height: 3,
              accentColor: accent,
            ),
          ],
        ),
      ),
    );
  }
}
