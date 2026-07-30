import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_nav/models/track.dart';
import 'package:gpx_nav/models/track_point.dart';
import 'package:gpx_nav/services/position_interpolator.dart';

void main() {
  group('PositionInterpolator.estimatedRawPosition', () {
    test('returns the fix position with no elapsed time', () {
      final interpolator = PositionInterpolator();
      const fixTime = 0;
      final now = DateTime.fromMillisecondsSinceEpoch(fixTime);

      interpolator.onFix(
        rawPosition: const TrackPoint(51.500, -0.100),
        speedMetersPerSecond: 10,
        headingDegrees: 90, // due east
        now: now,
      );

      final estimate = interpolator.estimatedRawPosition(now)!;
      expect(estimate.lat, closeTo(51.500, 1e-6));
      expect(estimate.lon, closeTo(-0.100, 1e-6));
    });

    test('moves roughly the right distance east after a few seconds', () {
      final interpolator = PositionInterpolator();
      final fixTime = DateTime.fromMillisecondsSinceEpoch(0);

      interpolator.onFix(
        rawPosition: const TrackPoint(51.500, -0.100),
        speedMetersPerSecond: 20, // 20 m/s
        headingDegrees: 90, // due east
        now: fixTime,
      );

      final later = fixTime.add(const Duration(seconds: 5)); // -> 100m east
      final estimate = interpolator.estimatedRawPosition(later)!;

      final moved = haversineMeters(const TrackPoint(51.500, -0.100), estimate);
      expect(moved, closeTo(100, 2));
      // Heading east should increase longitude, not latitude.
      expect(estimate.lat, closeTo(51.500, 0.0005));
      expect(estimate.lon, greaterThan(-0.100));
    });

    test('extrapolation is capped at maxExtrapolation', () {
      final interpolator = PositionInterpolator(maxExtrapolation: const Duration(seconds: 10));
      final fixTime = DateTime.fromMillisecondsSinceEpoch(0);

      interpolator.onFix(
        rawPosition: const TrackPoint(51.500, -0.100),
        speedMetersPerSecond: 20,
        headingDegrees: 90,
        now: fixTime,
      );

      final at10s = interpolator.estimatedRawPosition(fixTime.add(const Duration(seconds: 10)))!;
      final at60s = interpolator.estimatedRawPosition(fixTime.add(const Duration(seconds: 60)))!;

      // Past the cap, the estimate should stop advancing further.
      expect(at60s.lat, closeTo(at10s.lat, 1e-9));
      expect(at60s.lon, closeTo(at10s.lon, 1e-9));
    });

    test('holds still with zero speed', () {
      final interpolator = PositionInterpolator();
      final fixTime = DateTime.fromMillisecondsSinceEpoch(0);

      interpolator.onFix(
        rawPosition: const TrackPoint(51.500, -0.100),
        speedMetersPerSecond: 0,
        headingDegrees: 90,
        now: fixTime,
      );

      final estimate = interpolator.estimatedRawPosition(fixTime.add(const Duration(seconds: 5)))!;
      expect(estimate.lat, closeTo(51.500, 1e-9));
      expect(estimate.lon, closeTo(-0.100, 1e-9));
    });
  });

  group('PositionInterpolator.estimatedProjectedPosition', () {
    test('walks forward along the track geometry, not straight-line', () {
      // An L-shaped track: north for 100m, then east. A straight-line
      // dead-reckoning estimate would cut the corner; the track-following
      // estimate should not.
      final track = Track.fromPoints([
        const TrackPoint(51.500, -0.100),
        const TrackPoint(51.5009, -0.100), // ~100m north
        const TrackPoint(51.5009, -0.0988), // ~83m east from there
      ]);

      final interpolator = PositionInterpolator();
      final fixTime = DateTime.fromMillisecondsSinceEpoch(0);

      interpolator.onFix(
        rawPosition: const TrackPoint(51.500, -0.100),
        speedMetersPerSecond: 20,
        headingDegrees: 0, // irrelevant to the track-following estimate
        track: track,
        distanceAlongTrackMeters: 90, // already most of the way up the first leg
        now: fixTime,
      );

      // 3 seconds later at 20 m/s -> 60m further along the track: past the
      // ~100m corner, so partway along the second (eastward) leg.
      final later = fixTime.add(const Duration(seconds: 3));
      final estimate = interpolator.estimatedProjectedPosition(later)!;

      // Should have passed the corner (lat close to 51.5009) and moved east.
      expect(estimate.lat, closeTo(51.5009, 0.0002));
      expect(estimate.lon, greaterThan(-0.100));
    });

    test('falls back to the raw estimate when there is no track', () {
      final interpolator = PositionInterpolator();
      final fixTime = DateTime.fromMillisecondsSinceEpoch(0);

      interpolator.onFix(
        rawPosition: const TrackPoint(51.500, -0.100),
        speedMetersPerSecond: 10,
        headingDegrees: 90,
        now: fixTime,
      );

      final later = fixTime.add(const Duration(seconds: 2));
      final raw = interpolator.estimatedRawPosition(later);
      final projected = interpolator.estimatedProjectedPosition(later);

      expect(projected!.lat, closeTo(raw!.lat, 1e-9));
      expect(projected.lon, closeTo(raw.lon, 1e-9));
    });

    test('does not run past the end of the track', () {
      final track = Track.fromPoints([
        const TrackPoint(51.500, -0.100),
        const TrackPoint(51.501, -0.100),
      ]);

      final interpolator = PositionInterpolator();
      final fixTime = DateTime.fromMillisecondsSinceEpoch(0);

      interpolator.onFix(
        rawPosition: const TrackPoint(51.501, -0.100),
        speedMetersPerSecond: 50, // fast enough to overshoot the track's end
        headingDegrees: 0,
        track: track,
        distanceAlongTrackMeters: track.totalDistanceMeters - 5,
        now: fixTime,
      );

      final later = fixTime.add(const Duration(seconds: 5));
      final estimate = interpolator.estimatedProjectedPosition(later)!;

      expect(estimate.lat, closeTo(track.points.last.lat, 1e-9));
      expect(estimate.lon, closeTo(track.points.last.lon, 1e-9));
    });
  });
}
