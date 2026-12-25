class LrcLine {
  const LrcLine({
    required this.timestamp,
    required this.text,
  });

  final Duration timestamp;
  final String text;
}

class TrackLyrics {
  const TrackLyrics({
    this.syncedLines = const [],
    this.plainLyrics,
    this.syncedLrc,
    this.isInstrumental = false,
  });

  final List<LrcLine> syncedLines;
  final String? plainLyrics;
  final String? syncedLrc;
  final bool isInstrumental;

  bool get hasSynced => syncedLines.isNotEmpty;
  bool get hasPlain => plainLyrics != null && plainLyrics!.trim().isNotEmpty;
  bool get isEmpty => !isInstrumental && !hasSynced && !hasPlain;

  static final RegExp _tagPattern = RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');

  /// Parses standard LRC format supporting `[mm:ss.xx]`, `[mm:ss.xxx]`, and
  /// multi-timestamp lines such as `[00:12.00][01:02.50]Chorus`.
  static List<LrcLine> parseLrc(String raw) {
    final result = <LrcLine>[];
    for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
      final matches = _tagPattern.allMatches(rawLine).toList();
      if (matches.isEmpty) continue;

      final text = rawLine.replaceAll(_tagPattern, '').trim();
      for (final m in matches) {
        final minutes = int.tryParse(m.group(1) ?? '0') ?? 0;
        final seconds = int.tryParse(m.group(2) ?? '0') ?? 0;
        final fracRaw = m.group(3) ?? '0';
        final millis = switch (fracRaw.length) {
          1 => (int.tryParse(fracRaw) ?? 0) * 100,
          2 => (int.tryParse(fracRaw) ?? 0) * 10,
          _ => int.tryParse(fracRaw.substring(0, 3)) ?? 0,
        };
        final ts = Duration(
          minutes: minutes,
          seconds: seconds,
          milliseconds: millis,
        );
        result.add(LrcLine(timestamp: ts, text: text));
      }
    }
    result.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return result;
  }

  /// Returns the index of the active synced line for [position] using binary
  /// search, or -1 if before the first timestamp.
  int activeLineIndex(Duration position) {
    if (syncedLines.isEmpty) return -1;
    if (position < syncedLines.first.timestamp) return -1;

    var low = 0;
    var high = syncedLines.length - 1;
    var ans = 0;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (syncedLines[mid].timestamp <= position) {
        ans = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return ans;
  }
}
