import 'dart:math' as math;

/// Pure-Dart, zero-allocation-per-frame spectrum & peak-hold engine.
///
/// Accepts optional [externalBins] (e.g. from Android `AudioVisualizerBridge`
/// real-time FFT) or synthesizes a musical multi-harmonic frequency response
/// synchronized with playback state, gain, speed, and track seed.
class VisualizerEngine {
  VisualizerEngine({this.bandCount = 32})
      : bands = List<double>.filled(bandCount, 0.0),
        peaks = List<double>.filled(bandCount, 0.0);

  final int bandCount;
  final List<double> bands;
  final List<double> peaks;

  double _phase = 0.0;

  /// Returns `true` when all bars and peak caps have settled back to zero.
  bool get isSettled {
    for (var i = 0; i < bandCount; i++) {
      if (bands[i] > 0.004 || peaks[i] > 0.004) return false;
    }
    return true;
  }

  void reset() {
    _phase = 0.0;
    for (var i = 0; i < bandCount; i++) {
      bands[i] = 0.0;
      peaks[i] = 0.0;
    }
  }

  void step({
    required double dt,
    required bool isPlaying,
    required bool isBuffering,
    required double gain,
    required double speed,
    required int seed,
    List<double>? externalBins,
  }) {
    final safeDt = dt.clamp(0.001, 0.05);
    final clampedGain = gain.clamp(0.0, 1.0);
    final active = isPlaying && clampedGain > 0.01;
    final hasExternal =
        active && externalBins != null && externalBins.isNotEmpty;

    if (active) {
      _phase += safeDt * (speed.clamp(0.5, 2.0)) * (isBuffering ? 0.35 : 1.0);
    }

    final attack = (safeDt * 18.0).clamp(0.0, 1.0);
    final release = (safeDt * 7.5).clamp(0.0, 1.0);
    final peakFall = safeDt * 0.55;

    final seedOffset = (seed.abs() % 997) * 0.017;
    // Musical beat envelope (118-132 BPM range shifted by track seed).
    final bpmFreq = 1.95 + ((seed.abs() % 24) * 0.012);
    final beatPulse =
        0.55 + 0.45 * math.pow((math.sin(_phase * bpmFreq * math.pi) + 1) * 0.5, 2.2);

    for (var i = 0; i < bandCount; i++) {
      double target;
      if (!active) {
        target = 0.0;
      } else if (hasExternal) {
        final srcIdx =
            ((i / bandCount) * externalBins.length).floor().clamp(0, externalBins.length - 1);
        target = (externalBins[srcIdx] * (0.45 + 0.55 * clampedGain)).clamp(0.0, 1.0);
      } else {
        final norm = i / math.max(1, bandCount - 1);
        // Stronger sub-bass/mid energy, gently tapered shimmer on treble.
        final eqShape = 0.38 +
            0.52 * math.exp(-math.pow((norm - 0.16) * 3.1, 2)) +
            0.28 * math.exp(-math.pow((norm - 0.52) * 3.8, 2)) +
            0.16 * math.exp(-math.pow((norm - 0.84) * 5.0, 2));
        final w1 = math.sin(_phase * (3.2 + norm * 7.5) + i * 0.55 + seedOffset);
        final w2 = math.sin(_phase * (5.9 - norm * 3.4) - i * 0.91 + seedOffset * 1.7);
        final w3 = math.cos(_phase * (9.3 + norm * 4.2) + i * 1.37);
        final harmonic = ((w1 * 0.50 + w2 * 0.32 + w3 * 0.18) + 1.0) * 0.5;
        final bassBoost = norm < 0.28 ? beatPulse : (0.72 + 0.28 * beatPulse);
        target = (eqShape * (0.28 + 0.72 * harmonic) * bassBoost * (0.35 + 0.65 * clampedGain))
            .clamp(0.0, 1.0);
        if (isBuffering) target *= 0.28;
      }

      final cur = bands[i];
      final next = target > cur
          ? cur + (target - cur) * attack
          : cur + (target - cur) * release;
      bands[i] = next < 0.002 ? 0.0 : next.clamp(0.0, 1.0);

      if (bands[i] >= peaks[i]) {
        peaks[i] = bands[i];
      } else {
        peaks[i] = math.max(bands[i], peaks[i] - peakFall);
        if (peaks[i] < 0.002) peaks[i] = 0.0;
      }
    }
  }
}
