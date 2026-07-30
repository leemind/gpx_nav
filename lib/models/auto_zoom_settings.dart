/// Ties the map's zoom level to how fast you're going: close in when stopped
/// or crawling, wide out at speed so you can see what's coming.
///
/// The defaults suit a motorcycle or car - fully zoomed out by 90 km/h. All of
/// it is adjustable at runtime from the auto-zoom sheet, because what feels
/// right depends on the road and the rider.
class AutoZoomSettings {
  final bool enabled;

  /// Zoom used at a standstill.
  final double zoomedInLevel;

  /// Zoom used at or above [fullZoomOutSpeedKmh].
  final double zoomedOutLevel;

  /// Speed at which the map reaches [zoomedOutLevel]; below it the zoom
  /// interpolates between the two levels.
  final double fullZoomOutSpeedKmh;

  const AutoZoomSettings({
    this.enabled = true,
    this.zoomedInLevel = 17.5,
    this.zoomedOutLevel = 13,
    this.fullZoomOutSpeedKmh = 90,
  });

  /// The zoom this speed (in m/s) calls for.
  double zoomFor(double speedMetersPerSecond) {
    final speedKmh = speedMetersPerSecond * 3.6;
    final t = fullZoomOutSpeedKmh <= 0
        ? 1.0
        : (speedKmh / fullZoomOutSpeedKmh).clamp(0.0, 1.0);

    final zoom = zoomedInLevel + (zoomedOutLevel - zoomedInLevel) * t;
    return zoom.clamp(kMinZoom, kMaxZoom);
  }

  AutoZoomSettings copyWith({
    bool? enabled,
    double? zoomedInLevel,
    double? zoomedOutLevel,
    double? fullZoomOutSpeedKmh,
  }) {
    return AutoZoomSettings(
      enabled: enabled ?? this.enabled,
      zoomedInLevel: zoomedInLevel ?? this.zoomedInLevel,
      zoomedOutLevel: zoomedOutLevel ?? this.zoomedOutLevel,
      fullZoomOutSpeedKmh: fullZoomOutSpeedKmh ?? this.fullZoomOutSpeedKmh,
    );
  }
}

/// Bounds for the sliders, and for anything [AutoZoomSettings.zoomFor] returns.
const double kMinZoom = 8;
const double kMaxZoom = 19;

/// Zoom changes smaller than this are skipped, so a wobbling GPS speed doesn't
/// have the map redrawing on every fix.
const double kAutoZoomMinStep = 0.1;
