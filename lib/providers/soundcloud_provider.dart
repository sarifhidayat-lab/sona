import 'package:soundcloud_explode_dart/soundcloud_explode_dart.dart' as sc;

import '../models/stream_info.dart';
import '../models/track.dart';
import 'music_provider.dart';

class SoundCloudProvider implements MusicProvider {
  SoundCloudProvider({sc.SoundcloudClient? client})
      : _client = client ?? sc.SoundcloudClient();

  sc.SoundcloudClient _client;

  @override
  MusicSource get source => MusicSource.soundCloud;

  @override
  bool canHandleUrl(String url) {
    final lower = url.toLowerCase();
    return lower.contains('soundcloud.com/') ||
        lower.contains('on.soundcloud.com/');
  }

  @override
  Future<List<Track>> search(String query, {int limit = 20}) async {
    return _withClientRefresh(() async {
      final results = <Track>[];
      await for (final batch in _client.search(
        query,
        searchFilter: sc.SearchFilter.tracks,
        limit: limit,
      )) {
        for (final item in batch) {
          if (item is sc.TrackSearchResult) {
            results.add(_trackToModel(
              id: item.id,
              title: item.title,
              artist: item.user.username,
              durationMs: item.fullDuration > 0
                  ? item.fullDuration
                  : item.duration,
              artworkUrl: item.artworkUrl?.toString(),
              permalinkUrl: item.permalinkUrl.toString(),
            ));
          }
          if (results.length >= limit) break;
        }
        if (results.length >= limit) break;
      }
      return results;
    });
  }

  @override
  Future<List<Track>> importFromUrl(String url) async {
    final trimmed = url.trim();
    return _withClientRefresh(() async {
      if (trimmed.contains('/sets/')) {
        final playlist = await _client.playlists.getByUrl(trimmed);
        final tracks = await _client.playlists.getTracks(playlist.id).toList();
        final out = <Track>[];
        for (final batch in tracks) {
          for (final t in batch) {
            out.add(_trackToModel(
              id: t.id,
              title: t.title,
              artist: t.user.username,
              durationMs: t.fullDuration > 0 ? t.fullDuration : t.duration,
              artworkUrl: t.artworkUrl?.toString(),
              permalinkUrl: t.permalinkUrl.toString(),
            ));
          }
        }
        return out;
      }

      final t = await _client.tracks.getByUrl(trimmed);
      return [
        _trackToModel(
          id: t.id,
          title: t.title,
          artist: t.user.username,
          durationMs: t.fullDuration > 0 ? t.fullDuration : t.duration,
          artworkUrl: t.artworkUrl?.toString(),
          permalinkUrl: t.permalinkUrl.toString(),
        ),
      ];
    });
  }

  @override
  Future<StreamTiers> resolveStreamTiers(String trackId) async {
    final numericId = int.tryParse(trackId);
    if (numericId == null) {
      throw ArgumentError('Invalid SoundCloud track ID: $trackId');
    }

    return _withClientRefresh(() async {
      final streams = await _client.tracks.getStreams(numericId);
      final fullStreams = streams.where((s) => !s.isSnipped).toList();
      final usable = fullStreams.isNotEmpty ? fullStreams : streams;
      if (usable.isEmpty) {
        throw StateError('No playable streams for SoundCloud track $trackId');
      }

      final expiresAt = DateTime.now().add(const Duration(minutes: 45));
      final mapped = usable.map((s) {
        final isHls = s.protocol.toLowerCase().contains('hls');
        final isHq = s.quality == sc.Quality.highQuality;
        final lowerContainer = s.container.toLowerCase();
        final isOpus =
            lowerContainer.contains('ogg') || lowerContainer.contains('opus');
        final isMp4 =
            lowerContainer.contains('mp4') || lowerContainer.contains('aac');
        return StreamInfo(
          url: Uri.parse(s.url),
          isHls: isHls,
          bitrate: isHq ? 256 : (isMp4 ? 160 : (isOpus ? 64 : 128)),
          container: isMp4 ? 'm4a' : (isOpus ? 'opus' : 'mp3'),
          codec: isMp4 ? 'AAC' : (isOpus ? 'Opus' : 'MP3'),
          expiresAt: expiresAt,
        );
      }).toList()
        ..sort((a, b) {
          // Prefer progressive over HLS at equal bitrate for easier downloads.
          final bitCmp = a.bitrate.compareTo(b.bitrate);
          if (bitCmp != 0) return bitCmp;
          if (a.isHls == b.isHls) return 0;
          return a.isHls ? -1 : 1;
        });

      return StreamTiers.fromSortedAscending(mapped);
    });
  }

  /// Automatically recreates the client once to refresh SoundCloud's dynamic
  /// public `client_id` if an expired/rotated ID triggers 401/403.
  Future<T> _withClientRefresh<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('401') || msg.contains('403')) {
        _client = sc.SoundcloudClient();
        return await action();
      }
      rethrow;
    }
  }

  Track _trackToModel({
    required int id,
    required String title,
    required String artist,
    required double durationMs,
    required String? artworkUrl,
    required String permalinkUrl,
  }) {
    final hiResArt = artworkUrl?.replaceAll('-large.', '-t500x500.');
    return Track(
      id: id.toString(),
      source: MusicSource.soundCloud,
      title: title,
      artist: artist,
      duration: Duration(milliseconds: durationMs.round()),
      artworkUrl: hiResArt,
      sourceUrl: permalinkUrl,
    );
  }
}
