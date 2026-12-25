import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class _HlsEntry {
  const _HlsEntry({
    required this.playlistUrl,
    required this.headers,
    required this.contentType,
  });

  final Uri playlistUrl;
  final Map<String, String> headers;
  final String contentType;
}

/// Localhost HTTP proxy that converts fMP4 / AAC / MP3 HLS playlists (`.m3u8`)
/// into a single continuous byte stream (prepending `#EXT-X-MAP` init segment
/// before media segments) so `media_kit` / `libmpv` can demux SoundCloud fMP4
/// streams without falling back to its plaintext playlist parser.
class LocalStreamProxy {
  LocalStreamProxy({http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  final http.Client _http;
  HttpServer? _server;
  int _counter = 0;
  final Map<String, _HlsEntry> _entries = {};

  Future<void> _ensureStarted() async {
    if (_server != null) return;
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_handleRequest);
  }

  /// Registers an HLS playlist URL and returns a `http://127.0.0.1:<port>/...`
  /// URL playable directly by `media_kit`.
  Future<Uri> registerHls({
    required Uri playlistUrl,
    Map<String, String> headers = const {},
    String container = 'm4a',
  }) async {
    await _ensureStarted();
    // Keep map bounded so old tracks don't accumulate indefinitely.
    if (_entries.length > 24) {
      _entries.remove(_entries.keys.first);
    }
    final ext = container.toLowerCase();
    final id = '${++_counter}.$ext';
    final contentType = switch (ext) {
      'mp3' => 'audio/mpeg',
      'opus' || 'ogg' => 'audio/ogg',
      'webm' => 'audio/webm',
      _ => 'audio/mp4',
    };
    _entries[id] = _HlsEntry(
      playlistUrl: playlistUrl,
      headers: headers,
      contentType: contentType,
    );
    return Uri.parse('http://127.0.0.1:${_server!.port}/hls/$id');
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final segments = request.uri.pathSegments;
    if (segments.length != 2 || segments.first != 'hls') {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    final entry = _entries[segments[1]];
    if (entry == null) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    try {
      final parsed = await _parsePlaylist(entry.playlistUrl, entry.headers);
      if (parsed.segmentUrls.isEmpty) {
        request.response.statusCode = HttpStatus.badGateway;
        await request.response.close();
        return;
      }

      request.response.statusCode = HttpStatus.ok;
      request.response.headers.set(
        HttpHeaders.contentTypeHeader,
        entry.contentType,
      );
      request.response.headers.set('Accept-Ranges', 'none');

      // 1. Prepend fMP4 initialization segment (#EXT-X-MAP) if present.
      if (parsed.initUrl != null) {
        final ok = await _pipeUrl(
          parsed.initUrl!,
          entry.headers,
          request.response,
        );
        if (!ok) return;
      }

      // 2. Stream every media segment sequentially.
      for (final segUrl in parsed.segmentUrls) {
        final ok = await _pipeUrl(segUrl, entry.headers, request.response);
        if (!ok) return;
      }
      await request.response.close();
    } catch (e) {
      debugPrint('[Sona/proxy] HLS stream error: $e');
      try {
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<bool> _pipeUrl(
    Uri url,
    Map<String, String> headers,
    HttpResponse response,
  ) async {
    final req = http.Request('GET', url);
    if (headers.isNotEmpty) req.headers.addAll(headers);
    final upstream =
        await _http.send(req).timeout(const Duration(seconds: 15));
    if (upstream.statusCode < 200 || upstream.statusCode >= 300) {
      await upstream.stream.drain();
      throw HttpException(
        'Upstream segment returned HTTP ${upstream.statusCode}',
        uri: url,
      );
    }
    try {
      await for (final chunk in upstream.stream) {
        response.add(chunk);
      }
      await response.flush();
      return true;
    } on SocketException {
      // Downstream player closed connection (e.g. skipped track or paused).
      return false;
    } on HttpException {
      return false;
    }
  }

  Future<({Uri? initUrl, List<Uri> segmentUrls})> _parsePlaylist(
    Uri playlistUrl,
    Map<String, String> headers,
  ) async {
    final resp = await _http
        .get(playlistUrl, headers: headers)
        .timeout(const Duration(seconds: 12));
    if (resp.statusCode != 200) {
      throw HttpException(
        'Playlist fetch failed: HTTP ${resp.statusCode}',
        uri: playlistUrl,
      );
    }

    Uri? initUrl;
    final segmentUrls = <Uri>[];
    final mapRegex = RegExp(r'URI="([^"]+)"');

    for (final rawLine in resp.body.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXT-X-MAP:')) {
        final m = mapRegex.firstMatch(line);
        if (m != null) {
          initUrl = playlistUrl.resolve(m.group(1)!);
        }
        continue;
      }
      if (line.startsWith('#')) continue;
      segmentUrls.add(playlistUrl.resolve(line));
    }

    return (initUrl: initUrl, segmentUrls: segmentUrls);
  }

  Future<void> dispose() async {
    await _server?.close(force: true);
    _server = null;
    _entries.clear();
    _http.close();
  }
}
