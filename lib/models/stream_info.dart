enum QualityTier { low, medium, high }

class StreamInfo {
  const StreamInfo({
    required this.url,
    this.headers,
    this.isHls = false,
    required this.bitrate,
    required this.container,
    required this.codec,
    required this.expiresAt,
  });

  final Uri url;
  final Map<String, String>? headers;
  final bool isHls;

  /// Approximate bitrate in kbps (0 if unknown, e.g., Drive lossless/unprobed).
  final int bitrate;

  /// File container extension without leading dot: m4a, webm, mp3, flac, etc.
  final String container;

  /// Human-readable codec label: AAC, Opus, MP3, FLAC, etc.
  final String codec;

  final DateTime expiresAt;

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  String get label =>
      bitrate > 0 ? '$codec • $bitrate kbps' : codec.toUpperCase();
}

/// All available audio tiers resolved once per track so adaptive quality
/// switching needs no redundant network extraction.
class StreamTiers {
  const StreamTiers({
    required this.low,
    required this.medium,
    required this.high,
  });

  final StreamInfo low;
  final StreamInfo medium;
  final StreamInfo high;

  factory StreamTiers.single(StreamInfo info) => StreamTiers(
        low: info,
        medium: info,
        high: info,
      );

  factory StreamTiers.fromSortedAscending(List<StreamInfo> sorted) {
    assert(sorted.isNotEmpty, 'StreamTiers requires at least one stream');
    if (sorted.length == 1) return StreamTiers.single(sorted.first);
    if (sorted.length == 2) {
      return StreamTiers(
        low: sorted.first,
        medium: sorted.last,
        high: sorted.last,
      );
    }
    return StreamTiers(
      low: sorted.first,
      medium: sorted[sorted.length ~/ 2],
      high: sorted.last,
    );
  }

  StreamInfo forTier(QualityTier tier) => switch (tier) {
        QualityTier.low => low,
        QualityTier.medium => medium,
        QualityTier.high => high,
      };

  bool get isExpired => high.isExpired;

  bool get hasMultipleTiers => low.url != high.url;
}
