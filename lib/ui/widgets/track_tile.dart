import 'package:flutter/material.dart';

import '../../models/track.dart';
import '../theme.dart';

/// Fast, non-blurred translucent track row so scrolling stays locked at
/// 60/120fps on both iOS and Android.
class TrackTile extends StatelessWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.onTap,
    this.isPlaying = false,
    this.isDownloaded = false,
    this.trailing,
  });

  final Track track;
  final VoidCallback onTap;
  final bool isPlaying;
  final bool isDownloaded;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isPlaying
        ? SonaTheme.accent.withValues(alpha: isDark ? 0.18 : 0.12)
        : (isDark
            ? Colors.white.withValues(alpha: 0.04)
            : Colors.white.withValues(alpha: 0.65));

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3.5),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                _ArtworkThumb(url: track.artworkUrl),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight:
                              isPlaying ? FontWeight.w700 : FontWeight.w600,
                          color: isPlaying ? SonaTheme.accent : null,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          _SourceBadge(source: track.source),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              track.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                          if (isDownloaded) ...[
                            const SizedBox(width: 5),
                            const Icon(
                              Icons.offline_pin_rounded,
                              size: 14,
                              color: SonaTheme.accent,
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                if (track.duration > Duration.zero)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(
                      _formatDuration(track.duration),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontSize: 11.5,
                          ),
                    ),
                  ),
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

class _ArtworkThumb extends StatelessWidget {
  const _ArtworkThumb({this.url});
  final String? url;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 48,
        height: 48,
        child: url != null && url!.isNotEmpty
            ? Image.network(
                url!,
                fit: BoxFit.cover,
                cacheWidth: 120,
                cacheHeight: 120,
                errorBuilder: (_, _, _) => _placeholder(isDark),
              )
            : _placeholder(isDark),
      ),
    );
  }

  Widget _placeholder(bool isDark) => Container(
        color: isDark ? const Color(0xFF1F2333) : const Color(0xFFE3E7F0),
        child: Icon(
          Icons.music_note_rounded,
          color: isDark ? Colors.white54 : Colors.black45,
          size: 22,
        ),
      );
}

class _SourceBadge extends StatelessWidget {
  const _SourceBadge({required this.source});
  final MusicSource source;

  @override
  Widget build(BuildContext context) {
    final color = switch (source) {
      MusicSource.youtubeMusic => const Color(0xFFFF4B5C),
      MusicSource.soundCloud => const Color(0xFFFF7A2F),
      MusicSource.googleDrive => const Color(0xFF28A745),
      MusicSource.local => const Color(0xFF8B5CF6),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        source.badge.toUpperCase(),
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          color: color,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}
