import 'package:flutter_test/flutter_test.dart';
import 'package:sona/core/crossfade_curve.dart';

void main() {
  test('equalPower crossfade endpoints and constant-energy midpoint', () {
    final start = CrossfadeCurve.equalPower(0.0);
    expect(start.outgoing, closeTo(1.0, 1e-6));
    expect(start.incoming, closeTo(0.0, 1e-6));

    final mid = CrossfadeCurve.equalPower(0.5);
    final energy = (mid.outgoing * mid.outgoing) + (mid.incoming * mid.incoming);
    expect(energy, closeTo(1.0, 1e-6));

    final end = CrossfadeCurve.equalPower(1.0);
    expect(end.outgoing, closeTo(0.0, 1e-6));
    expect(end.incoming, closeTo(1.0, 1e-6));
  });
}
