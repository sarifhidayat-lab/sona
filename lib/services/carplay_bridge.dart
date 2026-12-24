import 'dart:async';
import 'dart:io';

import 'package:flutter_carplay/flutter_carplay.dart';

import '../models/download_item.dart';
import '../models/track.dart';
import 'app_audio_handler.dart';
import 'database_service.dart';

/// Native Apple CarPlay bridge strictly guarded to iOS only so it never
/// conflicts with `audio_service`'s Android Auto `MediaBrowserService`.
class CarPlayBridge {
  CarPlayBridge({
    required DatabaseService db,
    required AppAudioHandler audioHandler,
  })  : _db = db,
        _audioHandler = audioHandler;

  final DatabaseService _db;
  final AppAudioHandler _audioHandler;
  StreamSubscription<void>? _dbSub;

  void init() {
    if (!Platform.isIOS) return;
    unawaited(_syncRoot());
    _dbSub = _db.changes.listen((_) => unawaited(_syncRoot()));
  }

  Future<void> _syncRoot() async {
    if (!Platform.isIOS) return;
    try {
      final favorites = await _db.getFavorites();
      final downloads = (await _db.getAllDownloads())
          .where((d) => d.status == DownloadStatus.completed)
          .map((d) => d.track)
          .toList();
      final recent = await _db.getHistory(limit: 25);

      await FlutterCarplay.setRootTemplate(
        rootTemplate: CPTabBarTemplate(
          templates: [
            _buildTrackListTemplate('Favorites', favorites),
            _buildTrackListTemplate('Downloads', downloads),
            _buildTrackListTemplate('Recent', recent),
          ],
        ),
        animated: false,
      );
    } catch (_) {
      // Safe no-op when CarPlay display is not attached.
    }
  }

  CPListTemplate _buildTrackListTemplate(String title, List<Track> tracks) {
    return CPListTemplate(
      title: title,
      systemIcon: switch (title) {
        'Favorites' => 'heart.fill',
        'Downloads' => 'arrow.down.circle.fill',
        _ => 'clock.fill',
      },
      sections: [
        CPListSection(
          items: tracks
              .asMap()
              .entries
              .map(
                (entry) => CPListItem(
                  text: entry.value.title,
                  detailText: entry.value.artist,
                  onPress: (complete, _) async {
                    await _audioHandler.playTracks(
                      tracks,
                      startIndex: entry.key,
                    );
                    await FlutterCarplay.showSharedNowPlaying(animated: true);
                    complete();
                  },
                ),
              )
              .toList(),
        ),
      ],
    );
  }

  void dispose() {
    _dbSub?.cancel();
  }
}
