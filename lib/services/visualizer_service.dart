import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Thin wrapper around Android's opt-in `AudioVisualizerBridge` FFT channels.
/// Safely no-ops on iOS, desktop, and unit tests.
class VisualizerService {
  static const MethodChannel _method = MethodChannel('com.local.sona/visualizer');
  static const EventChannel _fftEvent =
      EventChannel('com.local.sona/visualizer_fft');

  Stream<List<double>>? _broadcastFft;

  bool get isSupported => Platform.isAndroid;

  Future<bool> hasPermission() async {
    if (!isSupported) return false;
    try {
      return await _method.invokeMethod<bool>('hasPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestPermission() async {
    if (!isSupported) return false;
    try {
      return await _method.invokeMethod<bool>('requestPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> setEnabled(bool enabled) async {
    if (!isSupported) return false;
    try {
      return await _method.invokeMethod<bool>(
            'setEnabled',
            {'enabled': enabled},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Stream<List<double>> get fftStream {
    if (!isSupported) return const Stream.empty();
    return _broadcastFft ??= _fftEvent
        .receiveBroadcastStream()
        .map((event) {
          if (event is List) {
            return event
                .map((e) => (e as num).toDouble().clamp(0.0, 1.0))
                .toList(growable: false);
          }
          return const <double>[];
        })
        .where((bins) => bins.isNotEmpty)
        .asBroadcastStream();
  }
}
