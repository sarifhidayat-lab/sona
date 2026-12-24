import 'dart:math' as math;

/// Equal-power crossfade gains keeping perceived loudness constant across the
/// transition without clipping.
class CrossfadeCurve {
  /// Returns `(outgoingGain, incomingGain)` in `[0.0, 1.0]` for progress [t].
  static ({double outgoing, double incoming}) equalPower(double t) {
    final clamped = t.clamp(0.0, 1.0);
    final angle = clamped * (math.pi / 2.0);
    return (
      outgoing: math.cos(angle),
      incoming: math.sin(angle),
    );
  }
}
