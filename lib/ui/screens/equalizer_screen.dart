import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/eq_profile.dart';
import '../../state/providers.dart';
import '../widgets/f1_widgets.dart';
import '../widgets/glass_surface.dart';

class EqualizerScreen extends ConsumerWidget {
  const EqualizerScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const EqualizerScreen()),
    );
  }

  Future<void> _savePresetDialog(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('SAVE CUSTOM EQ PRESET'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Preset name (e.g. IEM Reference)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 350), controller.dispose),
    );
    if (name != null && name.isNotEmpty) {
      await ref.read(dspServiceProvider).saveCustomPreset(name);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dsp = ref.watch(dspServiceProvider);
    final dspState = ref.watch(dspStateProvider).value ?? dsp.state;
    final profile = dspState.activeProfile;
    final freqs = profile.frequencies;
    final accent = Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(
        title: const Text('EQUALIZER & DSP'),
        actions: [
          IconButton(
            tooltip: 'Save custom preset',
            icon: const Icon(Icons.bookmark_add_outlined),
            onPressed: () => _savePresetDialog(context, ref),
          ),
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
              borderRadius: 10,
              accentStripe: dspState.isDeviceLinked,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              margin: const EdgeInsets.only(bottom: 10),
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(Icons.headphones_rounded, color: accent),
                title: Text(dspState.activeDeviceName ?? 'Connected device'),
                subtitle: Text(
                  dspState.isDeviceLinked
                      ? 'Dedicated EQ profile active for this device'
                      : 'Using global preset (toggle to link per device)',
                ),
                value: dspState.isDeviceLinked,
                onChanged: dsp.toggleLinkToCurrentDevice,
              ),
            ),

          // Volume normalizer (ON by default)
          GlassSurface(
            borderRadius: 10,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            margin: const EdgeInsets.only(bottom: 12),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: Icon(Icons.graphic_eq_rounded, color: accent),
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
                      child: F1TelemetryBadge(
                        label: preset.name,
                        active: profile.name == preset.name,
                        onTap: () => dsp.applyPreset(preset),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),

          // Custom user presets
          if (dspState.customPresets.isNotEmpty) ...[
            const SizedBox(height: 12),
            const F1SectionHeader(title: 'Custom Presets'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: dspState.customPresets
                  .map(
                    (preset) => InputChip(
                      label: Text(preset.name),
                      onPressed: () => dsp.applyPreset(preset),
                      onDeleted: () => dsp.deleteCustomPreset(preset.id),
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 14),

          // Preamp slider
          GlassSurface(
            borderRadius: 10,
            accentStripe: true,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            margin: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'PREAMP GAIN',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                        fontSize: 12,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${profile.preampDb >= 0 ? "+" : ""}${profile.preampDb.toStringAsFixed(1)} dB',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: accent,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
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

          // Pit-Wall Telemetry Fader Bay
          GlassSurface(
            borderRadius: 12,
            showCarbonWeave: true,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
            child: SizedBox(
              height: 256,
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
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: gain.abs() >= 0.5 ? accent : null,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Expanded(
                          child: RotatedBox(
                            quarterTurns: -1,
                            child: Slider(
                              min: -12,
                              max: 12,
                              activeColor: accent,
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
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()],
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
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton.icon(
                onPressed: () => dsp.applyPreset(EqProfile.flat()),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('RESET FLAT'),
              ),
              const SizedBox(width: 12),
              FilledButton.tonalIcon(
                onPressed: () => _savePresetDialog(context, ref),
                icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                label: const Text('SAVE PRESET'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
