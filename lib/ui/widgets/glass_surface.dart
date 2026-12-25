import 'dart:ui';

import 'package:flutter/material.dart';

import 'f1_widgets.dart';

/// Chamfered F1 carbon-glass cockpit surface primitive.
///
/// Performance guardrail: use ONLY on floating chrome (nav dock, mini player,
/// search bar, sheets, Now Playing deck) — never inside every row of a
/// scrolling list.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = 10,
    this.blurSigma = 14,
    this.padding,
    this.margin,
    this.onTap,
    this.accentStripe = false,
    this.showCarbonWeave = false,
  });

  final Widget child;
  final double borderRadius;
  final double blurSigma;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final bool accentStripe;
  final bool showCarbonWeave;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = Theme.of(context).colorScheme.primary;
    // Clamp radius to crisp motorsport geometry while keeping caller overrides sane.
    final effectiveRadius = borderRadius > 16 ? 12.0 : borderRadius;
    final radius = BorderRadius.circular(effectiveRadius);

    final gradientColors = isDark
        ? [
            const Color(0xFF191C24).withValues(alpha: 0.88),
            const Color(0xFF101217).withValues(alpha: 0.80),
          ]
        : [
            Colors.white.withValues(alpha: 0.88),
            const Color(0xFFF0F2F6).withValues(alpha: 0.80),
          ];

    final rimColor = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.10);

    final shadowColor = isDark
        ? Colors.black.withValues(alpha: 0.52)
        : const Color(0xFF10131A).withValues(alpha: 0.12);

    Widget inner = Container(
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

    if (showCarbonWeave || accentStripe) {
      inner = Stack(
        children: [
          if (showCarbonWeave)
            Positioned.fill(
              child: CustomPaint(
                painter: CarbonWeavePainter(isDark: isDark, opacity: 0.05),
              ),
            ),
          inner,
          if (accentStripe)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: Container(
                width: 3.5,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(effectiveRadius),
                    bottomLeft: Radius.circular(effectiveRadius),
                  ),
                ),
              ),
            ),
        ],
      );
    }

    if (onTap != null) {
      inner = Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: inner,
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
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: RepaintBoundary(
        child: ClipRRect(
          borderRadius: radius,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
            child: inner,
          ),
        ),
      ),
    );
  }
}
