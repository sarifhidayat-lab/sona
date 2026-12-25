/// Visual style for Sona's 60fps Audio Visualizer.
enum VisualizerStyle {
  bars('bars', 'Bars', 'Segmented LED spectrum with peak-hold caps'),
  wave('wave', 'Wave', 'Mirrored glowing oscillation wave'),
  radial('radial', 'Halo', 'Circular spectrum ring around album art'),
  off('off', 'Off', 'Disabled (zero background animation)');

  const VisualizerStyle(this.storageValue, this.label, this.description);

  final String storageValue;
  final String label;
  final String description;

  static const String styleSettingKey = 'visualizer_style';
  static const String realFftSettingKey = 'visualizer_real_fft';

  static VisualizerStyle fromStorage(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'wave':
        return VisualizerStyle.wave;
      case 'radial':
      case 'halo':
        return VisualizerStyle.radial;
      case 'off':
        return VisualizerStyle.off;
      case 'bars':
      default:
        return VisualizerStyle.bars;
    }
  }

  /// Cycles through the active visual styles (`bars` -> `wave` -> `radial` -> `bars`).
  VisualizerStyle nextActive() => switch (this) {
        VisualizerStyle.bars => VisualizerStyle.wave,
        VisualizerStyle.wave => VisualizerStyle.radial,
        VisualizerStyle.radial => VisualizerStyle.bars,
        VisualizerStyle.off => VisualizerStyle.bars,
      };
}
