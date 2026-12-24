import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/providers.dart';
import '../theme.dart';
import '../widgets/glass_surface.dart';
import '../widgets/mini_player.dart';
import '../widgets/sona_backdrop.dart';
import 'downloads_screen.dart';
import 'library_screen.dart';
import 'now_playing_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _tab = 0;

  static const _pages = [
    SearchScreen(),
    LibraryScreen(),
    DownloadsScreen(),
    SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final handler = ref.watch(audioHandlerProvider);
    final snap = ref.watch(playbackSnapshotProvider).value ?? handler.snapshot;
    final appearance = ref.watch(appearanceProvider);

    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          Positioned.fill(
            child: SonaBackdrop(
              config: appearance,
              artworkUrl: snap.currentTrack?.artworkUrl,
            ),
          ),
          IndexedStack(index: _tab, children: _pages),
          Positioned(
            left: 0,
            right: 0,
            bottom: 12,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (snap.currentTrack != null) ...[
                    MiniPlayer(
                      snapshot: snap,
                      onTap: () => NowPlayingScreen.open(context),
                      onTogglePlay: snap.isPlaying
                          ? handler.pause
                          : handler.play,
                      onNext: handler.skipToNext,
                    ),
                    const SizedBox(height: 10),
                  ],
                  GlassSurface(
                    margin: const EdgeInsets.symmetric(horizontal: 18),
                    borderRadius: 32,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _NavButton(
                          icon: Icons.search_rounded,
                          label: 'Search',
                          selected: _tab == 0,
                          onTap: () => setState(() => _tab = 0),
                        ),
                        _NavButton(
                          icon: Icons.library_music_rounded,
                          label: 'Library',
                          selected: _tab == 1,
                          onTap: () => setState(() => _tab = 1),
                        ),
                        _NavButton(
                          icon: Icons.download_rounded,
                          label: 'Downloads',
                          selected: _tab == 2,
                          onTap: () => setState(() => _tab = 2),
                        ),
                        _NavButton(
                          icon: Icons.settings_rounded,
                          label: 'Settings',
                          selected: _tab == 3,
                          onTap: () => setState(() => _tab = 3),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? SonaTheme.accent
        : Theme.of(context).textTheme.bodyMedium?.color;
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: selected
              ? SonaTheme.accent.withValues(alpha: 0.16)
              : Colors.transparent,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 21, color: color),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
