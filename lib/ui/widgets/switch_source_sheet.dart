import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/track.dart';
import '../../state/providers.dart';
import 'f1_widgets.dart';
import 'glass_surface.dart';
import 'track_tile.dart';

/// Manual source switcher (YouTube Music <-> SoundCloud) so the user stays in
/// complete control without silent automatic fallback.
class SwitchSourceSheet extends ConsumerStatefulWidget {
  const SwitchSourceSheet({
    super.key,
    required this.track,
    required this.queueIndex,
  });

  final Track track;
  final int queueIndex;

  static Future<void> show(
    BuildContext context, {
    required Track track,
    required int queueIndex,
  }) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => SwitchSourceSheet(
        track: track,
        queueIndex: queueIndex,
      ),
    );
  }

  @override
  ConsumerState<SwitchSourceSheet> createState() => _SwitchSourceSheetState();
}

class _SwitchSourceSheetState extends ConsumerState<SwitchSourceSheet> {
  late MusicSource _targetSource;
  bool _loading = true;
  String? _error;
  List<Track> _candidates = const [];

  @override
  void initState() {
    super.initState();
    _targetSource = widget.track.source == MusicSource.youtubeMusic
        ? MusicSource.soundCloud
        : MusicSource.youtubeMusic;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final matches = await ref.read(trackResolverProvider).findAlternatives(
            widget.track,
            targetSource: _targetSource,
            limit: 10,
          );
      if (!mounted) return;
      setState(() {
        _candidates = matches;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final handler = ref.read(audioHandlerProvider);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: GlassSurface(
          borderRadius: 12,
          accentStripe: true,
          showCarbonWeave: true,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.65,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                F1SectionHeader(
                  title: 'Switch Source',
                  subtitle: '${widget.track.artist} • ${widget.track.title}',
                ),
                const SizedBox(height: 12),
                SegmentedButton<MusicSource>(
                  segments: const [
                    ButtonSegment(
                      value: MusicSource.youtubeMusic,
                      label: Text('YouTube Music'),
                    ),
                    ButtonSegment(
                      value: MusicSource.soundCloud,
                      label: Text('SoundCloud'),
                    ),
                  ],
                  selected: {_targetSource},
                  onSelectionChanged: (s) {
                    setState(() => _targetSource = s.first);
                    _load();
                  },
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _error != null
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(_error!, textAlign: TextAlign.center),
                                  const SizedBox(height: 8),
                                  TextButton(
                                    onPressed: _load,
                                    child: const Text('Retry'),
                                  ),
                                ],
                              ),
                            )
                          : _candidates.isEmpty
                              ? const Center(
                                  child: Text('No matching tracks found.'),
                                )
                              : ListView.builder(
                                  itemCount: _candidates.length,
                                  itemBuilder: (context, index) {
                                    final alt = _candidates[index];
                                    return TrackTile(
                                      track: alt,
                                      onTap: () async {
                                        Navigator.pop(context);
                                        await handler.replaceTrackAt(
                                          widget.queueIndex,
                                          alt,
                                        );
                                      },
                                      trailing: const Icon(
                                        Icons.swap_horiz_rounded,
                                        size: 20,
                                      ),
                                    );
                                  },
                                ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
