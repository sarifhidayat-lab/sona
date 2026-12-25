import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../models/appearance_config.dart';
import '../../state/providers.dart';
import '../widgets/f1_widgets.dart';
import '../widgets/glass_surface.dart';

class AppearanceScreen extends ConsumerWidget {
  const AppearanceScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AppearanceScreen()),
    );
  }

  /// Copies the chosen background photo into app-private storage so deleting
  /// it from the user's Gallery never breaks Sona's background.
  Future<void> _pickAndCopyBackground(WidgetRef ref, AppearanceConfig cur) async {
    final files = await FilePicker.pickFiles(type: FileType.image);
    if (files.isEmpty || files.single.path == null) return;
    final src = File(files.single.path!);
    final docs = await getApplicationDocumentsDirectory();
    final destDir = Directory(p.join(docs.path, 'sona_theme'));
    if (!await destDir.exists()) await destDir.create(recursive: true);
    final ext = p.extension(src.path);
    final dest = File(p.join(destDir.path, 'custom_bg$ext'));
    await src.copy(dest.path);

    await ref.read(appearanceProvider.notifier).update(
          cur.copyWith(
            backgroundMode: SonaBackgroundMode.customImage,
            customImagePath: dest.path,
          ),
        );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appearanceProvider);
    final notifier = ref.read(appearanceProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('LIVERY & COCKPIT THEME')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 32),
        children: [
          const F1SectionHeader(title: 'Cockpit Mode'),
          const SizedBox(height: 10),
          SegmentedButton<SonaThemeMode>(
            segments: const [
              ButtonSegment(value: SonaThemeMode.system, label: Text('System')),
              ButtonSegment(value: SonaThemeMode.light, label: Text('Light')),
              ButtonSegment(value: SonaThemeMode.dark, label: Text('Tarmac')),
              ButtonSegment(value: SonaThemeMode.amoled, label: Text('AMOLED')),
            ],
            selected: {config.themeMode},
            onSelectionChanged: (s) =>
                notifier.update(config.copyWith(themeMode: s.first)),
          ),
          const SizedBox(height: 20),
          const F1SectionHeader(title: 'Constructor Livery Accent'),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: AppearanceConfig.accentPresets.map((hex) {
              final selected = config.accentHex == hex;
              final label = AppearanceConfig.accentLabels[hex] ?? 'Livery';
              return InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => notifier.update(config.copyWith(accentHex: hex)),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    color: selected
                        ? Color(hex).withValues(alpha: 0.20)
                        : Colors.transparent,
                    border: Border.all(
                      color: selected
                          ? Color(hex)
                          : Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withValues(alpha: 0.16),
                      width: selected ? 1.8 : 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: Color(hex),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(width: 7),
                      Text(
                        label.toUpperCase(),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight:
                              selected ? FontWeight.w800 : FontWeight.w600,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 20),
          const F1SectionHeader(title: 'Backdrop Surface'),
          const SizedBox(height: 10),
          SegmentedButton<SonaBackgroundMode>(
            segments: const [
              ButtonSegment(
                value: SonaBackgroundMode.artwork,
                label: Text('Artwork'),
              ),
              ButtonSegment(
                value: SonaBackgroundMode.solid,
                label: Text('Carbon'),
              ),
              ButtonSegment(
                value: SonaBackgroundMode.gradient,
                label: Text('Livery'),
              ),
              ButtonSegment(
                value: SonaBackgroundMode.customImage,
                label: Text('Photo'),
              ),
            ],
            selected: {config.backgroundMode},
            onSelectionChanged: (s) =>
                notifier.update(config.copyWith(backgroundMode: s.first)),
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: () => _pickAndCopyBackground(ref, config),
            icon: const Icon(Icons.photo_library_outlined),
            label: Text(
              config.customImagePath != null &&
                      config.customImagePath!.isNotEmpty
                  ? 'Change Custom Photo'
                  : 'Pick Custom Photo',
            ),
          ),
          const SizedBox(height: 14),
          GlassSurface(
            borderRadius: 10,
            accentStripe: true,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              children: [
                Row(
                  children: [
                    const Text(
                      'BLUR',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        fontSize: 12,
                      ),
                    ),
                    const Spacer(),
                    Text(config.blurSigma.round().toString()),
                  ],
                ),
                Slider(
                  min: 0,
                  max: 60,
                  value: config.blurSigma.clamp(0, 60),
                  onChanged: (v) =>
                      notifier.update(config.copyWith(blurSigma: v)),
                ),
                Row(
                  children: [
                    const Text(
                      'DIM',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        fontSize: 12,
                      ),
                    ),
                    const Spacer(),
                    Text('${(config.dimOpacity * 100).round()}%'),
                  ],
                ),
                Slider(
                  min: 0.15,
                  max: 0.92,
                  value: config.dimOpacity.clamp(0.15, 0.92),
                  onChanged: (v) =>
                      notifier.update(config.copyWith(dimOpacity: v)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
