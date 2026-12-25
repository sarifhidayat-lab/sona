import 'dart:async';

import '../core/track_matcher.dart';
import '../models/stream_info.dart';
import '../models/track.dart';
import '../providers/google_drive_provider.dart';
import '../providers/music_provider.dart';
import '../providers/soundcloud_provider.dart';
import '../providers/youtube_music_provider.dart';

class SearchBundle {
  const SearchBundle({
    required this.tracks,
    this.errors = const [],
  });

  final List<Track> tracks;
  final List<String> errors;
}

class _CachedTiers {
  const _CachedTiers(this.tiers, this.cachedAt);
  final StreamTiers tiers;
  final DateTime cachedAt;
  bool get isFresh =>
      !tiers.isExpired &&
      DateTime.now().difference(cachedAt) < const Duration(minutes: 10);
}

class TrackResolver {
  TrackResolver({
    YouTubeMusicProvider? youtube,
    SoundCloudProvider? soundCloud,
    GoogleDriveProvider? googleDrive,
  })  : youtube = youtube ?? YouTubeMusicProvider(),
        soundCloud = soundCloud ?? SoundCloudProvider(),
        googleDrive = googleDrive ?? GoogleDriveProvider();

  final YouTubeMusicProvider youtube;
  final SoundCloudProvider soundCloud;
  final GoogleDriveProvider googleDrive;

  final Map<String, _CachedTiers> _cache = {};

  MusicProvider _providerFor(MusicSource source) => switch (source) {
        MusicSource.youtubeMusic => youtube,
        MusicSource.soundCloud => soundCloud,
        MusicSource.googleDrive => googleDrive,
        MusicSource.local => youtube,
      };

  bool isSupportedUrl(String input) {
    final trimmed = input.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return false;
    }
    return youtube.canHandleUrl(trimmed) ||
        soundCloud.canHandleUrl(trimmed) ||
        googleDrive.canHandleUrl(trimmed);
  }

  Future<List<Track>> importFromUrl(String url) async {
    final trimmed = url.trim();
    if (youtube.canHandleUrl(trimmed)) return youtube.importFromUrl(trimmed);
    if (soundCloud.canHandleUrl(trimmed)) {
      return soundCloud.importFromUrl(trimmed);
    }
    if (googleDrive.canHandleUrl(trimmed)) {
      return googleDrive.importFromUrl(trimmed);
    }
    throw ArgumentError('Unsupported URL: $trimmed');
  }

  /// Parallel unified search with partial-failure resilience.
  Future<SearchBundle> search(
    String query, {
    MusicSource? filter,
    int limit = 20,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const SearchBundle(tracks: []);

    if (isSupportedUrl(trimmed)) {
      final imported = await importFromUrl(trimmed);
      return SearchBundle(tracks: imported);
    }

    final providers = filter != null
        ? [_providerFor(filter)]
        : [youtube, soundCloud];

    final errors = <String>[];
    final results = await Future.wait(
      providers.map((p) async {
        try {
          return await p
              .search(trimmed, limit: limit)
              .timeout(const Duration(seconds: 12));
        } catch (e) {
          errors.add('${p.source.label}: $e');
          return const <Track>[];
        }
      }),
    );

    // Interleave results when searching multiple sources so both appear early.
    final merged = <Track>[];
    if (results.length == 1) {
      merged.addAll(results.first);
    } else {
      final maxLen = results.fold<int>(
        0,
        (prev, list) => list.length > prev ? list.length : prev,
      );
      for (var i = 0; i < maxLen; i++) {
        for (final list in results) {
          if (i < list.length) merged.add(list[i]);
        }
      }
    }

    return SearchBundle(tracks: merged, errors: errors);
  }

  Future<StreamTiers> resolveStreamTiers(
    Track track, {
    bool forceRefresh = false,
  }) async {
    final key = track.key;
    if (!forceRefresh) {
      final cached = _cache[key];
      if (cached != null && cached.isFresh) {
        return cached.tiers;
      }
    }

    final tiers = await _providerFor(track.source).resolveStreamTiers(track.id);
    _cache[key] = _CachedTiers(tiers, DateTime.now());
    return tiers;
  }

  /// Searches [targetSource] for manual source switching alternatives ranked
  /// by [TrackMatcher] similarity.
  Future<List<Track>> findAlternatives(
    Track sourceTrack, {
    required MusicSource targetSource,
    int limit = 8,
  }) async {
    final query = '${sourceTrack.artist} ${sourceTrack.title}'.trim();
    if (query.isEmpty) return const [];
    final provider = _providerFor(targetSource);
    final candidates = await provider
        .search(query, limit: limit)
        .timeout(const Duration(seconds: 10));
    if (candidates.isEmpty) return const [];

    final scored = candidates
        .map((c) => (track: c, score: TrackMatcher.score(sourceTrack, c)))
        .toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    return scored.map((e) => e.track).toList();
  }

  void clearCache() => _cache.clear();

  void dispose() => youtube.dispose();
}
