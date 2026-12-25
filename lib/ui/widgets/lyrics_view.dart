import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/lyrics.dart';
import '../../models/track.dart';
import '../../state/providers.dart';
import 'glass_surface.dart';

/// Auto-scrolling synced LRC & plain lyrics deck for NowPlayingScreen.
class LyricsView extends ConsumerStatefulWidget {
  const LyricsView({
    super.key,
    required this.track,
    required this.position,
    required this.onSeek,
  });

  final Track track;
  final Duration position;
  final ValueChanged<Duration> onSeek;

  @override
  ConsumerState<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends ConsumerState<LyricsView> {
  final ScrollController _scroll = ScrollController();
  int _lastActiveIndex = -1;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToActive(int index) {
    if (index < 0 || index == _lastActiveIndex) return;
    _lastActiveIndex = index;
    if (!_scroll.hasClients) return;
    final target = (index * 46.0 - 90.0).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    _scroll.animateTo(
      target,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final lyricsAsync = ref.watch(trackLyricsProvider(widget.track));
    final accent = Theme.of(context).colorScheme.primary;

    return GlassSurface(
      borderRadius: 12,
      showCarbonWeave: true,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: lyricsAsync.when(
        loading: () => const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(strokeWidth: 2),
              SizedBox(height: 10),
              Text('LOADING TELEMETRY LYRICS...'),
            ],
          ),
        ),
        error: (_, _) => _emptyState(context, accent),
        data: (lyrics) {
          if (lyrics == null || lyrics.isEmpty) {
            return _emptyState(context, accent);
          }
          if (lyrics.isInstrumental) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.piano_rounded, size: 36),
                  SizedBox(height: 8),
                  Text(
                    'INSTRUMENTAL TRACK',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                ],
              ),
            );
          }
          if (lyrics.hasSynced) {
            return _buildSynced(context, lyrics, accent);
          }
          return SingleChildScrollView(
            child: Text(
              lyrics.plainLyrics ?? '',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontSize: 15,
                    height: 1.65,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSynced(BuildContext context, TrackLyrics lyrics, Color accent) {
    final activeIdx = lyrics.activeLineIndex(widget.position);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToActive(activeIdx);
    });

    return ListView.builder(
      controller: _scroll,
      itemCount: lyrics.syncedLines.length,
      itemBuilder: (context, i) {
        final line = lyrics.syncedLines[i];
        final isActive = i == activeIdx;
        final isPast = activeIdx >= 0 && i < activeIdx;
        return InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => widget.onSeek(line.timestamp),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
            decoration: BoxDecoration(
              border: isActive
                  ? Border(left: BorderSide(color: accent, width: 3))
                  : null,
            ),
            child: Text(
              line.text.isEmpty ? '• • •' : line.text,
              style: TextStyle(
                fontSize: isActive ? 17 : 14.5,
                fontWeight: isActive ? FontWeight.w800 : FontWeight.w500,
                color: isActive
                    ? accent
                    : Theme.of(context).colorScheme.onSurface.withValues(
                          alpha: isPast ? 0.45 : 0.72,
                        ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _emptyState(BuildContext context, Color accent) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.lyrics_outlined, size: 34),
          const SizedBox(height: 8),
          const Text(
            'NO LYRICS FOUND',
            style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.1),
          ),
          const SizedBox(height: 10),
          TextButton.icon(
            onPressed: () => ref.invalidate(trackLyricsProvider(widget.track)),
            icon: Icon(Icons.refresh_rounded, size: 18, color: accent),
            label: Text('Retry', style: TextStyle(color: accent)),
          ),
        ],
      ),
    );
  }
}
