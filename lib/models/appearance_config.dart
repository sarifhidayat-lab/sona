import 'package:flutter/material.dart';

enum SonaThemeMode {
  system,
  light,
  dark,
  amoled;

  static SonaThemeMode fromName(String? value) => SonaThemeMode.values.firstWhere(
        (m) => m.name == value,
        orElse: () => SonaThemeMode.system,
      );
}

enum SonaBackgroundMode {
  artwork,
  solid,
  gradient,
  customImage;

  static SonaBackgroundMode fromName(String? value) =>
      SonaBackgroundMode.values.firstWhere(
        (m) => m.name == value,
        orElse: () => SonaBackgroundMode.artwork,
      );
}

class AppearanceConfig {
  const AppearanceConfig({
    this.themeMode = SonaThemeMode.system,
    this.accentHex = 0xFFE10600,
    this.backgroundMode = SonaBackgroundMode.artwork,
    this.customImagePath,
    this.blurSigma = 36,
    this.dimOpacity = 0.62,
  });

  /// F1 constructor livery accent presets.
  static const List<int> accentPresets = [
    0xFFE10600, // F1 Racing Red (Scuderia)
    0xFFFF8000, // Papaya Orange (McLaren)
    0xFF00D2BE, // Petronas Teal (Mercedes)
    0xFF3671C6, // Oracle Blue (Red Bull)
    0xFF229971, // British Racing Green (Aston Martin)
    0xFFF59E0B, // Telemetry Amber
  ];

  static const Map<int, String> accentLabels = {
    0xFFE10600: 'Racing Red',
    0xFFFF8000: 'Papaya',
    0xFF00D2BE: 'Petronas',
    0xFF3671C6: 'Oracle Blue',
    0xFF229971: 'Racing Green',
    0xFFF59E0B: 'Telemetry',
  };

  final SonaThemeMode themeMode;
  final int accentHex;
  final SonaBackgroundMode backgroundMode;
  final String? customImagePath;
  final double blurSigma;
  final double dimOpacity;

  Color get accentColor => Color(accentHex);

  ThemeMode get flutterThemeMode => switch (themeMode) {
        SonaThemeMode.system => ThemeMode.system,
        SonaThemeMode.light => ThemeMode.light,
        SonaThemeMode.dark || SonaThemeMode.amoled => ThemeMode.dark,
      };

  Map<String, dynamic> toJson() => {
        'themeMode': themeMode.name,
        'accentHex': accentHex,
        'backgroundMode': backgroundMode.name,
        'blurSigma': blurSigma,
        'dimOpacity': dimOpacity,
      };

  factory AppearanceConfig.fromJson(Map<String, dynamic> json) =>
      AppearanceConfig(
        themeMode: SonaThemeMode.fromName(json['themeMode'] as String?),
        accentHex: (json['accentHex'] as int?) ?? 0xFFE10600,
        backgroundMode:
            SonaBackgroundMode.fromName(json['backgroundMode'] as String?),
        blurSigma: ((json['blurSigma'] as num?) ?? 36).toDouble(),
        dimOpacity: ((json['dimOpacity'] as num?) ?? 0.62).toDouble(),
      );

  AppearanceConfig copyWith({
    SonaThemeMode? themeMode,
    int? accentHex,
    SonaBackgroundMode? backgroundMode,
    String? customImagePath,
    bool clearCustomImage = false,
    double? blurSigma,
    double? dimOpacity,
  }) =>
      AppearanceConfig(
        themeMode: themeMode ?? this.themeMode,
        accentHex: accentHex ?? this.accentHex,
        backgroundMode: backgroundMode ?? this.backgroundMode,
        customImagePath:
            clearCustomImage ? null : (customImagePath ?? this.customImagePath),
        blurSigma: blurSigma ?? this.blurSigma,
        dimOpacity: dimOpacity ?? this.dimOpacity,
      );
}
