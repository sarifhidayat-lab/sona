import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/providers.dart';
import 'glass_surface.dart';
import 'track_tile.dart';

class QueueSheet extends ConsumerWidget {
  const QueueSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => const QueueSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapAsync = ref.watch(playbackSnapshotProvider);
    final handler = ref.watch(audioHandlerProvider);
    final snap = snapAsync.value ?? handler.snapshot;

    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.35,
      maxChildSize: 0.9,
      builder: (context, controller) => GlassSurface(
        borderRadius: 28,
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          children: [
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 6),
              child: Row(
                children: [
                  Text(
                    'Up Next (${snap.queue.length})',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const Spacer(),
                  if (snap.queue.isNotEmpty)
                    TextButton(
                      onPressed: () {
                        handler.clearQueue();
                        Navigator.pop(context);
                      },
                      child: const Text('Clear'),
                    ),
                ],
              ),
            ),
            Expanded(
              child: snap.queue.isEmpty
                  ? const Center(child: Text('Queue is empty'))
                  : ListView.builder(
                      controller: controller,
                      itemCount: snap.queue.length,
                      itemBuilder: (context, index) {
                        final track = snap.queue[index];
                        return TrackTile(
                          track: track,
                          isPlaying: index == snap.currentIndex,
                          onTap: () => handler.playTracks(
                            snap.queue,
                            startIndex: index,
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () => handler.removeFromQueue(index),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
