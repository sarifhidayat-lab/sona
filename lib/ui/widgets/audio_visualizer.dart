import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/visualizer_engine.dart';
import '../../models/visualizer_style.dart';
import '../../state/providers.dart';
import 'glass_surface.dart';

enum AudioVisualizerMode { full, compact }

/// Isolated 60fps `RepaintBoundary` Audio Visualizer widget.
///
/// Automatically pauses its [Ticker] when paused/muted (after bars settle to
/// zero) or when [VisualizerStyle.off] is selected, so idle CPU usage is zero.
class AudioVisualizer extends ConsumerStatefulWidget {
  const AudioVisualizer({
    super.key,
    this.mode = AudioVisualizerMode.full,
    this.bandCount = 32,
    this.height,
    this.styleOverride,
    this.centerChild,
    this.allowTapToCycle = false,
  });

  final AudioVisualizerMode mode;
  final int bandCount;
  final double? height;
  final VisualizerStyle? styleOverride;
  final Widget? centerChild;
  final bool allowTapToCycle;

  @override
  ConsumerState<AudioVisualizer> createState() => _AudioVisualizerState();
}

class _AudioVisualizerState extends ConsumerState<AudioVisualizer>
    with SingleTickerProviderStateMixin {
  late final VisualizerEngine _engine;
  late final Ticker _ticker;
  final ValueNotifier<int> _frameTick = ValueNotifier<int>(0);
  Duration _lastElapsed = Duration.zero;

  StreamSubscription<List<double>>? _fftSub;
  List<double>? _latestFft;
  DateTime _latestFftAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _fftSubscribed = false;

  @override
  void initState() {
    super.initState();
    _engine = VisualizerEngine(bandCount: widget.bandCount);
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _fftSub?.cancel();
    _ticker.dispose();
    _frameTick.dispose();
    super.dispose();
  }

  void _syncFftSubscription(bool realFftEnabled, VisualizerStyle style) {
    final shouldListen = realFftEnabled && style != VisualizerStyle.off;
    if (shouldListen == _fftSubscribed) return;
    _fftSubscribed = shouldListen;
    _fftSub?.cancel();
    _fftSub = null;
    _latestFft = null;

    if (shouldListen) {
      final svc = ref.read(visualizerServiceProvider);
      _fftSub = svc.fftStream.listen((bins) {
        _latestFft = bins;
        _latestFftAt = DateTime.now();
      });
    }
  }

  void _syncTicker(bool isPlaying, VisualizerStyle style) {
    if (style == VisualizerStyle.off) {
      if (_ticker.isActive) _ticker.stop();
      return;
    }
    if (isPlaying && !_ticker.isActive) {
      _lastElapsed = Duration.zero;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;
    final dt = _lastElapsed == Duration.zero
        ? (1.0 / 60.0)
        : ((elapsed - _lastElapsed).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastElapsed = elapsed;

    final handler = ref.read(audioHandlerProvider);
    final snap = ref.read(playbackSnapshotProvider).value ?? handler.snapshot;
    final VisualizerStyle style =
        widget.styleOverride ?? ref.read(visualizerStyleProvider);

    if (style == VisualizerStyle.off) {
      _ticker.stop();
      return;
    }

    final fftFresh = _latestFft != null &&
        DateTime.now().difference(_latestFftAt) <
            const Duration(milliseconds: 350);

    _engine.step(
      dt: dt,
      isPlaying: snap.isPlaying,
      isBuffering: snap.isBuffering,
      gain: snap.isMuted ? 0.0 : snap.volume,
      speed: snap.playbackSpeed,
      seed: snap.currentTrack?.key.hashCode ?? 42,
      externalBins: fftFresh ? _latestFft : null,
    );

    _frameTick.value = (_frameTick.value + 1) & 0x7fffffff;

    if (!snap.isPlaying && _engine.isSettled) {
      _ticker.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final VisualizerStyle style =
        widget.styleOverride ?? ref.watch(visualizerStyleProvider);
    final realFft = ref.watch(visualizerRealFftProvider);
    final handler = ref.watch(audioHandlerProvider);
    final snap = ref.watch(playbackSnapshotProvider).value ?? handler.snapshot;
    final accent = Theme.of(context).colorScheme.primary;

    _syncFftSubscription(realFft, style);
    _syncTicker(snap.isPlaying, style);

    if (style == VisualizerStyle.off) {
      return widget.centerChild ?? const SizedBox.shrink();
    }

    final effectiveStyle = widget.mode == AudioVisualizerMode.compact &&
            style == VisualizerStyle.radial
        ? VisualizerStyle.bars
        : style;

    if (widget.mode == AudioVisualizerMode.compact) {
      return RepaintBoundary(
        child: SizedBox(
          height: widget.height ?? 24,
          width: double.infinity,
          child: CustomPaint(
            painter: _VisualizerPainter(
              engine: _engine,
              style: effectiveStyle,
              accent: accent,
              compact: true,
              repaint: _frameTick,
            ),
          ),
        ),
      );
    }

    // Full mode: Radial halo wraps centerChild (artwork); Bars/Wave renders in
    // a chamfered telemetry glass housing with tap-to-cycle style.
    if (effectiveStyle == VisualizerStyle.radial &&
        widget.centerChild != null) {
      return RepaintBoundary(
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: widget.allowTapToCycle
              ? () => ref.read(visualizerStyleProvider.notifier).cycleActive()
              : null,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _VisualizerPainter(
                    engine: _engine,
                    style: VisualizerStyle.radial,
                    accent: accent,
                    compact: false,
                    repaint: _frameTick,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(28),
                child: widget.centerChild!,
              ),
            ],
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: GestureDetector(
        onTap: widget.allowTapToCycle
            ? () => ref.read(visualizerStyleProvider.notifier).cycleActive()
            : null,
        child: GlassSurface(
          borderRadius: 14,
          showCarbonWeave: true,
          accentStripe: true,
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(Icons.equalizer_rounded, size: 16, color: accent),
                  const SizedBox(width: 6),
                  Text(
                    'SPECTRUM • ${effectiveStyle.label.toUpperCase()}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                      color: accent,
                    ),
                  ),
                  const Spacer(),
                  if (realFft)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        color: accent.withValues(alpha: 0.18),
                      ),
                      child: Text(
                        'LIVE FFT',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                          color: accent,
                        ),
                      ),
                    ),
                  if (widget.allowTapToCycle) ...[
                    const SizedBox(width: 8),
                    Text(
                      'TAP TO CYCLE',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontSize: 10,
                            letterSpacing: 0.7,
                          ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: SizedBox.expand(
                  child: CustomPaint(
                    painter: _VisualizerPainter(
                      engine: _engine,
                      style: effectiveStyle,
                      accent: accent,
                      compact: false,
                      repaint: _frameTick,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VisualizerPainter extends CustomPainter {
  _VisualizerPainter({
    required this.engine,
    required this.style,
    required this.accent,
    required this.compact,
    super.repaint,
  });

  final VisualizerEngine engine;
  final VisualizerStyle style;
  final Color accent;
  final bool compact;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    switch (style) {
      case VisualizerStyle.bars:
        _paintBars(canvas, size);
        break;
      case VisualizerStyle.wave:
        _paintWave(canvas, size);
        break;
      case VisualizerStyle.radial:
        _paintRadial(canvas, size);
        break;
      case VisualizerStyle.off:
        break;
    }
  }

  void _paintBars(Canvas canvas, Size size) {
    final n = engine.bandCount;
    final gap = compact ? 3.0 : 4.0;
    final barW = ((size.width - gap * (n - 1)) / n).clamp(2.0, 24.0);
    final totalW = barW * n + gap * (n - 1);
    final startX = (size.width - totalW) / 2;

    final trackPaint = Paint()
      ..color = Colors.white.withValues(alpha: compact ? 0.06 : 0.08);
    final barPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [
          accent.withValues(alpha: 0.45),
          accent,
          Color.lerp(accent, Colors.white, 0.45)!,
        ],
      ).createShader(Offset.zero & size);
    final peakPaint = Paint()
      ..color = Color.lerp(accent, Colors.white, 0.65)!;

    final radius = Radius.circular(compact ? 1.5 : 2.5);
    final segStep = compact ? 5.0 : 7.0;
    final segGap = compact ? 1.5 : 2.0;

    for (var i = 0; i < n; i++) {
      final x = startX + i * (barW + gap);
      final level = engine.bands[i];
      final peak = engine.peaks[i];

      // Subtle background bar track
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, 0, barW, size.height),
          radius,
        ),
        trackPaint,
      );

      final barH = (level * size.height).clamp(0.0, size.height);
      if (barH > 1.0) {
        if (compact) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(x, size.height - barH, barW, barH),
              radius,
            ),
            barPaint,
          );
        } else {
          // Segmented LED telemetry blocks
          var y = size.height;
          while (y > size.height - barH) {
            final segH = math.min(segStep - segGap, y - (size.height - barH));
            if (segH > 0.5) {
              canvas.drawRRect(
                RRect.fromRectAndRadius(
                  Rect.fromLTWH(x, y - segH, barW, segH),
                  const Radius.circular(1.5),
                ),
                barPaint,
              );
            }
            y -= segStep;
          }
        }
      }

      if (peak > 0.03) {
        final peakY =
            (size.height - peak * size.height).clamp(0.0, size.height - 2.5);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, peakY, barW, compact ? 2.0 : 2.8),
            const Radius.circular(1.2),
          ),
          peakPaint,
        );
      }
    }
  }

  void _paintWave(Canvas canvas, Size size) {
    final n = engine.bandCount;
    final midY = size.height / 2;
    final ampMax = size.height * (compact ? 0.46 : 0.44);

    final topPath = Path()..moveTo(0, midY);
    final botPath = Path()..moveTo(0, midY);

    for (var i = 0; i < n; i++) {
      final x = (i / (n - 1)) * size.width;
      final amp = engine.bands[i] * ampMax;
      if (i == 0) {
        topPath.lineTo(x, midY - amp);
        botPath.lineTo(x, midY + amp);
      } else {
        final prevX = ((i - 1) / (n - 1)) * size.width;
        final prevAmp = engine.bands[i - 1] * ampMax;
        final cx = (prevX + x) / 2;
        topPath.cubicTo(cx, midY - prevAmp, cx, midY - amp, x, midY - amp);
        botPath.cubicTo(cx, midY + prevAmp, cx, midY + amp, x, midY + amp);
      }
    }

    final fillPath = Path.from(topPath)
      ..lineTo(size.width, midY)
      ..lineTo(0, midY)
      ..close();
    final botFill = Path.from(botPath)
      ..lineTo(size.width, midY)
      ..lineTo(0, midY)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          accent.withValues(alpha: 0.42),
          accent.withValues(alpha: 0.06),
          accent.withValues(alpha: 0.42),
        ],
      ).createShader(Offset.zero & size);

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(botFill, fillPaint);

    final strokePaint = Paint()
      ..color = Color.lerp(accent, Colors.white, 0.30)!
      ..style = PaintingStyle.stroke
      ..strokeWidth = compact ? 1.6 : 2.2
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(topPath, strokePaint);
    canvas.drawPath(botPath, strokePaint);
  }

  void _paintRadial(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final minSide = math.min(size.width, size.height);
    final innerR = minSide * 0.37;
    final maxBarLen = minSide * 0.12;
    final n = engine.bandCount;

    final ringPaint = Paint()
      ..color = accent.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawCircle(center, innerR, ringPaint);

    final barPaint = Paint()
      ..color = accent
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    final peakPaint = Paint()
      ..color = Color.lerp(accent, Colors.white, 0.55)!
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < n; i++) {
      final angle = (i / n) * math.pi * 2 - math.pi / 2;
      final cosA = math.cos(angle);
      final sinA = math.sin(angle);
      final len = 3.0 + engine.bands[i] * maxBarLen;
      final p0 = Offset(center.dx + cosA * innerR, center.dy + sinA * innerR);
      final p1 = Offset(
        center.dx + cosA * (innerR + len),
        center.dy + sinA * (innerR + len),
      );
      canvas.drawLine(p0, p1, barPaint);

      if (engine.peaks[i] > 0.04) {
        final peakR = innerR + 4.0 + engine.peaks[i] * maxBarLen;
        final pk0 = Offset(center.dx + cosA * peakR, center.dy + sinA * peakR);
        final pk1 = Offset(
          center.dx + cosA * (peakR + 2.5),
          center.dy + sinA * (peakR + 2.5),
        );
        canvas.drawLine(pk0, pk1, peakPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _VisualizerPainter oldDelegate) =>
      oldDelegate.style != style ||
      oldDelegate.accent != accent ||
      oldDelegate.compact != compact;
}
