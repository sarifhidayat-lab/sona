import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    hide StreamInfo;

import '../models/stream_info.dart';
import '../models/track.dart';
import 'music_provider.dart';

class PoTokenBundle {
  const PoTokenBundle({
    required this.gvsPoToken,
    required this.playerPoToken,
    required this.visitorData,
    this.cookie = '',
  });

  final String gvsPoToken;
  final String playerPoToken;
  final String visitorData;
  final String cookie;

  bool get hasTokens =>
      gvsPoToken.isNotEmpty && playerPoToken.isNotEmpty && visitorData.isNotEmpty;
}

typedef PoTokenFetcher = Future<PoTokenBundle?> Function(
  String videoId, {
  required bool includeCookies,
});

typedef PoTokenInvalidator = Future<void> Function();

class YouTubeMusicProvider implements MusicProvider {
  YouTubeMusicProvider({
    YoutubeExplode? client,
    http.Client? httpClient,
    PoTokenFetcher? poTokenFetcher,
    PoTokenInvalidator? poTokenInvalidator,
    bool enableStreamProbe = true,
  })  : _yt = client ?? YoutubeExplode(),
        _http = httpClient ?? http.Client(),
        _poTokenFetcher = poTokenFetcher,
        _poTokenInvalidator = poTokenInvalidator,
        _enableStreamProbe = enableStreamProbe;

  final YoutubeExplode _yt;
  final http.Client _http;
  final PoTokenFetcher? _poTokenFetcher;
  final PoTokenInvalidator? _poTokenInvalidator;
  final bool _enableStreamProbe;
  bool _prewarmRequested = false;

  static const int maxPlaylistImport = 150;
  static const MethodChannel _extractorChannel =
      MethodChannel('com.local.sona/yt_extractor');
  static const String _iosClientVersion = '20.10.4';
  static const String _iosUserAgent =
      'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)';
  static const String _androidVrClientVersion = '1.61.48';
  static const String _androidVrUserAgent =
      'com.google.android.apps.youtube.vr.oculus/1.61.48 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip';
  static const String _mwebClientVersion = '2.20250201.01.00';
  static const String _mwebUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/133.0.0.0 Mobile Safari/537.36';

  /// Lazily warms up the native BotGuard WebView/WKWebView minter once per
  /// session on the first YouTube Music interaction (search, play, or download).
  void prewarmPoToken() {
    if (_prewarmRequested) return;
    if (_poTokenFetcher != null) return;
    if (!Platform.isAndroid && !Platform.isIOS) return;
    _prewarmRequested = true;
    unawaited(() async {
      try {
        await _extractorChannel.invokeMethod<bool>('prewarmPoToken');
      } catch (_) {
        // Safe no-op in tests or unsupported platforms.
      }
    }());
  }

  Future<PoTokenBundle?> _fetchPoTokenBundle(
    String videoId, {
    required bool includeCookies,
  }) async {
    if (_poTokenFetcher != null) {
      return _poTokenFetcher(videoId, includeCookies: includeCookies);
    }
    if (!Platform.isAndroid && !Platform.isIOS) return null;
    try {
      final raw = await _extractorChannel.invokeMapMethod<String, dynamic>(
        'getPoToken',
        {
          'videoId': videoId,
          'includeCookies': includeCookies,
        },
      ).timeout(const Duration(seconds: 7));
      if (raw == null) return null;
      final bundle = PoTokenBundle(
        gvsPoToken: (raw['gvsPoToken'] ?? '').toString(),
        playerPoToken: (raw['playerPoToken'] ?? '').toString(),
        visitorData: (raw['visitorData'] ?? '').toString(),
        cookie: (raw['cookie'] ?? '').toString(),
      );
      return bundle.hasTokens ? bundle : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _invalidatePoToken() async {
    if (_poTokenInvalidator != null) {
      await _poTokenInvalidator();
      return;
    }
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      await _extractorChannel.invokeMethod<bool>('invalidatePoToken');
    } catch (_) {}
  }

  /// Appends `&pot=<poToken>` (or `?pot=...`) cleanly without duplicating.
  static String appendPotParam(String rawUrl, String poToken) {
    if (poToken.isEmpty) return rawUrl;
    final uri = Uri.tryParse(rawUrl);
    if (uri != null && uri.queryParameters.containsKey('pot')) {
      return rawUrl;
    }
    final sep = rawUrl.contains('?') ? '&' : '?';
    return '$rawUrl${sep}pot=${Uri.encodeQueryComponent(poToken)}';
  }

  Future<bool> isSignedIn() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _extractorChannel.invokeMethod<bool>('isSignedIn') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> signIn() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _extractorChannel.invokeMethod<bool>('openSignIn') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> signOut() async {
    if (!Platform.isAndroid) return;
    try {
      await _extractorChannel.invokeMethod<bool>('signOut');
    } catch (_) {}
  }

  @override
  MusicSource get source => MusicSource.youtubeMusic;

  @override
  bool canHandleUrl(String url) {
    final lower = url.toLowerCase();
    return lower.contains('youtube.com/') ||
        lower.contains('youtu.be/') ||
        lower.contains('music.youtube.com/');
  }

  /// Queries YouTube Music's InnerTube `WEB_REMIX` song search first so
  /// results are official songs/albums, falling back cleanly to standard
  /// YouTube search if InnerTube returns no results or fails.
  @override
  Future<List<Track>> search(String query, {int limit = 20}) async {
    prewarmPoToken();
    try {
      final ytmTracks = await _searchInnerTubeSongs(query, limit: limit);
      if (ytmTracks.isNotEmpty) return ytmTracks;
    } catch (_) {
      // Fall through to standard youtube_explode_dart search.
    }
    final results = await _yt.search.search(query);
    return results.take(limit).map(_videoToTrack).toList();
  }

  Future<List<Track>> _searchInnerTubeSongs(
    String query, {
    required int limit,
  }) async {
    final uri = Uri.parse(
      'https://music.youtube.com/youtubei/v1/search?prettyPrint=false',
    );
    final body = jsonEncode({
      'context': {
        'client': {
          'clientName': 'WEB_REMIX',
          'clientVersion': '1.20250101.01.00',
          'hl': 'en',
          'gl': 'US',
        },
      },
      'query': query,
      // Params filter for Songs on YouTube Music
      'params': 'EgWKAQIIAWoMEAMQBBAJEAoQBRAV',
    });

    final resp = await _http
        .post(
          uri,
          headers: const {
            'Content-Type': 'application/json',
            'Origin': 'https://music.youtube.com',
            'Referer': 'https://music.youtube.com/',
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
                    '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
          },
          body: body,
        )
        .timeout(const Duration(seconds: 8));

    if (resp.statusCode != 200) return const [];
    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    final tracks = <Track>[];
    _collectMusicRenderers(json, tracks, limit);
    return tracks;
  }

  /// Queries YouTube Music's `WEB_REMIX` `/next` Radio mix (`RDAMVM<videoId>`)
  /// for related songs seeded from [videoId]. No login required.
  Future<List<Track>> getUpNextRecommendations(
    String videoId, {
    int limit = 15,
  }) async {
    if (videoId.trim().isEmpty) return const [];
    final uri = Uri.parse(
      'https://music.youtube.com/youtubei/v1/next?prettyPrint=false',
    );
    final body = jsonEncode({
      'context': {
        'client': {
          'clientName': 'WEB_REMIX',
          'clientVersion': '1.20250101.01.00',
          'hl': 'en',
          'gl': 'US',
        },
      },
      'videoId': videoId,
      'playlistId': 'RDAMVM$videoId',
      'isAudioOnly': true,
    });

    final resp = await _http
        .post(
          uri,
          headers: const {
            'Content-Type': 'application/json',
            'Origin': 'https://music.youtube.com',
            'Referer': 'https://music.youtube.com/',
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
                    '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
          },
          body: body,
        )
        .timeout(const Duration(seconds: 8));

    if (resp.statusCode != 200) return const [];
    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    return parseUpNextPanel(json, seedVideoId: videoId, limit: limit);
  }

  /// Parses `playlistPanelVideoRenderer` entries from a `WEB_REMIX` `/next`
  /// response, upgrading thumbnails to `=w544-h544` and skipping [seedVideoId].
  static List<Track> parseUpNextPanel(
    Map<String, dynamic> json, {
    required String seedVideoId,
    int limit = 15,
  }) {
    final out = <Track>[];
    final seen = <String>{seedVideoId};

    void walk(dynamic node) {
      if (out.length >= limit) return;
      if (node is Map<String, dynamic>) {
        final renderer = node['playlistPanelVideoRenderer'];
        if (renderer is Map<String, dynamic>) {
          final track = _parsePanelVideoRenderer(renderer);
          if (track != null && seen.add(track.id)) {
            out.add(track);
          }
          return;
        }
        for (final value in node.values) {
          if (out.length >= limit) break;
          walk(value);
        }
      } else if (node is List) {
        for (final item in node) {
          if (out.length >= limit) break;
          walk(item);
        }
      }
    }

    walk(json);
    return out;
  }

  static Track? _parsePanelVideoRenderer(Map<String, dynamic> renderer) {
    final videoId = renderer['videoId']?.toString();
    if (videoId == null || videoId.isEmpty) return null;

    final titleRuns = (renderer['title']?['runs'] as List<dynamic>?) ?? const [];
    final title =
        titleRuns.map((r) => (r as Map)['text']?.toString() ?? '').join().trim();
    if (title.isEmpty) return null;

    final bylineRuns =
        (renderer['shortBylineText']?['runs'] as List<dynamic>?) ?? const [];
    final longBylineRuns =
        (renderer['longBylineText']?['runs'] as List<dynamic>?) ?? const [];
    final artistRuns = bylineRuns.isNotEmpty ? bylineRuns : longBylineRuns;
    var artist = 'Unknown Artist';
    for (final r in artistRuns) {
      final text = ((r as Map)['text']?.toString() ?? '').trim();
      if (text.isNotEmpty && text != '•' && text != '·') {
        artist = text;
        break;
      }
    }

    final lengthText = renderer['lengthText']?['runs'] is List &&
            (renderer['lengthText']['runs'] as List).isNotEmpty
        ? (renderer['lengthText']['runs'].first as Map)['text']?.toString() ?? ''
        : renderer['lengthText']?['simpleText']?.toString() ?? '';
    final duration = _parseDurationTextStatic(lengthText) ?? Duration.zero;

    String? artwork;
    final thumbs = renderer['thumbnail']?['thumbnails'] as List<dynamic>?;
    if (thumbs != null && thumbs.isNotEmpty) {
      final last = thumbs.last as Map<String, dynamic>;
      artwork = (last['url'] as String?)
          ?.replaceAll(RegExp(r'=w\d+-h\d+'), '=w544-h544');
    }

    return Track(
      id: videoId,
      source: MusicSource.youtubeMusic,
      title: title,
      artist: artist,
      duration: duration,
      artworkUrl: artwork,
      sourceUrl: 'https://music.youtube.com/watch?v=$videoId',
    );
  }

  /// Zero-login cold-start discovery picks for fresh installs with no history.
  Future<List<Track>> getTrendingPicks({int limit = 15}) async {
    const queries = ['top hits 2026', 'popular songs', 'indie chill mix'];
    for (final q in queries) {
      try {
        final tracks = await _searchInnerTubeSongs(q, limit: limit);
        if (tracks.isNotEmpty) return tracks;
      } catch (_) {}
    }
    return const [];
  }

  static Duration? _parseDurationTextStatic(String text) {
    final match =
        RegExp(r'^(\d{1,2}):(\d{2})(?::(\d{2}))?$').firstMatch(text.trim());
    if (match == null) return null;
    if (match.group(3) != null) {
      return Duration(
        hours: int.parse(match.group(1)!),
        minutes: int.parse(match.group(2)!),
        seconds: int.parse(match.group(3)!),
      );
    }
    return Duration(
      minutes: int.parse(match.group(1)!),
      seconds: int.parse(match.group(2)!),
    );
  }

  void _collectMusicRenderers(
    dynamic node,
    List<Track> out,
    int limit,
  ) {
    if (out.length >= limit) return;
    if (node is Map<String, dynamic>) {
      final renderer = node['musicResponsiveListItemRenderer'];
      if (renderer is Map<String, dynamic>) {
        final track = _parseMusicRenderer(renderer);
        if (track != null) out.add(track);
        return;
      }
      for (final value in node.values) {
        if (out.length >= limit) break;
        _collectMusicRenderers(value, out, limit);
      }
    } else if (node is List) {
      for (final item in node) {
        if (out.length >= limit) break;
        _collectMusicRenderers(item, out, limit);
      }
    }
  }

  Track? _parseMusicRenderer(Map<String, dynamic> renderer) {
    final playlistItemData =
        renderer['playlistItemData'] as Map<String, dynamic>?;
    final videoId = playlistItemData?['videoId'] as String?;
    if (videoId == null || videoId.isEmpty) return null;

    final flexColumns =
        (renderer['flexColumns'] as List<dynamic>?) ?? const [];
    String? title;
    final subtitleParts = <String>[];

    for (var i = 0; i < flexColumns.length; i++) {
      final col = flexColumns[i] as Map<String, dynamic>?;
      final runs = (col?['musicResponsiveListItemFlexColumnRenderer']?['text']
          ?['runs'] as List<dynamic>?);
      if (runs == null) continue;
      if (i == 0) {
        title = runs.map((r) => (r as Map)['text']?.toString() ?? '').join();
      } else {
        for (final r in runs) {
          final text = ((r as Map)['text']?.toString() ?? '').trim();
          if (text.isNotEmpty && text != '•' && text != '·') {
            subtitleParts.add(text);
          }
        }
      }
    }

    if (title == null || title.trim().isEmpty) return null;

    var artist = 'Unknown Artist';
    String? album;
    var duration = Duration.zero;
    final nonDurationParts = <String>[];
    for (final part in subtitleParts) {
      final parsedDur = _parseDurationText(part);
      if (parsedDur != null) {
        duration = parsedDur;
      } else if (part.toLowerCase() != 'song' && part.toLowerCase() != 'video') {
        nonDurationParts.add(part);
      }
    }
    if (nonDurationParts.isNotEmpty) artist = nonDurationParts.first;
    if (nonDurationParts.length >= 2) album = nonDurationParts[1];

    String? artwork;
    final thumbs = renderer['thumbnail']?['musicThumbnailRenderer']?['thumbnail']
        ?['thumbnails'] as List<dynamic>?;
    if (thumbs != null && thumbs.isNotEmpty) {
      final last = thumbs.last as Map<String, dynamic>;
      artwork = (last['url'] as String?)
          ?.replaceAll(RegExp(r'=w\d+-h\d+'), '=w544-h544');
    }

    return Track(
      id: videoId,
      source: MusicSource.youtubeMusic,
      title: title.trim(),
      artist: artist,
      album: album,
      duration: duration,
      artworkUrl: artwork,
      sourceUrl: 'https://music.youtube.com/watch?v=$videoId',
    );
  }

  Duration? _parseDurationText(String text) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})(?::(\d{2}))?$').firstMatch(text);
    if (match == null) return null;
    if (match.group(3) != null) {
      return Duration(
        hours: int.parse(match.group(1)!),
        minutes: int.parse(match.group(2)!),
        seconds: int.parse(match.group(3)!),
      );
    }
    return Duration(
      minutes: int.parse(match.group(1)!),
      seconds: int.parse(match.group(2)!),
    );
  }

  @override
  Future<List<Track>> importFromUrl(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return const [];

    // Playlist import (capped so infinite Radio/Mix playlists never hang).
    if (uri.queryParameters.containsKey('list')) {
      final listId = uri.queryParameters['list']!;
      final videos =
          await _yt.playlists.getVideos(listId).take(maxPlaylistImport).toList();
      return videos.map(_videoToTrack).toList();
    }

    // Single video / YT Music track
    final video = await _yt.videos.get(url.trim());
    return [_videoToTrack(video)];
  }

  /// Resolves audio-only stream tiers using a two-pass InnerTube pipeline:
  /// - Pass 1 (Anonymous): ANDROID_VR -> IOS -> MWEB (with Web BotGuard PO Token)
  ///   -> youtube_explode_dart, verified with a fast `Range: bytes=0-1` probe.
  /// - Pass 2 (Escalation on 403 / LOGIN_REQUIRED): invalidates cached PO token
  ///   once and retries with signed-in cookies (if available) + fresh PO token.
  @override
  Future<StreamTiers> resolveStreamTiers(String trackId) async {
    prewarmPoToken();
    Object? lastError;

    // Pass 1: Anonymous (visitorData + BotGuard PO Token, no cookies).
    final anonBundle = await _fetchPoTokenBundle(trackId, includeCookies: false);
    final pass1 = await _tryDirectClients(
      trackId,
      bundle: anonBundle,
      includeCookie: false,
    );
    if (pass1.tiers != null) return pass1.tiers!;
    lastError = pass1.error;

    // Pass 2: Invalidate PO token once and escalate to signed-in cookies if
    // Pass 1 hit 403, LOGIN_REQUIRED, or failed completely.
    await _invalidatePoToken();
    final retryBundle = await _fetchPoTokenBundle(trackId, includeCookies: true);
    if (retryBundle != null) {
      final pass2 = await _tryDirectClients(
        trackId,
        bundle: retryBundle,
        includeCookie: retryBundle.cookie.isNotEmpty,
      );
      if (pass2.tiers != null) return pass2.tiers!;
      lastError = pass2.error ?? lastError;
    }

    // Final fallback: youtube_explode_dart multi-client chain.
    final clientChain = <List<YoutubeApiClient>>[
      [YoutubeApiClient.androidVr],
      [YoutubeApiClient.tv],
      [YoutubeApiClient.ios],
      [YoutubeApiClient.safari],
    ];

    for (final clients in clientChain) {
      try {
        final manifest = await _yt.videos.streamsClient.getManifest(
          trackId,
          ytClients: clients,
        );
        final audioOnly = manifest.audioOnly.toList();
        if (audioOnly.isEmpty) {
          throw StateError('No audio-only streams available for $trackId');
        }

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
            isHls: false,
            bitrate: (s.bitrate.bitsPerSecond / 1000).round(),
            container: isMp4 ? 'm4a' : rawContainer,
            codec: isMp4 ? 'AAC' : 'Opus',
            expiresAt: expiresAt,
          );
        }).toList();

        final tiers = StreamTiers.fromSortedAscending(infos);
        if (await _probeTiersReachable(tiers)) {
          return tiers;
        }
        lastError = HttpException('Stream probe failed (403) for $trackId');
      } catch (e) {
        lastError = e;
      }
    }
    throw lastError ?? StateError('Failed to resolve YouTube stream: $trackId');
  }

  Future<({StreamTiers? tiers, Object? error})> _tryDirectClients(
    String trackId, {
    required PoTokenBundle? bundle,
    required bool includeCookie,
  }) async {
    Object? lastError;
    final cookie = includeCookie ? bundle?.cookie : null;
    final visitorData = bundle?.visitorData;

    final attempts = <Future<StreamTiers?> Function()>[
      // 1. ANDROID_VR: clean direct audio URLs, pairs well with visitorData.
      () => _resolveViaInnerTubeAndroidVr(
            trackId,
            visitorData: visitorData,
            cookie: cookie,
          ),
      // 2. IOS: clean direct audio URLs (no mismatched Web PO token).
      () => _resolveViaInnerTubeIos(
            trackId,
            visitorData: visitorData,
            cookie: cookie,
          ),
      // 3. MWEB: native target for Web BotGuard PO Token + &pot= parameter.
      if (bundle != null && bundle.hasTokens)
        () => _resolveViaInnerTubeMweb(
              trackId,
              bundle: bundle,
              cookie: cookie,
            ),
    ];

    for (final attempt in attempts) {
      try {
        final tiers = await attempt();
        if (tiers == null) continue;
        if (await _probeTiersReachable(tiers)) {
          return (tiers: tiers, error: null);
        }
        lastError = HttpException('Direct stream probe returned 403 for $trackId');
      } catch (e) {
        lastError = e;
      }
    }
    return (tiers: null, error: lastError);
  }

  Future<bool> _probeTiersReachable(StreamTiers tiers) async {
    if (!_enableStreamProbe) return true;
    final info = tiers.high;
    try {
      final req = http.Request('GET', info.url);
      if (info.headers != null && info.headers!.isNotEmpty) {
        req.headers.addAll(info.headers!);
      }
      req.headers['Range'] = 'bytes=0-1';
      final resp = await _http.send(req).timeout(const Duration(seconds: 3));
      // Drain quickly without pulling the body.
      await resp.stream.take(1).drain<void>();
      if (resp.statusCode == 200 || resp.statusCode == 206) {
        return true;
      }
      debugPrint(
        '[Sona/YT] Stream probe rejected (${resp.statusCode}) for ${info.url.host}',
      );
      return false;
    } catch (e) {
      debugPrint('[Sona/YT] Stream probe error: $e');
      return false;
    }
  }

  Future<StreamTiers?> _resolveViaInnerTubeAndroidVr(
    String trackId, {
    String? visitorData,
    String? cookie,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'User-Agent': _androidVrUserAgent,
      'X-YouTube-Client-Name': '28',
      'X-YouTube-Client-Version': _androidVrClientVersion,
      if (visitorData != null && visitorData.isNotEmpty)
        'X-Goog-Visitor-Id': visitorData,
      if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
    };
    final payload = <String, dynamic>{
      'videoId': trackId,
      'context': {
        'client': {
          'clientName': 'ANDROID_VR',
          'clientVersion': _androidVrClientVersion,
          'deviceMake': 'Oculus',
          'deviceModel': 'Quest 3',
          'androidSdkVersion': 32,
          'osName': 'Android',
          'osVersion': '12L',
          'hl': 'en',
          'gl': 'US',
          if (visitorData != null && visitorData.isNotEmpty)
            'visitorData': visitorData,
        },
      },
      'contentCheckOk': true,
      'racyCheckOk': true,
    };
    return _postPlayerAndParse(
      headers: headers,
      payload: payload,
      streamHeaders: {
        'User-Agent': _androidVrUserAgent,
        if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
      },
    );
  }

  Future<StreamTiers?> _resolveViaInnerTubeIos(
    String trackId, {
    String? visitorData,
    String? cookie,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'User-Agent': _iosUserAgent,
      'X-YouTube-Client-Name': '5',
      'X-YouTube-Client-Version': _iosClientVersion,
      if (visitorData != null && visitorData.isNotEmpty)
        'X-Goog-Visitor-Id': visitorData,
      if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
    };
    final payload = <String, dynamic>{
      'videoId': trackId,
      'context': {
        'client': {
          'clientName': 'IOS',
          'clientVersion': _iosClientVersion,
          'deviceMake': 'Apple',
          'deviceModel': 'iPhone16,2',
          'osName': 'iPhone',
          'osVersion': '18.3.2.22D82',
          'hl': 'en',
          'gl': 'US',
          if (visitorData != null && visitorData.isNotEmpty)
            'visitorData': visitorData,
        },
      },
      'contentCheckOk': true,
      'racyCheckOk': true,
    };
    return _postPlayerAndParse(
      headers: headers,
      payload: payload,
      streamHeaders: {
        'User-Agent': _iosUserAgent,
        if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
      },
    );
  }

  Future<StreamTiers?> _resolveViaInnerTubeMweb(
    String trackId, {
    required PoTokenBundle bundle,
    String? cookie,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'User-Agent': _mwebUserAgent,
      'Origin': 'https://m.youtube.com',
      'Referer': 'https://m.youtube.com/',
      'X-YouTube-Client-Name': '2',
      'X-YouTube-Client-Version': _mwebClientVersion,
      'X-Goog-Visitor-Id': bundle.visitorData,
      if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
    };
    final payload = <String, dynamic>{
      'videoId': trackId,
      'context': {
        'client': {
          'clientName': 'MWEB',
          'clientVersion': _mwebClientVersion,
          'hl': 'en',
          'gl': 'US',
          'visitorData': bundle.visitorData,
        },
      },
      'serviceIntegrityDimensions': {
        'poToken': bundle.playerPoToken,
      },
      'contentCheckOk': true,
      'racyCheckOk': true,
    };
    return _postPlayerAndParse(
      headers: headers,
      payload: payload,
      gvsPoToken: bundle.gvsPoToken,
      streamHeaders: {
        'User-Agent': _mwebUserAgent,
        'Origin': 'https://m.youtube.com',
        'Referer': 'https://m.youtube.com/',
        if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
      },
    );
  }

  Future<StreamTiers?> _postPlayerAndParse({
    required Map<String, String> headers,
    required Map<String, dynamic> payload,
    required Map<String, String> streamHeaders,
    String? gvsPoToken,
  }) async {
    final resp = await _http
        .post(
          Uri.parse(
            'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
          ),
          headers: headers,
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 8));

    if (resp.statusCode != 200) return null;
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final status = data['playabilityStatus']?['status'] as String?;
    if (status != 'OK') return null;

    final streaming = data['streamingData'] as Map<String, dynamic>?;
    final adaptive = (streaming?['adaptiveFormats'] as List<dynamic>?) ?? const [];
    final audioFormats = <Map<String, dynamic>>[];
    for (final item in adaptive) {
      if (item is! Map<String, dynamic>) continue;
      final mime = item['mimeType']?.toString().toLowerCase() ?? '';
      final urlStr = item['url']?.toString() ?? '';
      if (!mime.startsWith('audio/') || urlStr.isEmpty) continue;
      final uri = Uri.tryParse(urlStr);
      if (uri == null || !uri.hasScheme || uri.host.isEmpty) continue;
      audioFormats.add(item);
    }
    if (audioFormats.isEmpty) return null;

    List<Map<String, dynamic>> candidates;
    if (Platform.isIOS) {
      final mp4Only = audioFormats
          .where((f) => (f['mimeType']?.toString().toLowerCase() ?? '').contains('audio/mp4'))
          .toList();
      candidates = mp4Only.isNotEmpty ? mp4Only : audioFormats;
    } else {
      candidates = audioFormats;
    }

    candidates.sort((a, b) {
      final ba = (a['bitrate'] as num?)?.toInt() ?? 0;
      final bb = (b['bitrate'] as num?)?.toInt() ?? 0;
      return ba.compareTo(bb);
    });

    final rawExpirySec =
        int.tryParse(streaming?['expiresInSeconds']?.toString() ?? '') ?? 7200;
    final expirySec = rawExpirySec.clamp(600, 7200);
    final expiresAt = DateTime.now().add(Duration(seconds: expirySec));

    final infos = candidates.map((f) {
      final mime = f['mimeType']?.toString().toLowerCase() ?? '';
      final isMp4 = mime.contains('audio/mp4');
      final bps = (f['bitrate'] as num?)?.toInt() ?? 128000;
      var rawUrl = f['url'] as String;
      if (gvsPoToken != null && gvsPoToken.isNotEmpty) {
        rawUrl = appendPotParam(rawUrl, gvsPoToken);
      }
      return StreamInfo(
        url: Uri.parse(rawUrl),
        isHls: false,
        bitrate: (bps / 1000).round(),
        container: isMp4 ? 'm4a' : 'webm',
        codec: isMp4 ? 'AAC' : 'Opus',
        headers: streamHeaders,
        expiresAt: expiresAt,
      );
    }).toList();

    return StreamTiers.fromSortedAscending(infos);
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
