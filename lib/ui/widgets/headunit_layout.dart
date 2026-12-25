import 'package:flutter/material.dart';

/// Responsive breakpoints for landscape car headunits (Android Automotive /
/// aftermarket 7"–12" landscape displays) optimized for Right-Hand Drive (RHD),
/// where the driver sits on the right and primary controls belong on the right
/// edge of the screen.
class HeadunitLayout {
  const HeadunitLayout._();

  /// Returns true when the viewport is a landscape headunit / tablet display.
  static bool isHeadunit(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width >= 680 && size.width > size.height;
  }

  /// Minimum automotive touch target size (dp) for glanceable, low-distraction
  /// tapping while driving.
  static const double minTouchTarget = 56.0;

  /// Width of the far-right RHD driver navigation rail.
  static const double driverRailWidth = 88.0;

  /// Width of the persistent RHD Now-Playing cockpit deck.
  static double deckWidth(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    if (w >= 1200) return 360.0;
    if (w >= 960) return 320.0;
    return 284.0;
  }
}
