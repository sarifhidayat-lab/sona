import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/download_item.dart';
import '../../state/providers.dart';
import '../theme.dart';

class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(downloadsProvider).value ?? const [];
    final dm = ref.watch(downloadManagerProvider);
    final handler = ref.watch(audioHandlerProvider);

    final active = items
        .where((i) => i.status != DownloadStatus.completed)
        .toList();
    final completed = items
        .where((i) => i.status == DownloadStatus.completed)
        .toList();

    final totalMb = completed.fold<int>(0, (s, i) => s + i.bytesReceived) /
        (1024 * 1024);

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
            child: Row(
              children: [
                Text('Downloads', style: Theme.of(context).textTheme.titleLarge),
                const Spacer(),
                Text(
                  '${totalMb.toStringAsFixed(1)} MB offline',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
          if (items.isEmpty)
            const Expanded(
              child: Center(
                child: Text(
                  'Downloaded tracks appear in\nMusic/Sona (Android) or Files → Sona (iOS).',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          else
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 180),
                children: [
                  if (active.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Text(
                        'Queue (${active.length})',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    ...active.map((item) => Card(
                          elevation: 0,
                          child: ListTile(
                            title: Text(
                              item.track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.status == DownloadStatus.failed
                                      ? 'Failed: ${item.error ?? "error"}'
                                      : '${item.status.name.toUpperCase()} • ${(item.progress * 100).round()}%',
                                ),
                                if (item.status == DownloadStatus.downloading)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: LinearProgressIndicator(
                                      value: item.progress > 0
                                          ? item.progress
                                          : null,
                                    ),
                                  ),
                              ],
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (item.status == DownloadStatus.downloading)
                                  IconButton(
                                    icon: const Icon(Icons.pause_rounded),
                                    onPressed: () => dm.pause(item.trackId),
                                  )
                                else if (item.status == DownloadStatus.paused ||
                                    item.status == DownloadStatus.failed)
                                  IconButton(
                                    icon: const Icon(Icons.play_arrow_rounded),
                                    onPressed: () => dm.resume(item.trackId),
                                  ),
                                IconButton(
                                  icon: const Icon(Icons.close_rounded),
                                  onPressed: () => dm.cancel(item.trackId),
                                ),
                              ],
                            ),
                          ),
                        )),
                    const SizedBox(height: 12),
                  ],
                  if (completed.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Text(
                        'Offline (${completed.length})',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    ...completed.asMap().entries.map((entry) {
                      final item = entry.value;
                      final tracks = completed.map((e) => e.track).toList();
                      return Card(
                        elevation: 0,
                        child: ListTile(
                          leading: const Icon(
                            Icons.offline_pin_rounded,
                            color: SonaTheme.accent,
                          ),
                          title: Text(
                            item.track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${item.format.toUpperCase()}'
                            '${item.bitrate > 0 ? " • ${item.bitrate} kbps" : ""}'
                            '${item.upgradePending ? " • Upgrade pending" : ""}',
                          ),
                          onTap: () => handler.playTracks(
                            tracks,
                            startIndex: entry.key,
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline_rounded),
                            onPressed: () => dm.delete(item.trackId),
                          ),
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
