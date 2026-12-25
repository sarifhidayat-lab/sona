import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/providers.dart';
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
            bottom: 10,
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
                      onPrevious: handler.skipToPrevious,
                    ),
                    const SizedBox(height: 8),
                  ],
                  GlassSurface(
                    margin: const EdgeInsets.symmetric(horizontal: 14),
                    borderRadius: 10,
                    showCarbonWeave: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 5,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _NavButton(
                          icon: Icons.search_rounded,
                          label: 'SEARCH',
                          selected: _tab == 0,
                          onTap: () => setState(() => _tab = 0),
                        ),
                        _NavButton(
                          icon: Icons.library_music_rounded,
                          label: 'LIBRARY',
                          selected: _tab == 1,
                          onTap: () => setState(() => _tab = 1),
                        ),
                        _NavButton(
                          icon: Icons.download_rounded,
                          label: 'OFFLINE',
                          selected: _tab == 2,
                          onTap: () => setState(() => _tab = 2),
                        ),
                        _NavButton(
                          icon: Icons.tune_rounded,
                          label: 'SETUP',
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
    final accent = Theme.of(context).colorScheme.primary;
    final color = selected
        ? accent
        : Theme.of(context).textTheme.bodyMedium?.color;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          color: selected ? accent.withValues(alpha: 0.14) : Colors.transparent,
          border: Border(
            top: BorderSide(
              color: selected ? accent : Colors.transparent,
              width: 2.5,
            ),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 9.5,
                letterSpacing: 0.9,
                fontWeight: selected ? FontWeight.w900 : FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
