import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/providers.dart';
import 'f1_widgets.dart';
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
      initialChildSize: 0.65,
      minChildSize: 0.38,
      maxChildSize: 0.92,
      builder: (context, controller) => GlassSurface(
        borderRadius: 12,
        accentStripe: true,
        showCarbonWeave: true,
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          children: [
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
              child: F1SectionHeader(
                title: 'Up Next (${snap.queue.length})',
                subtitle: 'Drag handle to reorder queue',
                trailing: snap.queue.isNotEmpty
                    ? TextButton(
                        onPressed: () {
                          handler.clearQueue();
                          Navigator.pop(context);
                        },
                        child: const Text('CLEAR'),
                      )
                    : null,
              ),
            ),
            Expanded(
              child: snap.queue.isEmpty
                  ? const Center(child: Text('Queue is empty'))
                  : ReorderableListView.builder(
                      scrollController: controller,
                      itemCount: snap.queue.length,
                      onReorder: handler.reorderQueue,
                      itemBuilder: (context, index) {
                        final track = snap.queue[index];
                        return TrackTile(
                          key: ValueKey('${track.key}_$index'),
                          track: track,
                          isPlaying: index == snap.currentIndex,
                          leading: ReorderableDragStartListener(
                            index: index,
                            child: const Icon(
                              Icons.drag_indicator_rounded,
                              size: 18,
                            ),
                          ),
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
