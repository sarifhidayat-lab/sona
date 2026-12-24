import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../models/appearance_config.dart';
import '../../state/providers.dart';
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
      appBar: AppBar(title: const Text('Theme & Background')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 32),
        children: [
          Text('Theme Mode', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          SegmentedButton<SonaThemeMode>(
            segments: const [
              ButtonSegment(value: SonaThemeMode.system, label: Text('System')),
              ButtonSegment(value: SonaThemeMode.light, label: Text('Light')),
              ButtonSegment(value: SonaThemeMode.dark, label: Text('Dark')),
              ButtonSegment(value: SonaThemeMode.amoled, label: Text('AMOLED')),
            ],
            selected: {config.themeMode},
            onSelectionChanged: (s) =>
                notifier.update(config.copyWith(themeMode: s.first)),
          ),
          const SizedBox(height: 18),
          Text('Accent Color', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            children: AppearanceConfig.accentPresets.map((hex) {
              final selected = config.accentHex == hex;
              return GestureDetector(
                onTap: () => notifier.update(config.copyWith(accentHex: hex)),
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: Color(hex),
                    shape: BoxShape.circle,
                    border: selected
                        ? Border.all(
                            color: Theme.of(context).colorScheme.onSurface,
                            width: 3,
                          )
                        : null,
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 20),
          Text('Background', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          SegmentedButton<SonaBackgroundMode>(
            segments: const [
              ButtonSegment(
                value: SonaBackgroundMode.artwork,
                label: Text('Artwork'),
              ),
              ButtonSegment(
                value: SonaBackgroundMode.solid,
                label: Text('Solid'),
              ),
              ButtonSegment(
                value: SonaBackgroundMode.gradient,
                label: Text('Gradient'),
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
            borderRadius: 20,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              children: [
                Row(
                  children: [
                    const Text('Blur'),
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
                    const Text('Dim'),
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
