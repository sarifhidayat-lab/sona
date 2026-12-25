import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/lyrics.dart';
import '../models/track.dart';
import 'database_service.dart';

/// Fetches synced LRC and plain lyrics from LRCLIB (no login / no API key)
/// with local SQLite caching so repeat plays work offline.
class LyricsService {
  LyricsService(this._db, {http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  final DatabaseService _db;
  final http.Client _http;

  static final RegExp _noisePattern = RegExp(
    r'\s*[\(\[](?:official\s*(?:music\s*)?video|official\s*audio|lyrics?|lyric\s*video|hd|hq|4k|audio|visualizer|mv|remastered(?:\s*\d{4})?)[\)\]]',
    caseSensitive: false,
  );
  static final RegExp _featPattern = RegExp(
    r'\s+(?:feat\.?|ft\.?|featuring)\s+.*$',
    caseSensitive: false,
  );

  static String cleanQueryText(String input) {
    return input
        .replaceAll(_noisePattern, '')
        .replaceAll(_featPattern, '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Future<TrackLyrics?> getLyrics(Track track, {bool forceRefresh = false}) async {
    if (!forceRefresh) {
      final cached = await _db.getCachedLyrics(track.key);
      if (cached != null) return cached;
    }

    final cleanTitle = cleanQueryText(track.title);
    final cleanArtist = cleanQueryText(
      track.artist.replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), ''),
    );

    TrackLyrics? fetched;
    try {
      fetched = await _fetchExact(
        title: cleanTitle,
        artist: cleanArtist,
        durationSec: track.duration.inSeconds,
      );
      fetched ??= await _fetchSearch(
        query: '$cleanArtist $cleanTitle'.trim(),
        durationSec: track.duration.inSeconds,
      );
    } catch (_) {
      return null;
    }

    if (fetched != null) {
      await _db.cacheLyrics(track.key, fetched);
    }
    return fetched;
  }

  Future<TrackLyrics?> _fetchExact({
    required String title,
    required String artist,
    required int durationSec,
  }) async {
    if (title.isEmpty) return null;
    final params = <String, String>{
      'track_name': title,
      if (artist.isNotEmpty) 'artist_name': artist,
      if (durationSec > 0) 'duration': durationSec.toString(),
    };
    final uri = Uri.https('lrclib.net', '/api/get', params);
    final resp = await _http.get(
      uri,
      headers: const {'User-Agent': 'Sona/1.2.0 (https://github.com/sarifhidayat-lab/sona)'},
    ).timeout(const Duration(seconds: 8));

    if (resp.statusCode != 200) return null;
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    return _parseResponse(data);
  }

  Future<TrackLyrics?> _fetchSearch({
    required String query,
    required int durationSec,
  }) async {
    if (query.isEmpty) return null;
    final uri = Uri.https('lrclib.net', '/api/search', {'q': query});
    final resp = await _http.get(
      uri,
      headers: const {'User-Agent': 'Sona/1.2.0 (https://github.com/sarifhidayat-lab/sona)'},
    ).timeout(const Duration(seconds: 8));

    if (resp.statusCode != 200) return null;
    final list = jsonDecode(resp.body) as List<dynamic>;
    if (list.isEmpty) return null;

    // Prefer entries with synced lyrics and closest duration.
    Map<String, dynamic>? best;
    var bestScore = -1e9;
    for (final raw in list.take(8)) {
      final item = Map<String, dynamic>.from(raw as Map);
      final hasSynced = (item['syncedLyrics'] as String?)?.trim().isNotEmpty == true;
      final hasPlain = (item['plainLyrics'] as String?)?.trim().isNotEmpty == true;
      final instrumental = (item['instrumental'] as bool?) ?? false;
      if (!hasSynced && !hasPlain && !instrumental) continue;

      var score = hasSynced ? 100.0 : (hasPlain ? 40.0 : 10.0);
      if (durationSec > 0 && item['duration'] is num) {
        final diff = ((item['duration'] as num).toDouble() - durationSec).abs();
        score -= diff * 0.8;
      }
      if (score > bestScore) {
        bestScore = score;
        best = item;
      }
    }
    return best != null ? _parseResponse(best) : null;
  }

  TrackLyrics? _parseResponse(Map<String, dynamic> data) {
    final instrumental = (data['instrumental'] as bool?) ?? false;
    final syncedRaw = (data['syncedLyrics'] as String?)?.trim();
    final plainRaw = (data['plainLyrics'] as String?)?.trim();
    final syncedLines = syncedRaw != null && syncedRaw.isNotEmpty
        ? TrackLyrics.parseLrc(syncedRaw)
        : const <LrcLine>[];

    final lyrics = TrackLyrics(
      syncedLines: syncedLines,
      syncedLrc: syncedRaw,
      plainLyrics: plainRaw,
      isInstrumental: instrumental,
    );
    return lyrics.isEmpty ? null : lyrics;
  }
}
