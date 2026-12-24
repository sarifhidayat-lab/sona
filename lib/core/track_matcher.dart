import '../models/track.dart';

class TrackMatchResult {
  const TrackMatchResult({required this.track, required this.score});
  final Track track;
  final double score;
}

/// Deterministic scorer used for cross-source fallback (e.g., YouTube HTTP 403
/// -> matching SoundCloud track).
class TrackMatcher {
  static final RegExp _noisePattern = RegExp(
    r'\((?:official\s*(?:music\s*)?(?:video|audio|lyric(?:s)?|visualizer|mv)|'
    r'lyric(?:s)?|audio|hd|4k|hq|explicit|remaster(?:ed)?(?:\s*\d{4})?)\)|'
    r'\[(?:official\s*(?:music\s*)?(?:video|audio|lyric(?:s)?|visualizer|mv)|'
    r'lyric(?:s)?|audio|hd|4k|hq|explicit|remaster(?:ed)?(?:\s*\d{4})?)\]',
    caseSensitive: false,
  );

  static final RegExp _nonAlnum = RegExp(r'[^\w\s]+');
  static final RegExp _multiSpace = RegExp(r'\s+');

  static const List<String> _penaltyTerms = [
    'cover',
    'slowed',
    'reverb',
    'nightcore',
    '8d',
    '1 hour',
    '10 hour',
    'karaoke',
    'instrumental',
    'live',
  ];

  static String normalize(String input) {
    return input
        .toLowerCase()
        .replaceAll(_noisePattern, ' ')
        .replaceAll(_nonAlnum, ' ')
        .replaceAll(_multiSpace, ' ')
        .trim();
  }

  /// Scores [candidate] against [target] on a 0..100 scale (before penalties).
  static double score(Track target, Track candidate) {
    final tTitle = normalize(target.title);
    final cTitle = normalize(candidate.title);
    final tArtist = normalize(target.artist);
    final cArtist = normalize(candidate.artist);

    // Title similarity: 0..50 points
    final titleSim = _tokenJaccard(tTitle, cTitle);
    double total = titleSim * 50.0;

    // Exact or containment boost for title
    if (cTitle == tTitle && tTitle.isNotEmpty) {
      total = 50.0;
    } else if (tTitle.isNotEmpty &&
        (cTitle.contains(tTitle) || tTitle.contains(cTitle))) {
      total = total.clamp(35.0, 50.0);
    }

    // Artist similarity: 0..30 points (checks candidate artist and title)
    final artistSim = _tokenJaccard(tArtist, cArtist);
    double artistPts = artistSim * 30.0;
    if (tArtist.isNotEmpty &&
        (cArtist.contains(tArtist) || cTitle.contains(tArtist))) {
      artistPts = artistPts.clamp(22.0, 30.0);
    }
    total += artistPts;

    // Duration delta: 0..20 points
    if (target.duration > Duration.zero && candidate.duration > Duration.zero) {
      final deltaSec =
          (target.duration.inSeconds - candidate.duration.inSeconds).abs();
      if (deltaSec <= 2) {
        total += 20;
      } else if (deltaSec <= 5) {
        total += 16;
      } else if (deltaSec <= 10) {
        total += 10;
      } else if (deltaSec <= 20) {
        total += 4;
      } else if (deltaSec > 60) {
        total -= 20;
      }
    }

    // Penalties for unwanted variants unless present in original target
    final targetFull = '${target.title} ${target.artist}'.toLowerCase();
    final candFull = candidate.title.toLowerCase();
    for (final term in _penaltyTerms) {
      if (candFull.contains(term) && !targetFull.contains(term)) {
        total -= 25;
      }
    }

    return total.clamp(0.0, 100.0);
  }

  static TrackMatchResult? pickBest(
    Track target,
    List<Track> candidates, {
    double minScore = 50.0,
  }) {
    TrackMatchResult? best;
    for (final c in candidates) {
      final s = score(target, c);
      if (s >= minScore && (best == null || s > best.score)) {
        best = TrackMatchResult(track: c, score: s);
      }
    }
    return best;
  }

  static double _tokenJaccard(String a, String b) {
    if (a.isEmpty || b.isEmpty) return 0;
    final setA = a.split(' ').where((w) => w.isNotEmpty).toSet();
    final setB = b.split(' ').where((w) => w.isNotEmpty).toSet();
    if (setA.isEmpty || setB.isEmpty) return 0;
    final intersection = setA.intersection(setB).length;
    final union = setA.union(setB).length;
    return union == 0 ? 0 : intersection / union;
  }
}
