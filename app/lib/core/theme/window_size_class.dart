import 'dart:ui' show DisplayFeature, DisplayFeatureType, Rect, Size;

import 'package:flutter/widgets.dart' show BuildContext, MediaQuery;

/// Material 3 window size classes as the shared breakpoint vocabulary.
///
/// Branch on width, never on device or platform. A phone in a foldable's front
/// display, a resized desktop window, and a tablet in split-screen all defeat
/// `Platform.isX` checks — but they all report their real constraints.
enum WindowSizeClass {
  compact,
  medium,
  expanded,
  large,
  extraLarge,
}

/// Maps a logical-pixel width to a [WindowSizeClass] using the Material 3
/// structural breakpoints:
///
/// - compact:    < 600
/// - medium:     600–839
/// - expanded:   840–1199
/// - large:      1200–1599
/// - extraLarge: >= 1600
WindowSizeClass windowSizeClassFor(double width) => switch (width) {
      < 600 => WindowSizeClass.compact,
      < 840 => WindowSizeClass.medium,
      < 1200 => WindowSizeClass.expanded,
      < 1600 => WindowSizeClass.large,
      _ => WindowSizeClass.extraLarge,
    };

/// Constraint-driven form-factor classification for adaptive UI ergonomics
/// across compact phones, landscape phones, foldables, tablets, and desktops.
enum DeviceFormFactor {
  phonePortrait,
  phoneLandscape,
  foldableSplit,
  tablet,
  desktop,
}

/// Returns the bounding [Rect] of a vertical hinge or fold if present.
Rect? verticalHingeBounds(List<DisplayFeature> features) {
  for (final f in features) {
    if ((f.type == DisplayFeatureType.hinge ||
            f.type == DisplayFeatureType.fold) &&
        f.bounds.height >= f.bounds.width &&
        f.bounds.width > 0) {
      return f.bounds;
    }
  }
  return null;
}

/// Returns the bounding [Rect] of a horizontal hinge or fold (e.g. Flip /
/// tabletop flex posture) if present.
Rect? horizontalHingeBounds(List<DisplayFeature> features) {
  for (final f in features) {
    if ((f.type == DisplayFeatureType.hinge ||
            f.type == DisplayFeatureType.fold) &&
        f.bounds.width > f.bounds.height &&
        f.bounds.height > 0) {
      return f.bounds;
    }
  }
  return null;
}

/// Classifies the current viewport by [size] and foldable [features].
DeviceFormFactor classifyFormFactor(Size size, List<DisplayFeature> features) {
  if (verticalHingeBounds(features) != null) {
    return DeviceFormFactor.foldableSplit;
  }
  final shortest = size.shortestSide;
  if (shortest < 600) {
    return size.width > size.height
        ? DeviceFormFactor.phoneLandscape
        : DeviceFormFactor.phonePortrait;
  }
  if (size.width >= 1200) return DeviceFormFactor.desktop;
  return DeviceFormFactor.tablet;
}

/// Convenience helper reading [MediaQuery.sizeOf] and [MediaQuery.displayFeaturesOf].
DeviceFormFactor deviceFormFactorOf(BuildContext context) => classifyFormFactor(
      MediaQuery.sizeOf(context),
      MediaQuery.displayFeaturesOf(context),
    );

/// Convenience helper returning any active vertical foldable hinge bounds.
Rect? hingeBoundsOf(BuildContext context) =>
    verticalHingeBounds(MediaQuery.displayFeaturesOf(context));

/// Convenience helper returning any active horizontal foldable hinge bounds.
Rect? horizontalHingeBoundsOf(BuildContext context) =>
    horizontalHingeBounds(MediaQuery.displayFeaturesOf(context));
