import 'package:flutter/material.dart';

import '../../models/track.dart';
import 'headunit_layout.dart';

/// Fast, non-blurred motorsport telemetry track row so scrolling stays locked
/// at 60/120fps on both iOS and Android.
class TrackTile extends StatelessWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.onTap,
    this.isPlaying = false,
    this.isDownloaded = false,
    this.leading,
    this.trailing,
  });

  final Track track;
  final VoidCallback onTap;
  final bool isPlaying;
  final bool isDownloaded;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isHeadunit = HeadunitLayout.isHeadunit(context);
    final accent = Theme.of(context).colorScheme.primary;
    final bg = isPlaying
        ? accent.withValues(alpha: isDark ? 0.16 : 0.10)
        : (isDark
            ? const Color(0xFF14161C).withValues(alpha: 0.78)
            : Colors.white.withValues(alpha: 0.82));
    final borderColor = isPlaying
        ? accent.withValues(alpha: 0.55)
        : (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.07));

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: borderColor, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: isPlaying
                ? BoxDecoration(
                    border: Border(
                      left: BorderSide(color: accent, width: 3.5),
                    ),
                  )
                : null,
            padding: EdgeInsets.symmetric(
              horizontal: isHeadunit ? 12 : 10,
              vertical: isHeadunit ? 11 : 8,
            ),
            child: Row(
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: 6),
                ],
                _ArtworkThumb(url: track.artworkUrl),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: isHeadunit ? 15 : 13.5,
                          fontWeight:
                              isPlaying ? FontWeight.w800 : FontWeight.w600,
                          color: isPlaying ? accent : null,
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
                            Icon(
                              Icons.offline_pin_rounded,
                              size: 14,
                              color: accent,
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
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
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
      borderRadius: BorderRadius.circular(7),
      child: SizedBox(
        width: 46,
        height: 46,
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
        color: isDark ? const Color(0xFF1F2330) : const Color(0xFFE0E4EC),
        child: Icon(
          Icons.music_note_rounded,
          color: isDark ? Colors.white54 : Colors.black45,
          size: 20,
        ),
      );
}

class _SourceBadge extends StatelessWidget {
  const _SourceBadge({required this.source});
  final MusicSource source;

  @override
  Widget build(BuildContext context) {
    final color = switch (source) {
      MusicSource.youtubeMusic => const Color(0xFFE10600),
      MusicSource.soundCloud => const Color(0xFFFF8000),
      MusicSource.googleDrive => const Color(0xFF229971),
      MusicSource.local => const Color(0xFF00D2BE),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.35), width: 0.7),
      ),
      child: Text(
        source.badge.toUpperCase(),
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w900,
          color: color,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}
