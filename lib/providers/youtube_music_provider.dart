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

class YouTubeMusicProvider implements MusicProvider {
  YouTubeMusicProvider({YoutubeExplode? client, http.Client? httpClient})
      : _yt = client ?? YoutubeExplode(),
        _http = httpClient ?? http.Client();

  final YoutubeExplode _yt;
  final http.Client _http;

  static const int maxPlaylistImport = 150;
  static const MethodChannel _extractorChannel =
      MethodChannel('com.local.sona/yt_extractor');
  static const String _iosClientVersion = '20.10.4';
  static const String _iosUserAgent =
      'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)';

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

  /// Resolves audio-only stream tiers via direct InnerTube `IOS` first,
  /// falling back to the `youtube_explode_dart` multi-client chain.
  @override
  Future<StreamTiers> resolveStreamTiers(String trackId) async {
    Object? lastError;

    // 1. Direct InnerTube IOS player API.
    try {
      final tiers = await _resolveViaInnerTubeIos(trackId);
      if (tiers != null) return tiers;
    } catch (e) {
      lastError = e;
    }

    // 2. Fallback to youtube_explode_dart client chain.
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

        return StreamTiers.fromSortedAscending(infos);
      } catch (e) {
        lastError = e;
      }
    }
    throw lastError ?? StateError('Failed to resolve YouTube stream: $trackId');
  }

  Future<StreamTiers?> _resolveViaInnerTubeIos(
    String trackId, {
    String? poToken,
    String? cookie,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'User-Agent': _iosUserAgent,
      'X-YouTube-Client-Name': '5',
      'X-YouTube-Client-Version': _iosClientVersion,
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
        },
      },
      if (poToken != null && poToken.isNotEmpty)
        'serviceIntegrityDimensions': {'poToken': poToken},
      'contentCheckOk': true,
      'racyCheckOk': true,
    };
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
      if (poToken != null && poToken.isNotEmpty && !rawUrl.contains('pot=')) {
        rawUrl = '$rawUrl&pot=${Uri.encodeQueryComponent(poToken)}';
      }
      return StreamInfo(
        url: Uri.parse(rawUrl),
        isHls: false,
        bitrate: (bps / 1000).round(),
        container: isMp4 ? 'm4a' : 'webm',
        codec: isMp4 ? 'AAC' : 'Opus',
        headers: {
          'User-Agent': _iosUserAgent,
          if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
        },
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
