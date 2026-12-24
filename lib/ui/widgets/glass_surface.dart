import 'dart:ui';

import 'package:flutter/material.dart';

/// Reusable, zero-dependency Liquid Glass surface primitive.
///
/// Performance guardrail: use ONLY on floating chrome (nav capsule, mini player,
/// search bar pill, sheets, Now Playing deck) — never inside every row of a
/// scrolling list.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = 28,
    this.blurSigma = 16,
    this.padding,
    this.margin,
    this.onTap,
  });

  final Widget child;
  final double borderRadius;
  final double blurSigma;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(borderRadius);

    final gradientColors = isDark
        ? [
            const Color(0xFF1C1F2E).withValues(alpha: 0.72),
            const Color(0xFF12141E).withValues(alpha: 0.56),
          ]
        : [
            Colors.white.withValues(alpha: 0.76),
            const Color(0xFFF4F6FB).withValues(alpha: 0.58),
          ];

    final rimColor = isDark
        ? Colors.white.withValues(alpha: 0.16)
        : Colors.white.withValues(alpha: 0.85);

    final shadowColor = isDark
        ? Colors.black.withValues(alpha: 0.42)
        : const Color(0xFF1D2433).withValues(alpha: 0.10);

    Widget content = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: gradientColors,
        ),
        border: Border.all(color: rimColor, width: 1.0),
      ),
      child: child,
    );

    if (onTap != null) {
      content = Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: content,
        ),
      );
    }

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: shadowColor,
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: RepaintBoundary(
        child: ClipRRect(
          borderRadius: radius,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
            child: content,
          ),
        ),
      ),
    );
  }
}
