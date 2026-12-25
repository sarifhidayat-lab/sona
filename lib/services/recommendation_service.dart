import '../models/track.dart';
import '../providers/youtube_music_provider.dart';

class RecommendationBundle {
  const RecommendationBundle({
    required this.subtitle,
    required this.tracks,
    this.seedKey,
  });

  final String subtitle;
  final List<Track> tracks;
  final String? seedKey;

  bool get isEmpty => tracks.isEmpty;
}

/// Zero-login recommendation engine seeded from the user's most recently played
/// or favorited track, with artist search and cold-start trending fallbacks.
class RecommendationService {
  RecommendationService(
    this._youtube, {
    Duration cacheTtl = const Duration(minutes: 15),
  }) : _cacheTtl = cacheTtl;

  final YouTubeMusicProvider _youtube;
  final Duration _cacheTtl;

  RecommendationBundle? _cached;
  String? _cachedSeedKey;
  DateTime? _cachedAt;

  Future<RecommendationBundle> getRecommendations({
    required List<Track> history,
    required List<Track> favorites,
    bool forceRefresh = false,
    int limit = 15,
  }) async {
    final seed = history.isNotEmpty
        ? history.first
        : (favorites.isNotEmpty ? favorites.first : null);
    final seedKey = seed?.key ?? '__trending__';

    if (!forceRefresh &&
        _cached != null &&
        _cachedSeedKey == seedKey &&
        _cachedAt != null &&
        DateTime.now().difference(_cachedAt!) < _cacheTtl) {
      return _cached!;
    }

    List<Track> raw = const [];
    var subtitle = 'Popular picks • No login required';

    if (seed != null && seed.source == MusicSource.youtubeMusic) {
      try {
        final upNext =
            await _youtube.getUpNextRecommendations(seed.id, limit: limit);
        if (upNext.isNotEmpty) {
          raw = upNext;
          subtitle = 'Based on ${seed.title}';
        }
      } catch (_) {}
    }

    if (raw.isEmpty &&
        seed != null &&
        seed.artist.trim().isNotEmpty &&
        seed.artist.toLowerCase() != 'unknown artist') {
      try {
        final byArtist = await _youtube.search(seed.artist, limit: limit);
        if (byArtist.isNotEmpty) {
          raw = byArtist;
          subtitle = 'More like ${seed.artist}';
        }
      } catch (_) {}
    }

    if (raw.isEmpty) {
      try {
        raw = await _youtube.getTrendingPicks(limit: limit);
        subtitle = 'Popular picks • No login required';
      } catch (_) {}
    }

    final seen = <String>{if (seed != null) seed.key};
    final deduped = <Track>[];
    for (final t in raw) {
      if (seen.add(t.key)) {
        deduped.add(t);
        if (deduped.length >= limit) break;
      }
    }

    final bundle = RecommendationBundle(
      subtitle: subtitle,
      tracks: deduped,
      seedKey: seedKey,
    );
    _cached = bundle;
    _cachedSeedKey = seedKey;
    _cachedAt = DateTime.now();
    return bundle;
  }

  void clearCache() {
    _cached = null;
    _cachedSeedKey = null;
    _cachedAt = null;
  }
}
