import 'package:flutter_test/flutter_test.dart';
import 'package:sona/core/visualizer_engine.dart';
import 'package:sona/models/visualizer_style.dart';

void main() {
  group('VisualizerStyle', () {
    test('parses stored values and cycles active styles', () {
      expect(VisualizerStyle.fromStorage('bars'), VisualizerStyle.bars);
      expect(VisualizerStyle.fromStorage('wave'), VisualizerStyle.wave);
      expect(VisualizerStyle.fromStorage('radial'), VisualizerStyle.radial);
      expect(VisualizerStyle.fromStorage('halo'), VisualizerStyle.radial);
      expect(VisualizerStyle.fromStorage('off'), VisualizerStyle.off);
      expect(VisualizerStyle.fromStorage(null), VisualizerStyle.bars);
      expect(VisualizerStyle.fromStorage('unknown'), VisualizerStyle.bars);

      expect(VisualizerStyle.bars.nextActive(), VisualizerStyle.wave);
      expect(VisualizerStyle.wave.nextActive(), VisualizerStyle.radial);
      expect(VisualizerStyle.radial.nextActive(), VisualizerStyle.bars);
      expect(VisualizerStyle.off.nextActive(), VisualizerStyle.bars);
    });
  });

  group('VisualizerEngine', () {
    test('rises when playing and clamps all bands and peaks to [0, 1]', () {
      final engine = VisualizerEngine(bandCount: 32);
      expect(engine.isSettled, isTrue);

      for (var i = 0; i < 30; i++) {
        engine.step(
          dt: 1 / 60,
          isPlaying: true,
          isBuffering: false,
          gain: 1.0,
          speed: 1.0,
          seed: 12345,
        );
      }

      expect(engine.isSettled, isFalse);
      for (var i = 0; i < engine.bandCount; i++) {
        expect(engine.bands[i], inInclusiveRange(0.0, 1.0));
        expect(engine.peaks[i], inInclusiveRange(engine.bands[i], 1.0));
      }
      expect(engine.bands.any((b) => b > 0.15), isTrue);
    });

    test('decays smoothly back to settled zero when paused or muted', () {
      final engine = VisualizerEngine(bandCount: 16);
      for (var i = 0; i < 20; i++) {
        engine.step(
          dt: 1 / 60,
          isPlaying: true,
          isBuffering: false,
          gain: 1.0,
          speed: 1.0,
          seed: 7,
        );
      }
      expect(engine.isSettled, isFalse);

      for (var i = 0; i < 180; i++) {
        engine.step(
          dt: 1 / 60,
          isPlaying: false,
          isBuffering: false,
          gain: 1.0,
          speed: 1.0,
          seed: 7,
        );
      }
      expect(engine.isSettled, isTrue);
    });

    test('uses externalBins when provided for real-time FFT', () {
      final engine = VisualizerEngine(bandCount: 8);
      final fft = [0.9, 0.8, 0.2, 0.1, 0.0, 0.0, 0.5, 1.0];

      for (var i = 0; i < 40; i++) {
        engine.step(
          dt: 1 / 60,
          isPlaying: true,
          isBuffering: false,
          gain: 1.0,
          speed: 1.0,
          seed: 1,
          externalBins: fft,
        );
      }

      expect(engine.bands[0], greaterThan(0.75));
      expect(engine.bands[4], lessThan(0.05));
      expect(engine.bands[7], greaterThan(0.85));
    });
  });
}
