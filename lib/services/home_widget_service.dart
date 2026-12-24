import 'dart:async';
import 'dart:io';

import 'package:home_widget/home_widget.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/track.dart';

@pragma('vm:entry-point')
Future<void> sonaWidgetBackgroundCallback(Uri? uri) async {
  // Handled directly by AppAudioHandler when app isolate is active;
  // Android AppWidgetProvider routes media actions via MediaButtonReceiver.
}

/// Syncs lightweight track state to Android AppWidget & iOS WidgetKit.
class HomeWidgetService {
  HomeWidgetService({http.Client? httpClient})
      : _http = httpClient ?? http.Client();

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
      await HomeWidget.setAppGroupId(appGroupId);
      await HomeWidget.registerInteractivityCallback(
        sonaWidgetBackgroundCallback,
      );
      HomeWidget.widgetClicked.listen((uri) {
        final action = uri?.host;
        if (action != null && action.isNotEmpty) {
          onAction(action);
        }
      });
    } catch (_) {
      // Widget bridge is unavailable on non-mobile test runners.
    }
  }

  Future<void> update({
    Track? track,
    required bool isPlaying,
    String? qualityLabel,
  }) async {
    try {
      await HomeWidget.saveWidgetData<String>(
        'title',
        track?.title ?? 'Sona',
      );
      await HomeWidget.saveWidgetData<String>(
        'artist',
        track?.artist ?? 'Tap to play',
      );
      await HomeWidget.saveWidgetData<String>(
        'source',
        track?.source.badge.toUpperCase() ?? '',
      );
      await HomeWidget.saveWidgetData<String>(
        'quality',
        qualityLabel ?? '',
      );
      await HomeWidget.saveWidgetData<bool>('isPlaying', isPlaying);

      final artUrl = track?.artworkUrl;
      if (artUrl != null && artUrl.isNotEmpty) {
        if (artUrl != _lastArtUrl) {
          final path = await _cacheWidgetArtwork(artUrl);
          _lastArtUrl = artUrl;
          _lastArtPath = path;
        }
        await HomeWidget.saveWidgetData<String>(
          'artworkPath',
          _lastArtPath ?? '',
        );
      } else {
        await HomeWidget.saveWidgetData<String>('artworkPath', '');
      }

      await HomeWidget.updateWidget(
        androidName: androidWidgetName,
        iOSName: iosWidgetName,
      );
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
