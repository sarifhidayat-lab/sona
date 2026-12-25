import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../models/appearance_config.dart';
import 'f1_widgets.dart';

/// Shared adaptive F1 tarmac/carbon backdrop rendered behind HomeScreen and
/// NowPlayingScreen.
class SonaBackdrop extends StatelessWidget {
  const SonaBackdrop({
    super.key,
    required this.config,
    this.artworkUrl,
  });

  final AppearanceConfig config;
  final String? artworkUrl;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = Theme.of(context).scaffoldBackgroundColor;
    final accent = config.accentColor;

    return switch (config.backgroundMode) {
      SonaBackgroundMode.solid => Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: baseColor),
            CustomPaint(
              painter: CarbonWeavePainter(isDark: isDark, opacity: 0.035),
            ),
          ],
        ),
      SonaBackgroundMode.gradient => Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    accent.withValues(alpha: 0.24),
                    baseColor,
                    accent.withValues(alpha: 0.10),
                  ],
                ),
              ),
            ),
            CustomPaint(
              painter: CarbonWeavePainter(isDark: isDark, opacity: 0.04),
            ),
          ],
        ),
      SonaBackgroundMode.customImage => _buildImageLayer(
          baseColor: baseColor,
          isDark: isDark,
          child: config.customImagePath != null &&
                  config.customImagePath!.isNotEmpty &&
                  File(config.customImagePath!).existsSync()
              ? Image.file(
                  File(config.customImagePath!),
                  fit: BoxFit.cover,
                  cacheWidth: 720,
                )
              : null,
        ),
      SonaBackgroundMode.artwork => _buildImageLayer(
          baseColor: baseColor,
          isDark: isDark,
          child: artworkUrl != null && artworkUrl!.isNotEmpty
              ? Image.network(
                  artworkUrl!,
                  fit: BoxFit.cover,
                  cacheWidth: 180,
                  cacheHeight: 180,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                )
              : null,
        ),
    };
  }

  Widget _buildImageLayer({
    required Color baseColor,
    required bool isDark,
    required Widget? child,
  }) {
    if (child == null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: baseColor),
          CustomPaint(
            painter: CarbonWeavePainter(isDark: isDark, opacity: 0.035),
          ),
        ],
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: config.blurSigma,
            sigmaY: config.blurSigma,
          ),
          child: Container(
            color: baseColor.withValues(alpha: config.dimOpacity),
          ),
        ),
      ],
    );
  }
}
