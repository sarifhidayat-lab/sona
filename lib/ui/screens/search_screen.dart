import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/download_item.dart';
import '../../models/track.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../widgets/glass_surface.dart';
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

  Future<void> _runSearch() async {
    final q = _controller.text.trim();
    if (q.isEmpty) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final resolver = ref.read(trackResolverProvider);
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

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
            child: Row(
              children: [
                Text('Sona', style: Theme.of(context).textTheme.titleLarge),
                const Spacer(),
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
                    onPressed: () =>
                        ref.read(downloadManagerProvider).enqueueAll(_results),
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: const Text('Save all'),
                  ),
              ],
            ),
          ),
          GlassSurface(
            margin: const EdgeInsets.symmetric(horizontal: 14),
            borderRadius: 24,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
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
                if (_controller.text.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.clear_rounded, size: 18),
                    onPressed: () {
                      _controller.clear();
                      setState(() {
                        _results = const [];
                        _error = null;
                      });
                    },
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
                  label: 'All',
                  selected: _filter == null,
                  onTap: () {
                    setState(() => _filter = null);
                    if (_controller.text.trim().isNotEmpty) _runSearch();
                  },
                ),
                _FilterPill(
                  label: 'YouTube Music',
                  selected: _filter == MusicSource.youtubeMusic,
                  onTap: () {
                    setState(() => _filter = MusicSource.youtubeMusic);
                    if (_controller.text.trim().isNotEmpty) _runSearch();
                  },
                ),
                _FilterPill(
                  label: 'SoundCloud',
                  selected: _filter == MusicSource.soundCloud,
                  onTap: () {
                    setState(() => _filter = MusicSource.soundCloud);
                    if (_controller.text.trim().isNotEmpty) _runSearch();
                  },
                ),
                _FilterPill(
                  label: 'Google Drive',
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
            const Expanded(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'No login needed.\nSearch YouTube Music & SoundCloud,\nor paste any YT, SoundCloud, or Drive link.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            )
          else
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 180),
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
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: selected
                ? SonaTheme.accent
                : (isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.white.withValues(alpha: 0.72)),
            border: Border.all(
              color: selected
                  ? Colors.transparent
                  : (isDark
                      ? Colors.white.withValues(alpha: 0.12)
                      : Colors.black.withValues(alpha: 0.06)),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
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
          case 'queue':
            await ref.read(audioHandlerProvider).enqueueTrack(track);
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
        PopupMenuItem(value: 'queue', child: Text('Add to queue')),
        PopupMenuItem(value: 'like', child: Text('Toggle favorite')),
        PopupMenuItem(value: 'download', child: Text('Download offline')),
      ],
    );
  }
}
