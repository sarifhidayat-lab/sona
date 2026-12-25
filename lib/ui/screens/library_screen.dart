import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/playlist.dart';
import '../../models/track.dart';
import '../../state/providers.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/discovery_feed.dart';
import '../widgets/f1_widgets.dart';
import '../widgets/glass_surface.dart';
import '../widgets/headunit_layout.dart';
import '../widgets/track_tile.dart';
import 'playlist_detail_screen.dart';

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  int _section = 0; // 0: Favorites, 1: Playlists, 2: Recent
  final TextEditingController _filterController = TextEditingController();
  String _filterQuery = '';

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  Future<void> _createPlaylistDialog() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('NEW PLAYLIST'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Playlist name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 350), controller.dispose),
    );
    if (name != null && name.isNotEmpty) {
      await ref.read(databaseServiceProvider).createPlaylist(name);
      if (mounted) setState(() => _section = 1);
    }
  }

  List<Track> _filterTracks(List<Track> tracks) {
    final q = _filterQuery.trim().toLowerCase();
    if (q.isEmpty) return tracks;
    return tracks
        .where(
          (t) =>
              t.title.toLowerCase().contains(q) ||
              t.artist.toLowerCase().contains(q),
        )
        .toList();
  }

  List<UserPlaylist> _filterPlaylists(List<UserPlaylist> playlists) {
    final q = _filterQuery.trim().toLowerCase();
    if (q.isEmpty) return playlists;
    return playlists
        .where((pl) => pl.name.toLowerCase().contains(q))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final favorites =
        _filterTracks(ref.watch(favoritesProvider).value ?? const []);
    final playlists =
        _filterPlaylists(ref.watch(playlistsProvider).value ?? const []);
    final history =
        _filterTracks(ref.watch(historyProvider).value ?? const []);
    final handler = ref.watch(audioHandlerProvider);

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
            child: F1SectionHeader(
              title: 'Library',
              trailing: IconButton(
                tooltip: 'New playlist',
                icon: const Icon(Icons.add_rounded),
                onPressed: _createPlaylistDialog,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('Favorites')),
                  ButtonSegment(value: 1, label: Text('Playlists')),
                  ButtonSegment(value: 2, label: Text('Recent')),
                ],
                selected: {_section},
                onSelectionChanged: (s) => setState(() => _section = s.first),
              ),
            ),
          ),
          const SizedBox(height: 8),
          GlassSurface(
            margin: const EdgeInsets.symmetric(horizontal: 14),
            borderRadius: 10,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            child: Row(
              children: [
                const Icon(Icons.filter_list_rounded, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _filterController,
                    onChanged: (v) => setState(() => _filterQuery = v),
                    decoration: const InputDecoration(
                      hintText: 'Filter library...',
                      border: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
                if (_filterQuery.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.clear_rounded, size: 16),
                    onPressed: () {
                      _filterController.clear();
                      setState(() => _filterQuery = '');
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: switch (_section) {
              0 => _TrackListView(
                  tracks: favorites,
                  emptyLabel: _filterQuery.isEmpty
                      ? 'No favorites yet — explore picks below.'
                      : 'No matching favorites.',
                  showDiscovery: _filterQuery.isEmpty,
                  lastPlayed: history,
                  onPlay: (i) => handler.playTracks(favorites, startIndex: i),
                ),
              1 => _PlaylistsView(playlists: playlists),
              _ => _TrackListView(
                  tracks: history,
                  emptyLabel: _filterQuery.isEmpty
                      ? 'No listening history yet — start with these picks.'
                      : 'No matching history.',
                  showDiscovery: _filterQuery.isEmpty,
                  onPlay: (i) => handler.playTracks(history, startIndex: i),
                ),
            },
          ),
        ],
      ),
    );
  }
}

class _TrackListView extends ConsumerWidget {
  const _TrackListView({
    required this.tracks,
    required this.emptyLabel,
    required this.onPlay,
    this.showDiscovery = false,
    this.lastPlayed = const [],
  });

  final List<Track> tracks;
  final String emptyLabel;
  final void Function(int index) onPlay;
  final bool showDiscovery;
  final List<Track> lastPlayed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bottomPad = HeadunitLayout.isHeadunit(context) ? 24.0 : 180.0;
    if (tracks.isEmpty) {
      if (!showDiscovery) {
        return Center(child: Text(emptyLabel));
      }
      return ListView(
        padding: EdgeInsets.only(top: 6, bottom: bottomPad),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Text(
              emptyLabel,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          if (lastPlayed.isNotEmpty) ...[
            LastPlayedStrip(tracks: lastPlayed),
            const SizedBox(height: 4),
          ],
          const RecommendationsSection(),
        ],
      );
    }
    final handler = ref.read(audioHandlerProvider);
    final snap = ref.watch(playbackSnapshotProvider).value;

    return ListView.builder(
      padding: EdgeInsets.only(bottom: bottomPad),
      itemCount: tracks.length,
      itemBuilder: (context, index) {
        final track = tracks[index];
        return TrackTile(
          track: track,
          isPlaying: snap?.currentTrack?.key == track.key,
          onTap: () => onPlay(index),
          trailing: PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded, size: 19),
            onSelected: (v) async {
              switch (v) {
                case 'next':
                  await handler.playNext(track);
                  break;
                case 'queue':
                  await handler.enqueueTrack(track);
                  break;
                case 'playlist':
                  if (context.mounted) {
                    await AddToPlaylistSheet.show(context, track);
                  }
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
              PopupMenuItem(value: 'download', child: Text('Download offline')),
            ],
          ),
        );
      },
    );
  }
}

class _PlaylistsView extends ConsumerWidget {
  const _PlaylistsView({required this.playlists});
  final List<UserPlaylist> playlists;

  Future<void> _renamePlaylist(
    BuildContext context,
    WidgetRef ref,
    UserPlaylist pl,
  ) async {
    final controller = TextEditingController(text: pl.name);
    final next = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('RENAME PLAYLIST'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Playlist name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 350), controller.dispose),
    );
    if (next != null && next.isNotEmpty) {
      await ref.read(databaseServiceProvider).renamePlaylist(pl.id, next);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (playlists.isEmpty) {
      return const Center(child: Text('Tap + to create your first playlist.'));
    }
    final db = ref.read(databaseServiceProvider);
    final handler = ref.read(audioHandlerProvider);

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 180),
      itemCount: playlists.length,
      itemBuilder: (context, index) {
        final pl = playlists[index];
        return Card(
          margin: const EdgeInsets.symmetric(vertical: 4),
          child: ListTile(
            leading: Icon(
              Icons.queue_music_rounded,
              color: Theme.of(context).colorScheme.primary,
            ),
            title: Text(
              pl.name,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text('${pl.trackCount} tracks'),
            onTap: () => PlaylistDetailScreen.open(context, pl),
            trailing: PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'play') {
                  final tracks = await db.getPlaylistTracks(pl.id);
                  if (tracks.isNotEmpty) await handler.playTracks(tracks);
                } else if (v == 'rename') {
                  if (context.mounted) await _renamePlaylist(context, ref, pl);
                } else if (v == 'download') {
                  final tracks = await db.getPlaylistTracks(pl.id);
                  await ref.read(downloadManagerProvider).enqueueAll(tracks);
                } else if (v == 'delete') {
                  await db.deletePlaylist(pl.id);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'play', child: Text('Play all')),
                PopupMenuItem(value: 'rename', child: Text('Rename')),
                PopupMenuItem(value: 'download', child: Text('Download all')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ),
        );
      },
    );
  }
}
