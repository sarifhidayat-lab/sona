import 'dart:convert';
import 'dart:math' as math;

class EqBands {
  static const List<int> ten = [
    31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000,
  ];

  static const List<int> fifteen = [
    25, 40, 63, 100, 160, 250, 400, 630, 1000, 1600, 2500, 4000, 6300, 10000, 16000,
  ];

  /// 29-band ISO 1/3-octave graphic EQ (25 Hz to 16 kHz).
  static const List<int> twentyNine = [
    25, 31, 40, 50, 63, 80, 100, 125, 160, 200,
    250, 315, 400, 500, 630, 800, 1000, 1250, 1600, 2000,
    2500, 3150, 4000, 5000, 6300, 8000, 10000, 12500, 16000,
  ];

  static List<int> frequenciesFor(int count) => switch (count) {
        15 => fifteen,
        29 => twentyNine,
        _ => ten,
      };

  /// Octave bandwidth matched to band density so adjacent bands don't overlap.
  static double octaveWidthFor(int count) => switch (count) {
        15 => 0.667,
        29 => 0.333,
        _ => 1.0,
      };

  static String formatFreq(int hz) =>
      hz >= 1000 ? '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)}k' : '$hz';
}

class EqProfile {
  const EqProfile({
    required this.id,
    required this.name,
    this.deviceKey,
    this.bandCount = 10,
    this.preampDb = 0.0,
    required this.gainsDb,
    this.enabled = true,
    this.isCustom = false,
    required this.updatedAt,
  });

  final String id;
  final String name;

  /// Null means global/manual preset; non-null links profile to an audio output
  /// device route ID/name.
  final String? deviceKey;

  final int bandCount;
  final double preampDb;
  final List<double> gainsDb;
  final bool enabled;
  final bool isCustom;
  final DateTime updatedAt;

  List<int> get frequencies => EqBands.frequenciesFor(bandCount);

  static EqProfile flat({
    String id = 'global_flat',
    String name = 'Flat',
    String? deviceKey,
    int bandCount = 10,
  }) =>
      EqProfile(
        id: id,
        name: name,
        deviceKey: deviceKey,
        bandCount: bandCount,
        gainsDb: List<double>.filled(bandCount, 0.0),
        updatedAt: DateTime.now(),
      );

  static List<EqProfile> builtInPresets() => [
        flat(id: 'preset_flat', name: 'Flat'),
        EqProfile(
          id: 'preset_bass',
          name: 'Bass Boost',
          gainsDb: const [6, 5, 4, 2, 0, 0, 0, 0, 1, 1],
          updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
        ),
        EqProfile(
          id: 'preset_vocal',
          name: 'Vocal',
          gainsDb: const [-2, -1, 0, 2, 4, 4, 3, 1, 0, -1],
          updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
        ),
        EqProfile(
          id: 'preset_treble',
          name: 'Treble',
          gainsDb: const [-1, -1, 0, 0, 0, 1, 3, 4, 5, 6],
          updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
        ),
        EqProfile(
          id: 'preset_acoustic',
          name: 'Acoustic',
          gainsDb: const [3, 2, 1, 0, 1, 2, 2, 3, 3, 2],
          updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
        ),
        EqProfile(
          id: 'preset_electronic',
          name: 'Electronic',
          gainsDb: const [5, 4, 2, 0, -1, 1, 2, 4, 4, 3],
          updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
        ),
        EqProfile(
          id: 'preset_latenight',
          name: 'Late Night',
          gainsDb: const [2, 2, 1, 0, -1, -1, 0, 1, 1, 0],
          updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
        ),
      ];

  /// Smoothly interpolates gains in log-frequency space when switching between
  /// 10, 15, and 29 bands.
  EqProfile withBandCount(int targetCount) {
    if (targetCount == bandCount && gainsDb.length == targetCount) return this;
    final srcFreqs = EqBands.frequenciesFor(gainsDb.length);
    final dstFreqs = EqBands.frequenciesFor(targetCount);
    final interpolated = dstFreqs.map((f) {
      final logF = math.log(f);
      if (f <= srcFreqs.first) return gainsDb.first;
      if (f >= srcFreqs.last) return gainsDb.last;
      for (var i = 0; i < srcFreqs.length - 1; i++) {
        final f0 = srcFreqs[i];
        final f1 = srcFreqs[i + 1];
        if (f >= f0 && f <= f1) {
          final log0 = math.log(f0);
          final log1 = math.log(f1);
          final t = (logF - log0) / (log1 - log0);
          return gainsDb[i] + (gainsDb[i + 1] - gainsDb[i]) * t;
        }
      }
      return 0.0;
    }).map((v) => v.clamp(-12.0, 12.0).toDouble()).toList();

    return copyWith(bandCount: targetCount, gainsDb: interpolated);
  }

  /// Builds a single low-overhead `mpv` `af` filter chain combining:
  /// - optional preamp volume adjustment
  /// - 10/15/29-band FFmpeg peaking equalizer (`lavfi=[...]`)
  /// - optional real-time `dynaudnorm` loudness normalizer
  /// - `alimiter` anti-clipping safeguard whenever EQ boost or normalizer is active
  String buildMpvAfChain({required bool normalizerEnabled}) {
    final filters = <String>[];

    if (enabled) {
      if (preampDb.abs() >= 0.1) {
        filters.add('volume=volume=${preampDb.toStringAsFixed(1)}dB');
      }
      final freqs = EqBands.frequenciesFor(bandCount);
      final w = EqBands.octaveWidthFor(bandCount);
      for (var i = 0; i < freqs.length && i < gainsDb.length; i++) {
        final g = gainsDb[i];
        if (g.abs() < 0.05) continue;
        filters.add(
          'equalizer=f=${freqs[i]}:width_type=o:w=$w:g=${g.toStringAsFixed(1)}',
        );
      }
    }

    if (normalizerEnabled) {
      filters.add('dynaudnorm=f=250:g=31:p=0.90:m=3.0:c=1');
    }

    if (filters.isEmpty) return '';

    // Anti-clipping limiter at the end of the graph.
    filters.add('alimiter=limit=0.95:attack=5:release=50');
    return 'lavfi=[${filters.join(',')}]';
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'device_key': deviceKey,
        'band_count': bandCount,
        'preamp_db': preampDb,
        'gains_json': jsonEncode(gainsDb),
        'enabled': enabled ? 1 : 0,
        'is_custom': isCustom ? 1 : 0,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory EqProfile.fromMap(Map<String, dynamic> map) {
    final rawGains = (jsonDecode(map['gains_json'] as String) as List<dynamic>)
        .map((e) => (e as num).toDouble())
        .toList();
    return EqProfile(
      id: map['id'] as String,
      name: map['name'] as String,
      deviceKey: map['device_key'] as String?,
      bandCount: (map['band_count'] as int?) ?? rawGains.length,
      preampDb: ((map['preamp_db'] as num?) ?? 0).toDouble(),
      gainsDb: rawGains,
      enabled: ((map['enabled'] as int?) ?? 1) == 1,
      isCustom: ((map['is_custom'] as int?) ?? 0) == 1,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (map['updated_at'] as int?) ?? 0,
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'deviceKey': deviceKey,
        'bandCount': bandCount,
        'preampDb': preampDb,
        'gainsDb': gainsDb,
        'enabled': enabled,
        'isCustom': isCustom,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  factory EqProfile.fromJson(Map<String, dynamic> json) {
    final rawGains = ((json['gainsDb'] as List<dynamic>?) ?? const [])
        .map((e) => (e as num).toDouble())
        .toList();
    return EqProfile(
      id: json['id'] as String,
      name: json['name'] as String,
      deviceKey: json['deviceKey'] as String?,
      bandCount: (json['bandCount'] as int?) ?? rawGains.length,
      preampDb: ((json['preampDb'] as num?) ?? 0).toDouble(),
      gainsDb: rawGains,
      enabled: (json['enabled'] as bool?) ?? true,
      isCustom: (json['isCustom'] as bool?) ?? false,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (json['updatedAt'] as int?) ?? 0,
      ),
    );
  }

  EqProfile copyWith({
    String? id,
    String? name,
    String? deviceKey,
    bool clearDeviceKey = false,
    int? bandCount,
    double? preampDb,
    List<double>? gainsDb,
    bool? enabled,
    bool? isCustom,
    DateTime? updatedAt,
  }) =>
      EqProfile(
        id: id ?? this.id,
        name: name ?? this.name,
        deviceKey: clearDeviceKey ? null : (deviceKey ?? this.deviceKey),
        bandCount: bandCount ?? this.bandCount,
        preampDb: preampDb ?? this.preampDb,
        gainsDb: gainsDb ?? this.gainsDb,
        enabled: enabled ?? this.enabled,
        isCustom: isCustom ?? this.isCustom,
        updatedAt: updatedAt ?? this.updatedAt,
      );
}
