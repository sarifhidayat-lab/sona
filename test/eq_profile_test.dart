import 'package:flutter_test/flutter_test.dart';
import 'package:sona/models/eq_profile.dart';

void main() {
  test('frequency tables have exact lengths 10, 15, and 29 ISO', () {
    expect(EqBands.ten.length, 10);
    expect(EqBands.fifteen.length, 15);
    expect(EqBands.twentyNine.length, 29);
    expect(EqBands.octaveWidthFor(10), 1.0);
    expect(EqBands.octaveWidthFor(15), 0.667);
    expect(EqBands.octaveWidthFor(29), 0.333);
  });

  test('withBandCount smoothly interpolates 10-band curve into 29-band', () {
    final bass = EqProfile.builtInPresets()
        .firstWhere((p) => p.id == 'preset_bass');
    final expanded = bass.withBandCount(29);
    expect(expanded.bandCount, 29);
    expect(expanded.gainsDb.length, 29);
    // Low end should remain boosted and clamped inside [-12, 12].
    expect(expanded.gainsDb.first, greaterThan(4.0));
    expect(expanded.gainsDb.every((g) => g >= -12.0 && g <= 12.0), isTrue);
  });

  test('buildMpvAfChain includes dynaudnorm and alimiter safeguard', () {
    final bass = EqProfile.builtInPresets()
        .firstWhere((p) => p.id == 'preset_bass');
    final af = bass.buildMpvAfChain(normalizerEnabled: true);
    expect(af, startsWith('lavfi=['));
    expect(af, contains('equalizer=f=31:width_type=o:w=1.0:g=6.0'));
    expect(af, contains('dynaudnorm='));
    expect(af, contains('alimiter=limit=0.95'));
  });
}
