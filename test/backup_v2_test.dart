import 'package:flutter_test/flutter_test.dart';
import 'package:sona/models/appearance_config.dart';
import 'package:sona/models/eq_profile.dart';

void main() {
  test('EqProfile JSON round-trip preserves custom flag and gains', () {
    final original = EqProfile(
      id: 'custom_1',
      name: 'Pit Wall IEM',
      bandCount: 10,
      preampDb: -1.5,
      gainsDb: const [2, 1, 0, -1, 0, 1, 2, 3, 2, 1],
      enabled: true,
      isCustom: true,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(1700000000000),
    );

    final restored = EqProfile.fromJson(original.toJson());
    expect(restored.id, original.id);
    expect(restored.name, original.name);
    expect(restored.isCustom, isTrue);
    expect(restored.preampDb, -1.5);
    expect(restored.gainsDb, original.gainsDb);
  });

  test('AppearanceConfig JSON round-trip preserves F1 livery accent and mode', () {
    const original = AppearanceConfig(
      themeMode: SonaThemeMode.amoled,
      accentHex: 0xFFFF8000, // Papaya
      backgroundMode: SonaBackgroundMode.gradient,
      blurSigma: 28,
      dimOpacity: 0.7,
    );

    final restored = AppearanceConfig.fromJson(original.toJson());
    expect(restored.themeMode, SonaThemeMode.amoled);
    expect(restored.accentHex, 0xFFFF8000);
    expect(restored.backgroundMode, SonaBackgroundMode.gradient);
    expect(restored.blurSigma, 28);
    expect(restored.dimOpacity, 0.7);
  });
}
