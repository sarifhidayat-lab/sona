import 'dart:async';

import 'package:audio_output_picker/audio_output_picker.dart';
import 'package:flutter/material.dart';

import 'dsp_service.dart';

/// Wraps `audio_output_picker` to display live active device name/icon on
/// Now Playing, open the quick selector sheet, and trigger automatic per-device
/// EQ profile switching in [DspService].
class AudioOutputService {
  AudioOutputService(this._dsp);

  final DspService _dsp;
  final AudioOutputPicker _picker = AudioOutputPicker();
  final StreamController<AudioOutputDevice?> _deviceController =
      StreamController<AudioOutputDevice?>.broadcast();

  StreamSubscription<List<AudioOutputDevice>>? _sub;
  AudioOutputDevice? _currentDevice;

  AudioOutputDevice? get currentDevice => _currentDevice;
  Stream<AudioOutputDevice?> get currentDeviceStream =>
      _deviceController.stream;

  Future<void> init() async {
    try {
      await _picker.requestBluetoothPermission();
    } catch (_) {}
    await _refreshCurrent();
    _sub = _picker.onOutputsChanged.listen((_) {
      unawaited(_refreshCurrent());
    });
  }

  Future<void> _refreshCurrent() async {
    try {
      final dev = await _picker.getCurrentAudioOutput();
      _currentDevice = dev;
      if (!_deviceController.isClosed) _deviceController.add(dev);
      _dsp.onOutputDeviceChanged(
        deviceKey: dev?.id,
        deviceName: dev?.name,
      );
    } catch (_) {
      // Safe fallback in headless/test environments.
    }
  }

  Future<void> showOutputPicker(BuildContext context) async {
    try {
      await _picker.showAudioOutputPickerPopup(context: context);
      await _refreshCurrent();
    } catch (_) {}
  }

  static IconData iconForType(AudioOutputType? type) => switch (type) {
        AudioOutputType.bluetooth => Icons.bluetooth_audio_rounded,
        AudioOutputType.wiredHeadphones => Icons.headphones_rounded,
        AudioOutputType.usb => Icons.usb_rounded,
        AudioOutputType.airPlay => Icons.airplay_rounded,
        AudioOutputType.hdmi => Icons.tv_rounded,
        AudioOutputType.receiver => Icons.phone_in_talk_rounded,
        _ => Icons.volume_up_rounded,
      };

  void dispose() {
    _sub?.cancel();
    _deviceController.close();
  }
}
