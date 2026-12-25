import 'package:flutter/material.dart';

/// Lightweight diagonal carbon-fiber micro-weave painter for F1 cockpit panels
/// and tarmac backdrops.
class CarbonWeavePainter extends CustomPainter {
  const CarbonWeavePainter({
    this.isDark = true,
    this.opacity = 0.06,
    this.spacing = 10.0,
  });

  final bool isDark;
  final double opacity;
  final double spacing;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withValues(alpha: opacity)
      ..strokeWidth = 1.0;

    for (double x = -size.height; x < size.width + size.height; x += spacing) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x + size.height, size.height),
        paint,
      );
    }

    final crossPaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black)
          .withValues(alpha: opacity * 0.45)
      ..strokeWidth = 0.7;

    for (double x = 0; x < size.width + size.height; x += spacing * 2) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x - size.height, size.height),
        crossPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CarbonWeavePainter oldDelegate) =>
      oldDelegate.isDark != isDark ||
      oldDelegate.opacity != opacity ||
      oldDelegate.spacing != spacing;
}

/// Segmented F1 steering-wheel RPM / shift-light LED progress bar.
class F1TelemetryProgressBar extends StatelessWidget {
  const F1TelemetryProgressBar({
    super.key,
    required this.progress,
    this.segments = 24,
    this.height = 4.0,
    this.accentColor,
    this.useRpmColors = true,
  });

  final double progress;
  final int segments;
  final double height;
  final Color? accentColor;
  final bool useRpmColors;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = accentColor ?? Theme.of(context).colorScheme.primary;
    final clamped = progress.clamp(0.0, 1.0);
    final litCount = (clamped * segments).round();
    final offColor = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.10);

    return SizedBox(
      height: height,
      child: Row(
        children: List.generate(segments, (i) {
          final isLit = i < litCount;
          final ratio = i / segments;
          Color segColor;
          if (!isLit) {
            segColor = offColor;
          } else if (!useRpmColors) {
            segColor = accent;
          } else if (ratio < 0.55) {
            segColor = const Color(0xFF10B981); // Green sector
          } else if (ratio < 0.80) {
            segColor = const Color(0xFFF59E0B); // Amber rev zone
          } else {
            segColor = accent; // Redline / constructor accent
          }

          return Expanded(
            child: Container(
              margin: EdgeInsets.only(right: i == segments - 1 ? 0 : 2),
              decoration: BoxDecoration(
                color: segColor,
                borderRadius: BorderRadius.circular(1),
                boxShadow: isLit && ratio >= 0.80
                    ? [
                        BoxShadow(
                          color: segColor.withValues(alpha: 0.55),
                          blurRadius: 4,
                        ),
                      ]
                    : null,
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// Pit-lane status LED indicator dot (live / buffering / idle).
class F1StatusDot extends StatelessWidget {
  const F1StatusDot({
    super.key,
    required this.active,
    this.color,
    this.size = 7,
  });

  final bool active;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = active
        ? (color ?? Theme.of(context).colorScheme.primary)
        : Colors.grey.withValues(alpha: 0.45);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c,
        shape: BoxShape.circle,
        boxShadow: active
            ? [BoxShadow(color: c.withValues(alpha: 0.7), blurRadius: 6)]
            : null,
      ),
    );
  }
}

/// Crisp chamfered telemetry badge for bitrates, codecs, speed, and timers.
class F1TelemetryBadge extends StatelessWidget {
  const F1TelemetryBadge({
    super.key,
    required this.label,
    this.icon,
    this.active = false,
    this.color,
    this.onTap,
  });

  final String label;
  final IconData? icon;
  final bool active;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = color ?? Theme.of(context).colorScheme.primary;
    final fg = active
        ? Colors.white
        : (isDark ? const Color(0xFFD5D9E2) : const Color(0xFF1F2430));
    final bg = active
        ? accent
        : (isDark
            ? const Color(0xFF1A1D24)
            : Colors.black.withValues(alpha: 0.06));
    final border = active
        ? accent
        : (isDark
            ? Colors.white.withValues(alpha: 0.14)
            : Colors.black.withValues(alpha: 0.12));

    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 5),
          ],
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              color: fg,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return chip;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: chip,
      ),
    );
  }
}

/// F1 section header with left racing-stripe bar and uppercase tracking.
class F1SectionHeader extends StatelessWidget {
  const F1SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Row(
      children: [
        Container(
          width: 3.5,
          height: 18,
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(1.5),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title.toUpperCase(),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.w800,
                    ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontSize: 11,
                        letterSpacing: 0.4,
                      ),
                ),
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}
