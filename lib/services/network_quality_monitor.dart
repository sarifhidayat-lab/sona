import 'dart:async';

enum NetworkTier { slow, normal, fast }

/// Pure-Dart EWMA throughput & playback-stall detector with anti-ping-pong
/// hysteresis so adaptive quality switching never loops on switch-induced
/// buffering events.
class NetworkQualityMonitor {
  NetworkQualityMonitor({
    this.slowThresholdKbps = 160,
    this.fastThresholdKbps = 400,
    this.switchSuppressionDuration = const Duration(seconds: 4),
    this.stallWindow = const Duration(seconds: 20),
    this.stallsToDowngrade = 2,
    this.recoveryHoldDuration = const Duration(seconds: 15),
    this.switchCooldown = const Duration(seconds: 25),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final double slowThresholdKbps;
  final double fastThresholdKbps;
  final Duration switchSuppressionDuration;
  final Duration stallWindow;
  final int stallsToDowngrade;
  final Duration recoveryHoldDuration;
  final Duration switchCooldown;
  final DateTime Function() _clock;

  final StreamController<NetworkTier> _tierController =
      StreamController<NetworkTier>.broadcast();

  NetworkTier _currentTier = NetworkTier.fast;
  double? _ewmaKbps;
  DateTime? _suppressStallsUntil;
  DateTime? _lastSwitchAt;
  DateTime? _recoveryCandidateSince;
  final List<DateTime> _recentStalls = [];

  NetworkTier get currentTier => _currentTier;
  double? get estimatedKbps => _ewmaKbps;
  Stream<NetworkTier> get tierStream => _tierController.stream;

  /// Suppresses buffering-stall detection right after a manual seek or quality
  /// switch so `just_audio` re-buffering does not trigger a downgrade loop.
  void notifySeekOrSwitch() {
    final now = _clock();
    _suppressStallsUntil = now.add(switchSuppressionDuration);
    _lastSwitchAt = now;
  }

  /// Reports observed HTTP transfer throughput from streaming/downloads.
  void reportSample({required int bytes, required Duration elapsed}) {
    if (bytes <= 0 || elapsed.inMilliseconds <= 0) return;
    final kbps = (bytes * 8.0) / elapsed.inMilliseconds;
    _ewmaKbps =
        _ewmaKbps == null ? kbps : (0.3 * kbps) + (0.7 * _ewmaKbps!);
    _evaluateTier(_clock());
  }

  /// Reports a genuine playback stall (`ProcessingState.buffering`).
  void reportStall() {
    final now = _clock();
    if (_suppressStallsUntil != null && now.isBefore(_suppressStallsUntil!)) {
      return;
    }

    _recentStalls.add(now);
    _recentStalls.removeWhere((t) => now.difference(t) > stallWindow);
    _recoveryCandidateSince = null;

    if (_recentStalls.length >= stallsToDowngrade &&
        _currentTier != NetworkTier.slow &&
        _canSwitch(now)) {
      _setTier(NetworkTier.slow, now);
    }
  }

  bool _canSwitch(DateTime now) {
    if (_lastSwitchAt == null) return true;
    return now.difference(_lastSwitchAt!) >= switchCooldown;
  }

  void _evaluateTier(DateTime now) {
    final kbps = _ewmaKbps;
    if (kbps == null) return;

    final measured = kbps < slowThresholdKbps
        ? NetworkTier.slow
        : (kbps >= fastThresholdKbps ? NetworkTier.fast : NetworkTier.normal);

    // Immediate downgrade on slow throughput (respecting cooldown).
    if (measured.index < _currentTier.index) {
      _recoveryCandidateSince = null;
      if (_canSwitch(now)) {
        _setTier(measured, now);
      }
      return;
    }

    // Upgrade only after sustained faster speed for recoveryHoldDuration.
    if (measured.index > _currentTier.index) {
      _recoveryCandidateSince ??= now;
      if (now.difference(_recoveryCandidateSince!) >= recoveryHoldDuration &&
          _canSwitch(now)) {
        _setTier(measured, now);
        _recentStalls.clear();
      }
      return;
    }

    _recoveryCandidateSince = null;
  }

  void _setTier(NetworkTier next, DateTime now) {
    if (next == _currentTier) return;
    _currentTier = next;
    _lastSwitchAt = now;
    _recoveryCandidateSince = null;
    if (!_tierController.isClosed) {
      _tierController.add(next);
    }
  }

  void dispose() {
    _tierController.close();
  }
}
