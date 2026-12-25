import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/download_item.dart';
import '../../models/track.dart';
import '../../state/providers.dart';
import 'add_to_playlist_sheet.dart';
import 'f1_widgets.dart';
import 'headunit_layout.dart';
import 'sona_artwork.dart';
import 'track_tile.dart';

/// Horizontal strip of recently played tracks shown in empty Search & Library
/// states for one-tap resume.
class LastPlayedStrip extends ConsumerWidget {
  const LastPlayedStrip({
    super.key,
    required this.tracks,
    this.maxItems = 12,
  });

  final List<Track> tracks;
  final int maxItems;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (tracks.isEmpty) return const SizedBox.shrink();
    final handler = ref.read(audioHandlerProvider);
    final currentKey =
        ref.watch(playbackSnapshotProvider).value?.currentTrack?.key;
    final isHeadunit = HeadunitLayout.isHeadunit(context);
    final items = tracks.take(maxItems).toList();
    final cardWidth = isHeadunit ? 148.0 : 128.0;
    final artSize = isHeadunit ? 148.0 : 128.0;
    final stripHeight = artSize + (isHeadunit ? 58.0 : 52.0);
    final accent = Theme.of(context).colorScheme.primary;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
          child: F1SectionHeader(
            title: 'Last Played',
            trailing: TextButton.icon(
              onPressed: () => handler.playTracks(items),
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: const Text('PLAY ALL'),
            ),
          ),
        ),
        SizedBox(
          height: stripHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final track = items[index];
              final isPlaying = track.key == currentKey;
              return SizedBox(
                width: cardWidth,
                child: Material(
                  color: isPlaying
                      ? accent.withValues(alpha: isDark ? 0.20 : 0.12)
                      : (isDark
                          ? const Color(0xFF14161C).withValues(alpha: 0.80)
                          : Colors.white.withValues(alpha: 0.84)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(
                      color: isPlaying
                          ? accent.withValues(alpha: 0.60)
                          : (isDark
                              ? Colors.white.withValues(alpha: 0.09)
                              : Colors.black.withValues(alpha: 0.08)),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => handler.playTracks(items, startIndex: index),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Stack(
                          children: [
                            SizedBox(
                              width: artSize,
                              height: artSize - 18,
                              child: SonaArtwork(
                                url: track.artworkUrl,
                                width: artSize,
                                height: artSize - 18,
                                isThumbnail: true,
                                cacheDimension: 226,
                                placeholder: _ArtPlaceholder(accent: accent),
                              ),
                            ),
                            if (isPlaying)
                              Positioned(
                                right: 6,
                                bottom: 6,
                                child: Container(
                                  padding: const EdgeInsets.all(5),
                                  decoration: BoxDecoration(
                                    color: accent,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.graphic_eq_rounded,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 7, 8, 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: isHeadunit ? 13.5 : 12.5,
                                  fontWeight: isPlaying
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: isPlaying ? accent : null,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                track.artist,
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
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ArtPlaceholder extends StatelessWidget {
  const _ArtPlaceholder({required this.accent});
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: accent.withValues(alpha: 0.14),
      alignment: Alignment.center,
      child: Icon(Icons.music_note_rounded, size: 32, color: accent),
    );
  }
}

/// Vertical recommendations section backed by [recommendationsProvider].
class RecommendationsSection extends ConsumerWidget {
  const RecommendationsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recAsync = ref.watch(recommendationsProvider);
    final handler = ref.read(audioHandlerProvider);
    final currentKey =
        ref.watch(playbackSnapshotProvider).value?.currentTrack?.key;
    final downloads = ref.watch(downloadsProvider).value ?? const [];
    final downloadedKeys = downloads
        .where((d) => d.status == DownloadStatus.completed)
        .map((d) => d.trackId)
        .toSet();

    void refresh() {
      ref.read(recommendationServiceProvider).clearCache();
      ref.read(recommendationRefreshTickProvider.notifier).bump();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
          child: F1SectionHeader(
            title: 'Recommended',
            subtitle: recAsync.value?.subtitle ?? 'Discovering picks...',
            trailing: IconButton(
              tooltip: 'Refresh recommendations',
              icon: const Icon(Icons.refresh_rounded, size: 20),
              onPressed: refresh,
            ),
          ),
        ),
        recAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
          ),
          error: (e, _) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Could not load recommendations right now.',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
                TextButton(onPressed: refresh, child: const Text('RETRY')),
              ],
            ),
          ),
          data: (bundle) {
            if (bundle.isEmpty) {
              return Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Play a track or search above to personalize recommendations.',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                    TextButton(onPressed: refresh, child: const Text('RETRY')),
                  ],
                ),
              );
            }
            return Column(
              children: [
                for (var i = 0; i < bundle.tracks.length; i++)
                  TrackTile(
                    track: bundle.tracks[i],
                    isPlaying: currentKey == bundle.tracks[i].key,
                    isDownloaded: downloadedKeys.contains(bundle.tracks[i].key),
                    onTap: () =>
                        handler.playTracks(bundle.tracks, startIndex: i),
                    trailing: _RecommendationMenuButton(track: bundle.tracks[i]),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _RecommendationMenuButton extends ConsumerWidget {
  const _RecommendationMenuButton({required this.track});
  final Track track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert_rounded, size: 19),
      onSelected: (value) async {
        final db = ref.read(databaseServiceProvider);
        switch (value) {
          case 'next':
            await ref.read(audioHandlerProvider).playNext(track);
            break;
          case 'queue':
            await ref.read(audioHandlerProvider).enqueueTrack(track);
            break;
          case 'playlist':
            if (context.mounted) await AddToPlaylistSheet.show(context, track);
            break;
          case 'like':
            await db.toggleFavorite(track);
            break;
          case 'download':
            await ref.read(downloadManagerProvider).enqueue(track);
            break;
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'next', child: Text('Play next')),
        PopupMenuItem(value: 'queue', child: Text('Add to queue')),
        PopupMenuItem(value: 'playlist', child: Text('Add to playlist')),
        PopupMenuItem(value: 'like', child: Text('Toggle favorite')),
        PopupMenuItem(value: 'download', child: Text('Download offline')),
      ],
    );
  }
}
