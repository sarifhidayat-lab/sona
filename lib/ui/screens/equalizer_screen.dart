import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/eq_profile.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../widgets/glass_surface.dart';

class EqualizerScreen extends ConsumerWidget {
  const EqualizerScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const EqualizerScreen()),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dsp = ref.watch(dspServiceProvider);
    final dspState = ref.watch(dspStateProvider).value ?? dsp.state;
    final profile = dspState.activeProfile;
    final freqs = profile.frequencies;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Equalizer & DSP'),
        actions: [
          Switch(
            value: profile.enabled,
            onChanged: dsp.setEqEnabled,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 32),
        children: [
          // Per-device profile card
          if (dspState.activeDeviceKey != null)
            GlassSurface(
              borderRadius: 20,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              margin: const EdgeInsets.only(bottom: 12),
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.headphones_rounded),
                title: Text(dspState.activeDeviceName ?? 'Connected device'),
                subtitle: Text(
                  dspState.isDeviceLinked
                      ? 'Using dedicated EQ profile for this device'
                      : 'Using global preset (toggle to customize per device)',
                ),
                value: dspState.isDeviceLinked,
                onChanged: dsp.toggleLinkToCurrentDevice,
              ),
            ),

          // Volume normalizer (ON by default)
          GlassSurface(
            borderRadius: 20,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            margin: const EdgeInsets.only(bottom: 12),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.graphic_eq_rounded),
              title: const Text('Volume Normalizer'),
              subtitle: const Text(
                'Real-time loudness balancing with anti-clipping limiter',
              ),
              value: dspState.normalizerEnabled,
              onChanged: dsp.setNormalizerEnabled,
            ),
          ),

          // Band count selector: 10 (default) / 15 / 29 ISO
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 10, label: Text('10-Band')),
              ButtonSegment(value: 15, label: Text('15-Band')),
              ButtonSegment(value: 29, label: Text('29-Band ISO')),
            ],
            selected: {profile.bandCount},
            onSelectionChanged: (s) => dsp.setBandCount(s.first),
          ),
          const SizedBox(height: 12),

          // Built-in presets
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: EqProfile.builtInPresets()
                  .map(
                    (preset) => Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ActionChip(
                        label: Text(preset.name),
                        onPressed: () => dsp.applyPreset(preset),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          const SizedBox(height: 14),

          // Preamp slider
          GlassSurface(
            borderRadius: 20,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            margin: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'Preamp',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const Spacer(),
                    Text('${profile.preampDb.toStringAsFixed(1)} dB'),
                  ],
                ),
                Slider(
                  min: -12,
                  max: 12,
                  value: profile.preampDb.clamp(-12, 12),
                  onChanged: profile.enabled ? dsp.setPreamp : null,
                ),
              ],
            ),
          ),

          // Vertical faders
          GlassSurface(
            borderRadius: 24,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
            child: SizedBox(
              height: 250,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: freqs.length,
                itemBuilder: (context, i) {
                  final gain =
                      i < profile.gainsDb.length ? profile.gainsDb[i] : 0.0;
                  return SizedBox(
                    width: freqs.length <= 10 ? 38 : 42,
                    child: Column(
                      children: [
                        Text(
                          '${gain >= 0 ? "+" : ""}${gain.toStringAsFixed(0)}',
                          style: const TextStyle(fontSize: 10.5),
                        ),
                        Expanded(
                          child: RotatedBox(
                            quarterTurns: -1,
                            child: Slider(
                              min: -12,
                              max: 12,
                              activeColor: SonaTheme.accent,
                              value: gain.clamp(-12, 12),
                              onChanged: profile.enabled
                                  ? (v) => dsp.setBandGain(i, v)
                                  : null,
                            ),
                          ),
                        ),
                        Text(
                          EqBands.formatFreq(freqs[i]),
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: TextButton.icon(
              onPressed: () => dsp.applyPreset(EqProfile.flat()),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Reset to Flat'),
            ),
          ),
        ],
      ),
    );
  }
}
