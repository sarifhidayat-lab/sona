import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sona/models/appearance_config.dart';

void main() {
  test('AppearanceConfig defaults match locked design decisions', () {
    const cfg = AppearanceConfig();
    expect(cfg.themeMode, SonaThemeMode.system);
    expect(cfg.backgroundMode, SonaBackgroundMode.artwork);
    expect(cfg.flutterThemeMode, ThemeMode.system);
  });

  test('AMOLED maps to dark ThemeMode and preserves custom copyWith fields', () {
    const cfg = AppearanceConfig();
    final next = cfg.copyWith(
      themeMode: SonaThemeMode.amoled,
      backgroundMode: SonaBackgroundMode.customImage,
      blurSigma: 24,
      dimOpacity: 0.5,
    );
    expect(next.flutterThemeMode, ThemeMode.dark);
    expect(next.backgroundMode, SonaBackgroundMode.customImage);
    expect(next.blurSigma, 24);
    expect(next.dimOpacity, 0.5);
  });
}
