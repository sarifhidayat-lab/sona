import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/download_item.dart';
import '../../models/track.dart';
import '../../state/providers.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/discovery_feed.dart';
import '../widgets/f1_widgets.dart';
import '../widgets/glass_surface.dart';
import '../widgets/headunit_layout.dart';
import '../widgets/track_tile.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  MusicSource? _filter;
  bool _loading = false;
  String? _error;
  List<Track> _results = const [];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _runSearch([String? overrideQuery]) async {
    final q = (overrideQuery ?? _controller.text).trim();
    if (q.isEmpty) return;
    if (overrideQuery != null) {
      _controller.text = q;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final resolver = ref.read(trackResolverProvider);
      if (!resolver.isSupportedUrl(q)) {
        await ref.read(databaseServiceProvider).recordSearchQuery(q);
      }
      final bundle = await resolver.search(q, filter: _filter, limit: 20);
      if (!mounted) return;
      setState(() {
        _results = bundle.tracks;
        _error = bundle.tracks.isEmpty && bundle.errors.isNotEmpty
            ? bundle.errors.join('\n')
            : null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final handler = ref.watch(audioHandlerProvider);
    final downloads = ref.watch(downloadsProvider).value ?? const [];
    final downloadedKeys = downloads
        .where((d) => d.status == DownloadStatus.completed)
        .map((d) => d.trackId)
        .toSet();
    final snap = ref.watch(playbackSnapshotProvider).value;
    final history = ref.watch(searchHistoryProvider).value ?? const [];
    final playHistory = ref.watch(historyProvider).value ?? const [];
    final isHeadunit = HeadunitLayout.isHeadunit(context);
    final bottomPad = isHeadunit ? 24.0 : 180.0;

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 14, 10),
            child: F1SectionHeader(
              title: 'Sona',
              subtitle: 'Lossless • YT Music • SoundCloud • Drive',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Open local audio/video file',
                    icon: const Icon(Icons.audio_file_outlined),
                    onPressed: () async {
                      final local = await ref
                          .read(localMediaProvider)
                          .pickLocalFiles();
                      if (local.isNotEmpty) {
                        await handler.playTracks(local);
                      }
                    },
                  ),
                  if (_results.length > 1)
                    TextButton.icon(
                      onPressed: () => ref
                          .read(downloadManagerProvider)
                          .enqueueAll(_results),
                      icon: const Icon(Icons.download_rounded, size: 17),
                      label: const Text('SAVE ALL'),
                    ),
                ],
              ),
            ),
          ),
          GlassSurface(
            margin: const EdgeInsets.symmetric(horizontal: 14),
            borderRadius: 10,
            accentStripe: true,
            padding: EdgeInsets.symmetric(
              horizontal: 12,
              vertical: isHeadunit ? 8 : 3,
            ),
            child: Row(
              children: [
                const Icon(Icons.search_rounded, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _runSearch(),
                    decoration: const InputDecoration(
                      hintText: 'Search or paste YT / SC / Drive link',
                      border: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _controller,
                  builder: (_, val, _) => val.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 18),
                          onPressed: () {
                            _controller.clear();
                            setState(() {
                              _results = const [];
                              _error = null;
                            });
                          },
                        )
                      : const SizedBox.shrink(),
                ),
                IconButton(
                  icon: const Icon(Icons.arrow_forward_rounded, size: 20),
                  onPressed: _runSearch,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                _FilterPill(
                  label: 'ALL',
                  selected: _filter == null,
                  onTap: () {
                    setState(() => _filter = null);
                    if (_controller.text.trim().isNotEmpty) _runSearch();
                  },
                ),
                _FilterPill(
                  label: 'YOUTUBE MUSIC',
                  selected: _filter == MusicSource.youtubeMusic,
                  onTap: () {
                    setState(() => _filter = MusicSource.youtubeMusic);
                    if (_controller.text.trim().isNotEmpty) _runSearch();
                  },
                ),
                _FilterPill(
                  label: 'SOUNDCLOUD',
                  selected: _filter == MusicSource.soundCloud,
                  onTap: () {
                    setState(() => _filter = MusicSource.soundCloud);
                    if (_controller.text.trim().isNotEmpty) _runSearch();
                  },
                ),
                _FilterPill(
                  label: 'GOOGLE DRIVE',
                  selected: _filter == MusicSource.googleDrive,
                  onTap: () {
                    setState(() => _filter = MusicSource.googleDrive);
                    if (_controller.text.trim().isNotEmpty) _runSearch();
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (_loading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(_error!, textAlign: TextAlign.center),
                ),
              ),
            )
          else if (_results.isEmpty)
            Expanded(
              child: ListView(
                padding: EdgeInsets.only(top: 4, bottom: bottomPad),
                children: [
                  if (history.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: F1SectionHeader(
                        title: 'Recent Searches',
                        trailing: TextButton(
                          onPressed: () => ref
                              .read(databaseServiceProvider)
                              .clearSearchHistory(),
                          child: const Text('CLEAR'),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: history.map((q) {
                          return InputChip(
                            label: Text(q),
                            onPressed: () => _runSearch(q),
                            onDeleted: () => ref
                                .read(databaseServiceProvider)
                                .removeSearchQuery(q),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (playHistory.isNotEmpty) ...[
                    LastPlayedStrip(tracks: playHistory),
                    const SizedBox(height: 4),
                  ],
                  const RecommendationsSection(),
                ],
              ),
            )
          else
            Expanded(
              child: ListView.builder(
                padding: EdgeInsets.only(bottom: bottomPad),
                itemCount: _results.length,
                itemBuilder: (context, index) {
                  final track = _results[index];
                  return TrackTile(
                    track: track,
                    isPlaying: snap?.currentTrack?.key == track.key,
                    isDownloaded: downloadedKeys.contains(track.key),
                    onTap: () => handler.playTracks(_results, startIndex: index),
                    trailing: _TrackMenuButton(track: track),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isHeadunit = HeadunitLayout.isHeadunit(context);
    final accent = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.symmetric(
            horizontal: isHeadunit ? 16 : 12,
            vertical: isHeadunit ? 11 : 6,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: selected
                ? accent
                : (isDark
                    ? const Color(0xFF171A21)
                    : Colors.white.withValues(alpha: 0.80)),
            border: Border.all(
              color: selected
                  ? accent
                  : (isDark
                      ? Colors.white.withValues(alpha: 0.14)
                      : Colors.black.withValues(alpha: 0.10)),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: isHeadunit ? 12.5 : 11,
              letterSpacing: 0.8,
              fontWeight: FontWeight.w800,
              color: selected ? Colors.white : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _TrackMenuButton extends ConsumerWidget {
  const _TrackMenuButton({required this.track});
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
