import 'package:flutter/material.dart';

import '../../services/app_audio_handler.dart';
import '../theme.dart';
import 'glass_surface.dart';

/// Detached floating Liquid Glass mini player docked above the capsule nav bar.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({
    super.key,
    required this.snapshot,
    required this.onTap,
    required this.onTogglePlay,
    required this.onNext,
  });

  final PlaybackSnapshot snapshot;
  final VoidCallback onTap;
  final VoidCallback onTogglePlay;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final track = snapshot.currentTrack;
    if (track == null) return const SizedBox.shrink();

    final progress = snapshot.duration.inMilliseconds > 0
        ? (snapshot.position.inMilliseconds / snapshot.duration.inMilliseconds)
            .clamp(0.0, 1.0)
        : 0.0;

    return GlassSurface(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      borderRadius: 26,
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: track.artworkUrl != null && track.artworkUrl!.isNotEmpty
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
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      snapshot.activeQualityLabel.isNotEmpty
                          ? '${track.artist} • ${snapshot.activeQualityLabel}'
                          : track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(fontSize: 11.5),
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
                    size: 28,
                  ),
                  onPressed: onTogglePlay,
                ),
              IconButton(
                icon: const Icon(Icons.skip_next_rounded, size: 24),
                onPressed: onNext,
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 2.5,
              backgroundColor: Colors.grey.withValues(alpha: 0.2),
              valueColor: const AlwaysStoppedAnimation(SonaTheme.accent),
            ),
          ),
        ],
      ),
    );
  }
}
