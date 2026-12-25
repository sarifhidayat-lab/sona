import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/download_item.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../../state/providers.dart';
import '../widgets/f1_widgets.dart';
import '../widgets/track_tile.dart';

class PlaylistDetailScreen extends ConsumerStatefulWidget {
  const PlaylistDetailScreen({super.key, required this.playlist});

  final UserPlaylist playlist;

  static Future<void> open(BuildContext context, UserPlaylist playlist) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlaylistDetailScreen(playlist: playlist),
      ),
    );
  }

  @override
  ConsumerState<PlaylistDetailScreen> createState() =>
      _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends ConsumerState<PlaylistDetailScreen> {
  late String _name;

  @override
  void initState() {
    super.initState();
    _name = widget.playlist.name;
  }

  Future<void> _renameDialog() async {
    final controller = TextEditingController(text: _name);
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
    if (next != null && next.isNotEmpty && next != _name) {
      await ref
          .read(databaseServiceProvider)
          .renamePlaylist(widget.playlist.id, next);
      if (mounted) setState(() => _name = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tracksAsync = ref.watch(playlistTracksProvider(widget.playlist.id));
    final tracks = tracksAsync.value ?? const <Track>[];
    final handler = ref.watch(audioHandlerProvider);
    final snap = ref.watch(playbackSnapshotProvider).value;
    final downloads = ref.watch(downloadsProvider).value ?? const [];
    final downloadedKeys = downloads
        .where((d) => d.status == DownloadStatus.completed)
        .map((d) => d.trackId)
        .toSet();
    final db = ref.read(databaseServiceProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(_name.toUpperCase()),
        actions: [
          IconButton(
            tooltip: 'Rename playlist',
            icon: const Icon(Icons.edit_outlined),
            onPressed: _renameDialog,
          ),
          if (tracks.isNotEmpty)
            IconButton(
              tooltip: 'Download all',
              icon: const Icon(Icons.download_rounded),
              onPressed: () async {
                await ref.read(downloadManagerProvider).enqueueAll(tracks);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Queued ${tracks.length} tracks')),
                );
              },
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
            child: Row(
              children: [
                F1TelemetryBadge(
                  label: '${tracks.length} tracks',
                  icon: Icons.queue_music_rounded,
                ),
                const Spacer(),
                if (tracks.isNotEmpty) ...[
                  FilledButton.icon(
                    onPressed: () => handler.playTracks(tracks, shuffle: false),
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: const Text('PLAY'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: () => handler.playTracks(tracks, shuffle: true),
                    icon: const Icon(Icons.shuffle_rounded, size: 18),
                    label: const Text('SHUFFLE'),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: tracks.isEmpty
                ? const Center(
                    child: Text(
                      'No tracks in this playlist yet.\nAdd tracks from Search or Now Playing.',
                      textAlign: TextAlign.center,
                    ),
                  )
                : ReorderableListView.builder(
                    padding: const EdgeInsets.only(bottom: 40),
                    itemCount: tracks.length,
                    onReorder: (oldIndex, newIndex) async {
                      var target = newIndex;
                      if (target > oldIndex) target--;
                      final reordered = List<Track>.from(tracks);
                      final moved = reordered.removeAt(oldIndex);
                      reordered.insert(target, moved);
                      await db.reorderPlaylistTracks(
                        widget.playlist.id,
                        reordered.map((t) => t.key).toList(),
                      );
                    },
                    itemBuilder: (context, index) {
                      final track = tracks[index];
                      return TrackTile(
                        key: ValueKey(track.key),
                        track: track,
                        isPlaying: snap?.currentTrack?.key == track.key,
                        isDownloaded: downloadedKeys.contains(track.key),
                        leading: ReorderableDragStartListener(
                          index: index,
                          child: const Icon(
                            Icons.drag_indicator_rounded,
                            size: 18,
                          ),
                        ),
                        onTap: () =>
                            handler.playTracks(tracks, startIndex: index),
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
                              case 'download':
                                await ref
                                    .read(downloadManagerProvider)
                                    .enqueue(track);
                                break;
                              case 'remove':
                                await db.removeTrackFromPlaylist(
                                  widget.playlist.id,
                                  track.key,
                                );
                                break;
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'next',
                              child: Text('Play next'),
                            ),
                            PopupMenuItem(
                              value: 'queue',
                              child: Text('Add to queue'),
                            ),
                            PopupMenuItem(
                              value: 'download',
                              child: Text('Download offline'),
                            ),
                            PopupMenuItem(
                              value: 'remove',
                              child: Text('Remove from playlist'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
