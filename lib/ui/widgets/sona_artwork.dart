import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Fast in-memory + disk-cached artwork loader with:
/// - Automatic thumbnail downsizing (`=w544-h544` -> `=w226-h226`) for list tiles
///   and cards (~8x smaller downloads)
/// - Persistent temp-directory disk cache (`sona_art_cache/`)
/// - In-flight HTTP request deduplication so identical URLs never download twice
/// - `gaplessPlayback: true` + `cacheWidth`/`cacheHeight` for locked 60/120fps
class SonaArtwork extends StatefulWidget {
  const SonaArtwork({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.isThumbnail = true,
    this.cacheDimension,
    this.placeholder,
  });

  final String? url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final bool isThumbnail;
  final int? cacheDimension;
  final Widget? placeholder;

  /// Rewrites Google/YouTube `=wNNN-hNNN` URLs to a fast thumbnail size when
  /// [isThumbnail] is true.
  static String resolveUrl(String rawUrl, {required bool isThumbnail}) {
    if (!isThumbnail) return rawUrl;
    return rawUrl.replaceAll(RegExp(r'=w\d+-h\d+'), '=w226-h226');
  }

  @override
  State<SonaArtwork> createState() => _SonaArtworkState();
}

class _ArtworkCache {
  static final http.Client _client = http.Client();
  static final Map<String, File> _memoryFiles = {};
  static final Map<String, Future<File?>> _inFlight = {};
  static Directory? _cacheDir;

  static Future<Directory?> _dir() async {
    if (_cacheDir != null) return _cacheDir;
    try {
      final tmp = await getTemporaryDirectory();
      final dir = Directory(p.join(tmp.path, 'sona_art_cache'));
      if (!await dir.exists()) await dir.create(recursive: true);
      _cacheDir = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  static String _keyFor(String url) {
    // Stable FNV-1a 64-bit-like hex key using two 32-bit hashes (no extra deps).
    var h1 = 0x811c9dc5;
    var h2 = 0x01000193;
    for (var i = 0; i < url.length; i++) {
      final c = url.codeUnitAt(i);
      h1 = ((h1 ^ c) * 0x01000193) & 0xffffffff;
      h2 = ((h2 ^ (c + i)) * 0x85ebca6b) & 0xffffffff;
    }
    return '${h1.toRadixString(16)}_${h2.toRadixString(16)}.img';
  }

  static File? getMemorySync(String url) {
    final f = _memoryFiles[url];
    if (f != null && f.existsSync()) return f;
    return null;
  }

  static Future<File?> fetch(String url) {
    final mem = getMemorySync(url);
    if (mem != null) return Future.value(mem);

    final existing = _inFlight[url];
    if (existing != null) return existing;

    final future = _fetchInternal(url);
    _inFlight[url] = future;
    future.whenComplete(() => _inFlight.remove(url));
    return future;
  }

  static Future<File?> _fetchInternal(String url) async {
    final dir = await _dir();
    if (dir == null) return null;
    final file = File(p.join(dir.path, _keyFor(url)));
    if (await file.exists() && await file.length() > 0) {
      _memoryFiles[url] = file;
      return file;
    }

    try {
      final resp = await _client
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
        final tmpFile = File('${file.path}.tmp');
        await tmpFile.writeAsBytes(resp.bodyBytes, flush: false);
        await tmpFile.rename(file.path);
        _memoryFiles[url] = file;
        return file;
      }
    } catch (_) {}
    return null;
  }
}

class _SonaArtworkState extends State<SonaArtwork> {
  File? _file;
  String? _resolvedUrl;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant SonaArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.isThumbnail != widget.isThumbnail) {
      _load();
    }
  }

  void _load() {
    final raw = widget.url;
    if (raw == null || raw.isEmpty) {
      _resolvedUrl = null;
      _file = null;
      return;
    }
    final resolved =
        SonaArtwork.resolveUrl(raw, isThumbnail: widget.isThumbnail);
    _resolvedUrl = resolved;

    final syncFile = _ArtworkCache.getMemorySync(resolved);
    if (syncFile != null) {
      _file = syncFile;
      return;
    }

    _file = null;
    _ArtworkCache.fetch(resolved).then((file) {
      if (!mounted || _resolvedUrl != resolved) return;
      if (file != null) {
        setState(() => _file = file);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final fallback = widget.placeholder ?? _defaultPlaceholder(context);
    final url = _resolvedUrl;
    if (url == null) {
      return SizedBox(
        width: widget.width,
        height: widget.height,
        child: fallback,
      );
    }

    final cacheDim = widget.cacheDimension ??
        (widget.isThumbnail
            ? ((widget.width ?? 64) * 2.5).round().clamp(96, 260)
            : 544);

    if (_file != null) {
      return Image.file(
        _file!,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        cacheWidth: cacheDim,
        cacheHeight: cacheDim,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => fallback,
      );
    }

    // While disk cache is populating (or in widget tests where path_provider
    // is unavailable), show placeholder cleanly without blocking layout.
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: fallback,
    );
  }

  Widget _defaultPlaceholder(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      color: isDark ? const Color(0xFF1F2330) : const Color(0xFFE0E4EC),
      alignment: Alignment.center,
      child: Icon(
        Icons.music_note_rounded,
        color: isDark ? Colors.white54 : Colors.black45,
        size: (widget.width != null && widget.width! < 60) ? 20 : 32,
      ),
    );
  }
}
