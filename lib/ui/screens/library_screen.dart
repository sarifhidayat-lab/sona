import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/playlist.dart';
import '../../models/track.dart';
import '../../state/providers.dart';
import '../widgets/track_tile.dart';

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  int _section = 0; // 0: Favorites, 1: Playlists, 2: Recent

  Future<void> _createPlaylistDialog() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('New Playlist'),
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
    controller.dispose();
    if (name != null && name.isNotEmpty) {
      await ref.read(databaseServiceProvider).createPlaylist(name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final favorites = ref.watch(favoritesProvider).value ?? const [];
    final playlists = ref.watch(playlistsProvider).value ?? const [];
    final history = ref.watch(historyProvider).value ?? const [];
    final handler = ref.watch(audioHandlerProvider);

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
            child: Row(
              children: [
                Text('Library', style: Theme.of(context).textTheme.titleLarge),
                const Spacer(),
                IconButton(
                  tooltip: 'New playlist',
                  icon: const Icon(Icons.add_rounded),
                  onPressed: _createPlaylistDialog,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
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
          const SizedBox(height: 10),
          Expanded(
            child: switch (_section) {
              0 => _TrackListView(
                  tracks: favorites,
                  emptyLabel: 'No favorites yet.',
                  onPlay: (i) => handler.playTracks(favorites, startIndex: i),
                ),
              1 => _PlaylistsView(playlists: playlists),
              _ => _TrackListView(
                  tracks: history,
                  emptyLabel: 'No listening history yet.',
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
  });

  final List<Track> tracks;
  final String emptyLabel;
  final void Function(int index) onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (tracks.isEmpty) {
      return Center(child: Text(emptyLabel));
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 180),
      itemCount: tracks.length,
      itemBuilder: (context, index) => TrackTile(
        track: tracks[index],
        onTap: () => onPlay(index),
        trailing: IconButton(
          icon: const Icon(Icons.download_rounded, size: 19),
          onPressed: () =>
              ref.read(downloadManagerProvider).enqueue(tracks[index]),
        ),
      ),
    );
  }
}

class _PlaylistsView extends ConsumerWidget {
  const _PlaylistsView({required this.playlists});
  final List<UserPlaylist> playlists;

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
          elevation: 0,
          margin: const EdgeInsets.symmetric(vertical: 4),
          child: ListTile(
            leading: const Icon(Icons.queue_music_rounded),
            title: Text(pl.name),
            subtitle: Text('${pl.trackCount} tracks'),
            onTap: () async {
              final tracks = await db.getPlaylistTracks(pl.id);
              if (tracks.isNotEmpty) await handler.playTracks(tracks);
            },
            trailing: PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'download') {
                  final tracks = await db.getPlaylistTracks(pl.id);
                  await ref.read(downloadManagerProvider).enqueueAll(tracks);
                } else if (v == 'delete') {
                  await db.deletePlaylist(pl.id);
                }
              },
              itemBuilder: (_) => const [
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
