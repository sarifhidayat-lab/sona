import 'package:flutter_test/flutter_test.dart';
import 'package:sona/services/network_quality_monitor.dart';

void main() {
  test('ignores buffering stalls during post-switch suppression window', () {
    var now = DateTime(2026, 1, 1, 12, 0, 0);
    final monitor = NetworkQualityMonitor(clock: () => now);

    monitor.notifySeekOrSwitch();
    now = now.add(const Duration(seconds: 1));
    monitor.reportStall();
    monitor.reportStall();

    expect(monitor.currentTier, NetworkTier.fast);
    monitor.dispose();
  });

  test('downgrades after 2 genuine stalls and upgrades after 15s sustained fast speed', () {
    var now = DateTime(2026, 1, 1, 12, 0, 0);
    final monitor = NetworkQualityMonitor(clock: () => now);

    monitor.reportStall();
    now = now.add(const Duration(seconds: 2));
    monitor.reportStall();
    expect(monitor.currentTier, NetworkTier.slow);

    // Wait past 25s switch cooldown and feed fast throughput samples.
    now = now.add(const Duration(seconds: 30));
    monitor.reportSample(bytes: 200 * 1024, elapsed: const Duration(seconds: 1));
    expect(monitor.currentTier, NetworkTier.slow); // Not yet held 15s

    now = now.add(const Duration(seconds: 16));
    monitor.reportSample(bytes: 200 * 1024, elapsed: const Duration(seconds: 1));
    expect(monitor.currentTier, NetworkTier.fast);
    monitor.dispose();
  });
}
