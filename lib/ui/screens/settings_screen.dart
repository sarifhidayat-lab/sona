import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/visualizer_style.dart';
import '../../models/yt_engine_mode.dart';
import '../../state/providers.dart';
import '../widgets/f1_widgets.dart';
import '../widgets/headunit_layout.dart';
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
  bool _ytSignedIn = false;
  YouTubeEngineMode _ytEngineMode = YouTubeEngineMode.auto;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final dm = ref.read(downloadManagerProvider);
    final db = ref.read(databaseServiceProvider);
    final yt = ref.read(trackResolverProvider).youtube;
    final loc = await dm.getDownloadLocationLabel();
    final wifi = await db.getSetting('upgrade_wifi_only');
    final ytAuth = await yt.isSignedIn();
    final engineRaw = await db.getSetting(YouTubeEngineMode.settingKey);
    if (!mounted) return;
    setState(() {
      _downloadLocation = loc;
      _wifiOnlyUpgrade = wifi == '1';
      _ytSignedIn = ytAuth;
      _ytEngineMode = YouTubeEngineMode.fromStorage(engineRaw);
    });
  }

  @override
  Widget build(BuildContext context) {
    final resolver = ref.watch(trackResolverProvider);
    final drive = resolver.googleDrive;
    final yt = resolver.youtube;
    final backup = ref.watch(backupServiceProvider);
    final db = ref.watch(databaseServiceProvider);
    final handler = ref.watch(audioHandlerProvider);
    final snap = ref.watch(playbackSnapshotProvider).value ?? handler.snapshot;
    final dsp = ref.watch(dspServiceProvider);
    final dspState = ref.watch(dspStateProvider).value ?? dsp.state;
    final netTier = ref.watch(networkTierProvider).value;
    final vizStyle = ref.watch(visualizerStyleProvider);
    final realFft = ref.watch(visualizerRealFftProvider);

    final bottomPad = HeadunitLayout.isHeadunit(context) ? 24.0 : 180.0;
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: EdgeInsets.fromLTRB(14, 12, 14, bottomPad),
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
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.equalizer_rounded, size: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Audio Visualizer',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              vizStyle.description,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<VisualizerStyle>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: VisualizerStyle.bars,
                          label: Text('Bars'),
                        ),
                        ButtonSegment(
                          value: VisualizerStyle.wave,
                          label: Text('Wave'),
                        ),
                        ButtonSegment(
                          value: VisualizerStyle.radial,
                          label: Text('Halo'),
                        ),
                        ButtonSegment(
                          value: VisualizerStyle.off,
                          label: Text('Off'),
                        ),
                      ],
                      selected: {vizStyle},
                      onSelectionChanged: (sel) => ref
                          .read(visualizerStyleProvider.notifier)
                          .setStyle(sel.first),
                    ),
                  ),
                  if (Platform.isAndroid) ...[
                    const SizedBox(height: 6),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Real-time Audio FFT'),
                      subtitle: const Text(
                        'Uses Android Visualizer API (requests audio permission; falls back to reactive mode if denied).',
                      ),
                      value: realFft,
                      onChanged: (v) async {
                        final ok = await ref
                            .read(visualizerRealFftProvider.notifier)
                            .setEnabled(v);
                        if (v && !ok && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Real-time FFT unavailable or permission denied — using reactive mode.',
                              ),
                            ),
                          );
                        }
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),

          Card(
            child: ListTile(
              leading: const Icon(Icons.play_circle_outline_rounded),
              title: const Text('YouTube Music (WebView Auth)'),
              subtitle: Text(
                _ytSignedIn
                    ? 'Signed in • Cookies & PO Token active for YT playback'
                    : 'Sign in if YouTube blocks streams or requires age/bot verification.',
              ),
              trailing: TextButton(
                onPressed: () async {
                  if (_ytSignedIn) {
                    await yt.signOut();
                    resolver.clearCache();
                    if (mounted) setState(() => _ytSignedIn = false);
                  } else {
                    final ok = await yt.signIn();
                    resolver.clearCache();
                    if (mounted) setState(() => _ytSignedIn = ok);
                  }
                },
                child: Text(_ytSignedIn ? 'Sign out' : 'Sign in'),
              ),
            ),
          ),

          if (Platform.isAndroid)
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.tune_rounded, size: 20),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'YouTube Playback Engine',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _ytEngineMode.description,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<YouTubeEngineMode>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: YouTubeEngineMode.auto,
                            label: Text('Auto'),
                          ),
                          ButtonSegment(
                            value: YouTubeEngineMode.direct,
                            label: Text('Direct'),
                          ),
                          ButtonSegment(
                            value: YouTubeEngineMode.webView,
                            label: Text('WebView'),
                          ),
                        ],
                        selected: {_ytEngineMode},
                        onSelectionChanged: (selection) async {
                          final next = selection.first;
                          setState(() => _ytEngineMode = next);
                          await handler.setYouTubeEngineMode(next);
                          resolver.clearCache();
                        },
                      ),
                    ),
                  ],
                ),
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
