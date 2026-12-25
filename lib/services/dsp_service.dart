import 'dart:async';

import '../models/eq_profile.dart';
import 'database_service.dart';

class DspState {
  const DspState({
    required this.activeProfile,
    required this.globalProfile,
    required this.linkedProfiles,
    this.customPresets = const [],
    this.normalizerEnabled = true,
    this.activeDeviceKey,
    this.activeDeviceName,
  });

  final EqProfile activeProfile;
  final EqProfile globalProfile;
  final Map<String, EqProfile> linkedProfiles;
  final List<EqProfile> customPresets;
  final bool normalizerEnabled;
  final String? activeDeviceKey;
  final String? activeDeviceName;

  bool get isDeviceLinked =>
      activeDeviceKey != null && linkedProfiles.containsKey(activeDeviceKey);

  String get afChain =>
      activeProfile.buildMpvAfChain(normalizerEnabled: normalizerEnabled);
}

/// Manages 10/15/29-band EQ profiles, custom user presets, per-device
/// auto-switching, real-time volume normalizer (ON by default), and debounced
/// `mpv` filter emission so dragging sliders never causes audible crackles.
class DspService {
  DspService(this._db);

  final DatabaseService _db;
  final StreamController<DspState> _stateController =
      StreamController<DspState>.broadcast();
  final StreamController<String> _afChainController =
      StreamController<String>.broadcast();

  Timer? _debounce;
  EqProfile _globalProfile = EqProfile.flat();
  final Map<String, EqProfile> _linkedProfiles = {};
  final List<EqProfile> _customPresets = [];
  bool _normalizerEnabled = true;
  String? _activeDeviceKey;
  String? _activeDeviceName;

  Stream<DspState> get stateStream => _stateController.stream;
  Stream<String> get afChainStream => _afChainController.stream;

  EqProfile get activeProfile {
    if (_activeDeviceKey != null &&
        _linkedProfiles.containsKey(_activeDeviceKey)) {
      return _linkedProfiles[_activeDeviceKey]!;
    }
    return _globalProfile;
  }

  DspState get state => DspState(
        activeProfile: activeProfile,
        globalProfile: _globalProfile,
        linkedProfiles: Map.unmodifiable(_linkedProfiles),
        customPresets: List.unmodifiable(_customPresets),
        normalizerEnabled: _normalizerEnabled,
        activeDeviceKey: _activeDeviceKey,
        activeDeviceName: _activeDeviceName,
      );

  Future<void> init() async {
    final normSetting = await _db.getSetting('normalizer_enabled');
    _normalizerEnabled = normSetting == null ? true : normSetting == '1';

    final profiles = await _db.getEqProfiles();
    _linkedProfiles.clear();
    _customPresets.clear();
    for (final p in profiles) {
      if (p.isCustom) {
        _customPresets.add(p);
      } else if (p.deviceKey != null && p.deviceKey!.isNotEmpty) {
        _linkedProfiles[p.deviceKey!] = p;
      } else if (p.id == 'global_active') {
        _globalProfile = p;
      }
    }
    _emit(immediateFilter: true);
  }

  Future<void> saveCustomPreset(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final preset = activeProfile.copyWith(
      id: 'custom_${DateTime.now().microsecondsSinceEpoch}',
      name: trimmed,
      clearDeviceKey: true,
      isCustom: true,
      enabled: true,
      updatedAt: DateTime.now(),
    );
    _customPresets.insert(0, preset);
    await _db.upsertEqProfile(preset);
    _emit(immediateFilter: false);
  }

  Future<void> deleteCustomPreset(String id) async {
    _customPresets.removeWhere((p) => p.id == id);
    await _db.deleteEqProfile(id);
    _emit(immediateFilter: false);
  }

  /// Auto-loads a device-linked profile when available; otherwise inherits the
  /// current global preset.
  void onOutputDeviceChanged({
    required String? deviceKey,
    required String? deviceName,
  }) {
    if (_activeDeviceKey == deviceKey && _activeDeviceName == deviceName) {
      return;
    }
    _activeDeviceKey = deviceKey;
    _activeDeviceName = deviceName;
    _emit(immediateFilter: true);
  }

  Future<void> setNormalizerEnabled(bool enabled) async {
    _normalizerEnabled = enabled;
    await _db.setSetting('normalizer_enabled', enabled ? '1' : '0');
    _emit(immediateFilter: true);
  }

  Future<void> setEqEnabled(bool enabled) async {
    final updated = activeProfile.copyWith(
      enabled: enabled,
      updatedAt: DateTime.now(),
    );
    await _saveActiveProfile(updated, immediate: true);
  }

  Future<void> setBandCount(int count) async {
    final updated = activeProfile.withBandCount(count).copyWith(
          updatedAt: DateTime.now(),
        );
    await _saveActiveProfile(updated, immediate: true);
  }

  Future<void> setPreamp(double db) async {
    final updated = activeProfile.copyWith(
      preampDb: db.clamp(-12.0, 12.0).toDouble(),
      updatedAt: DateTime.now(),
    );
    await _saveActiveProfile(updated, immediate: false);
  }

  Future<void> setBandGain(int index, double db) async {
    final gains = List<double>.from(activeProfile.gainsDb);
    if (index < 0 || index >= gains.length) return;
    gains[index] = db.clamp(-12.0, 12.0).toDouble();
    final updated = activeProfile.copyWith(
      gainsDb: gains,
      updatedAt: DateTime.now(),
    );
    await _saveActiveProfile(updated, immediate: false);
  }

  Future<void> applyPreset(EqProfile preset) async {
    final targetBands = activeProfile.bandCount;
    final adapted = preset.withBandCount(targetBands);
    final updated = activeProfile.copyWith(
      name: preset.name,
      gainsDb: adapted.gainsDb,
      preampDb: preset.preampDb,
      enabled: true,
      updatedAt: DateTime.now(),
    );
    await _saveActiveProfile(updated, immediate: true);
  }

  Future<void> toggleLinkToCurrentDevice(bool link) async {
    final key = _activeDeviceKey;
    if (key == null || key.isEmpty) return;

    if (link) {
      final profile = _globalProfile.copyWith(
        id: 'device_$key',
        name: _activeDeviceName ?? 'Device Profile',
        deviceKey: key,
        updatedAt: DateTime.now(),
      );
      _linkedProfiles[key] = profile;
      await _db.upsertEqProfile(profile);
    } else {
      final removed = _linkedProfiles.remove(key);
      if (removed != null) {
        await _db.deleteEqProfile(removed.id);
      }
    }
    _emit(immediateFilter: true);
  }

  Future<void> _saveActiveProfile(
    EqProfile updated, {
    required bool immediate,
  }) async {
    if (updated.deviceKey != null && updated.deviceKey!.isNotEmpty) {
      _linkedProfiles[updated.deviceKey!] = updated;
    } else {
      _globalProfile = updated.copyWith(id: 'global_active', clearDeviceKey: true);
    }
    _emit(immediateFilter: immediate);
    await _db.upsertEqProfile(
      updated.deviceKey != null ? updated : _globalProfile,
    );
  }

  void _emit({required bool immediateFilter}) {
    if (!_stateController.isClosed) _stateController.add(state);

    if (immediateFilter) {
      _debounce?.cancel();
      if (!_afChainController.isClosed) {
        _afChainController.add(state.afChain);
      }
    } else {
      // 80ms debounce prevents audible crackles while dragging EQ sliders.
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 80), () {
        if (!_afChainController.isClosed) {
          _afChainController.add(state.afChain);
        }
      });
    }
  }

  void dispose() {
    _debounce?.cancel();
    _stateController.close();
    _afChainController.close();
  }
}
