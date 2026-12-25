import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/providers.dart';
import '../widgets/f1_widgets.dart';
import 'appearance_screen.dart';
import 'equalizer_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  String _downloadLocation = '';
  bool _wifiOnlyUpgrade = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final dm = ref.read(downloadManagerProvider);
    final db = ref.read(databaseServiceProvider);
    final loc = await dm.getDownloadLocationLabel();
    final wifi = await db.getSetting('upgrade_wifi_only');
    if (!mounted) return;
    setState(() {
      _downloadLocation = loc;
      _wifiOnlyUpgrade = wifi == '1';
    });
  }

  @override
  Widget build(BuildContext context) {
    final drive = ref.watch(trackResolverProvider).googleDrive;
    final backup = ref.watch(backupServiceProvider);
    final db = ref.watch(databaseServiceProvider);
    final handler = ref.watch(audioHandlerProvider);
    final snap = ref.watch(playbackSnapshotProvider).value ?? handler.snapshot;
    final dsp = ref.watch(dspServiceProvider);
    final dspState = ref.watch(dspStateProvider).value ?? dsp.state;
    final netTier = ref.watch(networkTierProvider).value;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 180),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(2, 0, 2, 12),
            child: F1SectionHeader(
              title: 'Setup & Telemetry',
              subtitle: 'Audio DSP • Livery • Backup',
            ),
          ),

          // Audio, DSP & Appearance
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.tune_rounded),
                  title: const Text('Equalizer & DSP'),
                  subtitle: Text(
                    '${dspState.activeProfile.bandCount}-band EQ'
                    '${dspState.isDeviceLinked ? " • Per-device active" : ""}',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => EqualizerScreen.open(context),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.palette_outlined),
                  title: const Text('Livery & Cockpit Theme'),
                  subtitle: const Text(
                    'F1 accents, Tarmac, AMOLED, custom photo & blur',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => AppearanceScreen.open(context),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.graphic_eq_rounded),
                  title: const Text('Volume Normalizer'),
                  subtitle: const Text('Consistent loudness across all sources'),
                  value: dspState.normalizerEnabled,
                  onChanged: dsp.setNormalizerEnabled,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.linear_scale_rounded),
                  title: const Text('Gapless Playback'),
                  subtitle: const Text('Seamless transitions for live albums'),
                  value: snap.gaplessEnabled,
                  onChanged: handler.setGaplessEnabled,
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.compare_arrows_rounded, size: 22),
                          const SizedBox(width: 14),
                          const Text('Crossfade'),
                          const Spacer(),
                          Text(
                            snap.crossfadeSeconds == 0
                                ? 'Off'
                                : '${snap.crossfadeSeconds}s',
                          ),
                        ],
                      ),
                      Slider(
                        min: 0,
                        max: 12,
                        divisions: 12,
                        value: snap.crossfadeSeconds.toDouble(),
                        onChanged: (v) => handler.setCrossfadeSeconds(v.round()),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          Card(
            child: ListTile(
              leading: const Icon(Icons.cloud_outlined),
              title: const Text('Google Drive (optional)'),
              subtitle: Text(
                drive.isSignedIn
                    ? 'Connected: ${drive.currentAccount?.email ?? ""}'
                    : 'Optional sign-in for private folders. Public file links work without login.',
              ),
              trailing: TextButton(
                onPressed: () async {
                  try {
                    if (drive.isSignedIn) {
                      await drive.signOut();
                    } else {
                      await drive.signIn();
                    }
                    if (mounted) setState(() {});
                  } catch (e) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Drive sign-in unavailable: $e')),
                    );
                  }
                },
                child: Text(drive.isSignedIn ? 'Disconnect' : 'Connect'),
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.folder_outlined),
              title: const Text('Offline download folder'),
              subtitle: Text(_downloadLocation.isEmpty ? '...' : _downloadLocation),
            ),
          ),
          Card(
            child: SwitchListTile(
              secondary: const Icon(Icons.hd_outlined),
              title: const Text('Upgrade cache on Wi-Fi / fast only'),
              subtitle: Text(
                'Current network tier: ${netTier?.name.toUpperCase() ?? "FAST"}',
              ),
              value: _wifiOnlyUpgrade,
              onChanged: (v) async {
                await db.setSetting('upgrade_wifi_only', v ? '1' : '0');
                setState(() => _wifiOnlyUpgrade = v);
              },
            ),
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.upload_file_outlined),
                  title: const Text('Export full backup (JSON v2)'),
                  subtitle: const Text(
                    'Playlists, favorites, EQ presets & livery settings',
                  ),
                  onTap: () async {
                    try {
                      await backup.exportAndShare();
                    } catch (e) {
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Export failed: $e')),
                      );
                    }
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.download_for_offline_outlined),
                  title: const Text('Import backup (JSON v1 / v2)'),
                  onTap: () async {
                    try {
                      final res = await backup.pickAndImport();
                      if (res == null) return;
                      await dsp.init();
                      await ref.read(appearanceProvider.notifier).reload();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Imported ${res.playlistsImported} playlists, '
                            '${res.favoritesImported} favorites, '
                            '${res.eqProfilesImported} EQ profiles',
                          ),
                        ),
                      );
                    } catch (e) {
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Import failed: $e')),
                      );
                    }
                  },
                ),
              ],
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.delete_sweep_outlined),
              title: const Text('Clear listening history'),
              onTap: () async {
                await db.clearHistory();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('History cleared')),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              'SONA v1.2.0 • Lossless, DSD, EQ, Lyrics, YT Music, SoundCloud & Drive',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontSize: 11.5,
                    letterSpacing: 0.4,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
