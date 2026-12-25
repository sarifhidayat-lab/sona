import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/download_item.dart';
import '../../state/providers.dart';
import '../widgets/f1_widgets.dart';

class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(downloadsProvider).value ?? const [];
    final dm = ref.watch(downloadManagerProvider);
    final handler = ref.watch(audioHandlerProvider);
    final accent = Theme.of(context).colorScheme.primary;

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
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: F1SectionHeader(
              title: 'Offline Downloads',
              trailing: F1TelemetryBadge(
                label: '${totalMb.toStringAsFixed(1)} MB',
                icon: Icons.sd_storage_outlined,
              ),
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
                        horizontal: 4,
                        vertical: 6,
                      ),
                      child: F1SectionHeader(title: 'Queue (${active.length})'),
                    ),
                    ...active.map((item) => Card(
                          child: ListTile(
                            title: Text(
                              item.track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.status == DownloadStatus.failed
                                      ? 'FAILED: ${item.error ?? "error"}'
                                      : '${item.status.name.toUpperCase()} • ${(item.progress * 100).round()}%',
                                ),
                                if (item.status == DownloadStatus.downloading)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: F1TelemetryProgressBar(
                                      progress: item.progress,
                                      segments: 20,
                                      height: 3.5,
                                      accentColor: accent,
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
                        horizontal: 4,
                        vertical: 6,
                      ),
                      child: F1SectionHeader(
                        title: 'Offline (${completed.length})',
                      ),
                    ),
                    ...completed.asMap().entries.map((entry) {
                      final item = entry.value;
                      final tracks = completed.map((e) => e.track).toList();
                      return Card(
                        child: ListTile(
                          leading: Icon(
                            Icons.offline_pin_rounded,
                            color: accent,
                          ),
                          title: Text(
                            item.track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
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
