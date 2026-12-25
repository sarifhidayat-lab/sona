import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/download_item.dart';
import '../../models/track.dart';
import '../../state/providers.dart';
import '../widgets/f1_widgets.dart';
import '../widgets/headunit_layout.dart';
import '../widgets/sona_artwork.dart';

class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(downloadsProvider).value ?? const [];
    final dm = ref.watch(downloadManagerProvider);
    final handler = ref.watch(audioHandlerProvider);
    final currentKey =
        ref.watch(playbackSnapshotProvider).value?.currentTrack?.key;
    final accent = Theme.of(context).colorScheme.primary;
    final isHeadunit = HeadunitLayout.isHeadunit(context);
    final bottomPad = isHeadunit ? 24.0 : 180.0;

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
                padding: EdgeInsets.fromLTRB(14, 6, 14, bottomPad),
                children: [
                  if (active.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 6,
                      ),
                      child: F1SectionHeader(
                        title: 'Queue (${active.length})',
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton.icon(
                              onPressed: dm.pauseAll,
                              icon: const Icon(Icons.pause_rounded, size: 16),
                              label: const Text('Pause'),
                            ),
                            TextButton.icon(
                              onPressed: dm.resumeAll,
                              icon: const Icon(
                                Icons.play_arrow_rounded,
                                size: 16,
                              ),
                              label: const Text('Resume'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    ...active.map((item) => Card(
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            leading: _OfflineThumb(
                              url: item.track.artworkUrl,
                              accent: accent,
                              completed: false,
                            ),
                            title: Text(
                              item.track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 2),
                                _TrackMetaRow(
                                  track: item.track,
                                  extra: item.status == DownloadStatus.failed
                                      ? 'FAILED: ${item.error ?? "error"}'
                                      : '${item.status.name.toUpperCase()} • ${(item.progress * 100).round()}%'
                                          '${item.bytesReceived > 0 ? " • ${(item.bytesReceived / 1024).round()} KB" : ""}',
                                ),
                                if (item.status == DownloadStatus.downloading ||
                                    item.status == DownloadStatus.paused)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: F1TelemetryProgressBar(
                                      progress: item.progress,
                                      segments: 20,
                                      height: 3.5,
                                      accentColor: item.status ==
                                              DownloadStatus.paused
                                          ? Colors.amber
                                          : accent,
                                    ),
                                  ),
                              ],
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (item.status == DownloadStatus.downloading ||
                                    item.status == DownloadStatus.queued)
                                  IconButton.filledTonal(
                                    tooltip: 'Pause',
                                    constraints: BoxConstraints(
                                      minWidth: isHeadunit ? 48 : 40,
                                      minHeight: isHeadunit ? 48 : 40,
                                    ),
                                    icon: const Icon(Icons.pause_rounded),
                                    onPressed: () => dm.pause(item.trackId),
                                  )
                                else if (item.status == DownloadStatus.paused ||
                                    item.status == DownloadStatus.failed)
                                  IconButton.filledTonal(
                                    tooltip: 'Resume',
                                    constraints: BoxConstraints(
                                      minWidth: isHeadunit ? 48 : 40,
                                      minHeight: isHeadunit ? 48 : 40,
                                    ),
                                    icon: const Icon(Icons.play_arrow_rounded),
                                    onPressed: () => dm.resume(item.trackId),
                                  ),
                                const SizedBox(width: 6),
                                IconButton.filledTonal(
                                  tooltip: 'Delete',
                                  constraints: BoxConstraints(
                                    minWidth: isHeadunit ? 48 : 40,
                                    minHeight: isHeadunit ? 48 : 40,
                                  ),
                                  icon: const Icon(Icons.delete_outline_rounded),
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
                      final isPlaying = currentKey == item.track.key;
                      final formatMeta = '${item.format.toUpperCase()}'
                          '${item.bitrate > 0 ? " • ${item.bitrate} kbps" : ""}'
                          '${item.upgradePending ? " • Upgrade pending" : ""}';
                      return Card(
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          leading: _OfflineThumb(
                            url: item.track.artworkUrl,
                            accent: accent,
                            completed: true,
                          ),
                          title: Text(
                            item.track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: isPlaying ? accent : null,
                            ),
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: _TrackMetaRow(
                              track: item.track,
                              extra: formatMeta,
                            ),
                          ),
                          onTap: () => handler.playTracks(
                            tracks,
                            startIndex: entry.key,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (item.track.duration > Duration.zero)
                                Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: Text(
                                    _fmtDur(item.track.duration),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                  ),
                                ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline_rounded),
                                onPressed: () => dm.delete(item.trackId),
                              ),
                            ],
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

String _fmtDur(Duration d) {
  final m = d.inMinutes;
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$m:$s';
}

class _OfflineThumb extends StatelessWidget {
  const _OfflineThumb({
    required this.url,
    required this.accent,
    required this.completed,
  });

  final String? url;
  final Color accent;
  final bool completed;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 48,
            height: 48,
            child: SonaArtwork(
              url: url,
              width: 48,
              height: 48,
              isThumbnail: true,
              cacheDimension: 120,
            ),
          ),
        ),
        if (completed)
          Positioned(
            right: -3,
            bottom: -3,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: Theme.of(context).scaffoldBackgroundColor,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.offline_pin_rounded,
                size: 14,
                color: accent,
              ),
            ),
          ),
      ],
    );
  }
}

class _TrackMetaRow extends StatelessWidget {
  const _TrackMetaRow({
    required this.track,
    required this.extra,
  });

  final Track track;
  final String extra;

  @override
  Widget build(BuildContext context) {
    final badgeColor = switch (track.source) {
      MusicSource.youtubeMusic => const Color(0xFFE10600),
      MusicSource.soundCloud => const Color(0xFFFF8000),
      MusicSource.googleDrive => const Color(0xFF229971),
      MusicSource.local => const Color(0xFF00D2BE),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: badgeColor.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: badgeColor.withValues(alpha: 0.35),
                  width: 0.7,
                ),
              ),
              child: Text(
                track.source.badge.toUpperCase(),
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w900,
                  color: badgeColor,
                  letterSpacing: 0.6,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                track.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontSize: 12.5,
                    ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          extra,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 11,
              ),
        ),
      ],
    );
  }
}
