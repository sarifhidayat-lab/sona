import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/track.dart';

/// Syncs lightweight track state to Android AppWidget & iOS WidgetKit via a
/// direct native MethodChannel (no third-party home_widget plugin / KGP).
class HomeWidgetService {
  HomeWidgetService({http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  static const MethodChannel _channel =
      MethodChannel('com.local.sona/home_widget');
  static const String appGroupId = 'group.com.local.sona';
  static const String androidWidgetName = 'SonaMusicWidgetProvider';
  static const String iosWidgetName = 'SonaWidget';

  final http.Client _http;
  String? _lastArtUrl;
  String? _lastArtPath;

  Future<void> init({
    required void Function(String action) onAction,
  }) async {
    try {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onWidgetAction') {
          final action = call.arguments as String?;
          if (action != null && action.isNotEmpty) {
            onAction(action);
          }
        }
      });
      final initialAction =
          await _channel.invokeMethod<String>('getInitialAction');
      if (initialAction != null && initialAction.isNotEmpty) {
        onAction(initialAction);
      }
    } catch (_) {
      // Widget bridge is unavailable on non-mobile / test runners.
    }
  }

  Future<void> update({
    Track? track,
    required bool isPlaying,
    String? qualityLabel,
  }) async {
    try {
      final artUrl = track?.artworkUrl;
      String artworkPath = '';
      if (artUrl != null && artUrl.isNotEmpty) {
        if (artUrl != _lastArtUrl) {
          final path = await _cacheWidgetArtwork(artUrl);
          _lastArtUrl = artUrl;
          _lastArtPath = path;
        }
        artworkPath = _lastArtPath ?? '';
      }

      await _channel.invokeMethod<void>('updateWidget', {
        'title': track?.title ?? 'Sona',
        'artist': track?.artist ?? 'Tap to play',
        'source': track?.source.badge.toUpperCase() ?? '',
        'quality': qualityLabel ?? '',
        'isPlaying': isPlaying,
        'artworkPath': artworkPath,
        'appGroupId': appGroupId,
        'iosWidgetName': iosWidgetName,
      });
    } catch (_) {
      // Never block playback if widget update fails.
    }
  }

  /// Requests a small thumbnail variant (<=300px) so iOS WidgetKit stays well
  /// below its ~30 MB extension memory ceiling.
  Future<String?> _cacheWidgetArtwork(String rawUrl) async {
    try {
      final compactUrl = rawUrl
          .replaceAll('maxresdefault', 'mqdefault')
          .replaceAll('sddefault', 'mqdefault')
          .replaceAll('-t500x500.', '-large.');
      final res = await _http
          .get(Uri.parse(compactUrl))
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) return null;
      // Guard against unexpectedly large image payloads (>250 KB).
      if (res.bodyBytes.length > 250 * 1024) return null;

      final dir = await getTemporaryDirectory();
      final file = File(p.join(dir.path, 'sona_widget_art.jpg'));
      await file.writeAsBytes(res.bodyBytes, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }
}
