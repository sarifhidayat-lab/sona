import 'dart:io';

import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    hide StreamInfo;

import '../models/stream_info.dart';
import '../models/track.dart';
import 'music_provider.dart';

class YouTubeMusicProvider implements MusicProvider {
  YouTubeMusicProvider({YoutubeExplode? client})
      : _yt = client ?? YoutubeExplode();

  final YoutubeExplode _yt;

  @override
  MusicSource get source => MusicSource.youtubeMusic;

  @override
  bool canHandleUrl(String url) {
    final lower = url.toLowerCase();
    return lower.contains('youtube.com/') ||
        lower.contains('youtu.be/') ||
        lower.contains('music.youtube.com/');
  }

  @override
  Future<List<Track>> search(String query, {int limit = 20}) async {
    final results = await _yt.search.search(query);
    return results.take(limit).map(_videoToTrack).toList();
  }

  @override
  Future<List<Track>> importFromUrl(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return const [];

    // Playlist import
    if (uri.queryParameters.containsKey('list')) {
      final listId = uri.queryParameters['list']!;
      final videos = await _yt.playlists.getVideos(listId).toList();
      return videos.map(_videoToTrack).toList();
    }

    // Single video / YT Music track
    final video = await _yt.videos.get(url.trim());
    return [_videoToTrack(video)];
  }

  @override
  Future<StreamTiers> resolveStreamTiers(String trackId) async {
    // Retry once on transient signature/403 issues.
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final manifest = await _yt.videos.streamsClient.getManifest(trackId);
        final audioOnly = manifest.audioOnly.toList();
        if (audioOnly.isEmpty) {
          throw StateError('No audio-only streams available for $trackId');
        }

        // On iOS prefer mp4/AAC strictly for native AVPlayer compatibility.
        // On Android allow both mp4/AAC and webm/Opus for highest quality.
        List<AudioOnlyStreamInfo> candidates;
        if (Platform.isIOS) {
          final mp4Only = audioOnly
              .where((s) => s.container.name.toLowerCase() == 'mp4')
              .toList();
          candidates = mp4Only.isNotEmpty ? mp4Only : audioOnly;
        } else {
          candidates = audioOnly;
        }

        candidates.sort(
          (a, b) => a.bitrate.bitsPerSecond.compareTo(b.bitrate.bitsPerSecond),
        );

        final expiresAt = DateTime.now().add(const Duration(hours: 2));
        final infos = candidates.map((s) {
          final rawContainer = s.container.name.toLowerCase();
          final isMp4 = rawContainer == 'mp4';
          return StreamInfo(
            url: s.url,
            headers: const {
              'User-Agent':
                  'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36',
            },
            isHls: false,
            bitrate: (s.bitrate.bitsPerSecond / 1000).round(),
            container: isMp4 ? 'm4a' : rawContainer,
            codec: isMp4 ? 'AAC' : 'Opus',
            expiresAt: expiresAt,
          );
        }).toList();

        return StreamTiers.fromSortedAscending(infos);
      } catch (e) {
        lastError = e;
      }
    }
    throw lastError ?? StateError('Failed to resolve YouTube stream: $trackId');
  }

  Track _videoToTrack(Video video) {
    final artwork = video.thumbnails.highResUrl.isNotEmpty
        ? video.thumbnails.highResUrl
        : video.thumbnails.mediumResUrl;
    return Track(
      id: video.id.value,
      source: MusicSource.youtubeMusic,
      title: video.title,
      artist: video.author,
      duration: video.duration ?? Duration.zero,
      artworkUrl: artwork,
      sourceUrl: video.url,
    );
  }

  void dispose() => _yt.close();
}
