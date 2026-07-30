import 'dart:math';

import '../models/track.dart';
import '../models/track_point.dart';

/// Estimates where you are between real GPS fixes, so the map can render
/// smoothly rather than only updating once a second - roughly the ceiling
/// for a phone's GNSS chip, and often worse under tree cover or in a cutting.
///
/// Two different things get estimated, because they answer different
/// questions:
/// - [estimatedRawPosition] is straight-line dead reckoning from the last
///   fix's speed and heading: "where are you, really" - which might be off
///   the loaded route.
/// - [estimatedProjectedPosition] instead advances distance travelled along
///   the *track*, then converts back to lat/lon via the track's own
///   geometry - so it follows the road through bends rather than cutting
///   across them. This is what keeps the turn-by-turn arrow moving smoothly
///   through a tunnel or under trees, right up until the next fix corrects
///   it. Falls back to the raw estimate when there's no track loaded, or the
///   last fix wasn't associated with one.
///
/// Extrapolation is capped at [maxExtrapolation] past the last real fix -
/// useful for a short gap in coverage, but indefinite extrapolation with no
/// correction just drifts further from the truth the longer it runs, so past
/// the cap the estimate holds still rather than keeps guessing.
class PositionInterpolator {
  final Duration maxExtrapolation;

  PositionInterpolator({this.maxExtrapolation = const Duration(seconds: 15)});

  TrackPoint? _rawPosition;
  double? _speedMetersPerSecond;
  double? _headingDegrees;
  DateTime? _fixTime;

  Track? _track;
  double? _distanceAlongTrackAtFix;

  double? get lastHeadingDegrees => _headingDegrees;
  double? get lastSpeedMetersPerSecond => _speedMetersPerSecond;

  /// Call on every real GPS fix. Pass [track]/[distanceAlongTrackMeters] as
  /// null when no route is loaded, or the fix couldn't be projected onto one.
  void onFix({
    required TrackPoint rawPosition,
    required double? speedMetersPerSecond,
    required double? headingDegrees,
    Track? track,
    double? distanceAlongTrackMeters,
    DateTime? now,
  }) {
    _rawPosition = rawPosition;
    _speedMetersPerSecond = speedMetersPerSecond;
    _headingDegrees = headingDegrees;
    _track = track;
    _distanceAlongTrackAtFix = distanceAlongTrackMeters;
    _fixTime = now ?? DateTime.now();
  }

  /// Straight-line estimate of your actual position right now.
  TrackPoint? estimatedRawPosition(DateTime now) {
    final from = _rawPosition;
    if (from == null) return null;

    final distance = _extrapolationDistanceMeters(now);
    final heading = _headingDegrees;
    if (distance == null || distance <= 0 || heading == null) return from;

    return _advanceStraightLine(from, heading, distance);
  }

  /// Estimate of your position projected onto the loaded track, walking
  /// forward along its geometry. Falls back to [estimatedRawPosition] when
  /// there's no track, or the last fix wasn't associated with one.
  TrackPoint? estimatedProjectedPosition(DateTime now) {
    final track = _track;
    final startDistance = _distanceAlongTrackAtFix;
    if (track == null || startDistance == null) return estimatedRawPosition(now);

    final distance = _extrapolationDistanceMeters(now) ?? 0;
    return _pointAtDistanceAlongTrack(track, startDistance + distance);
  }

  /// How far to project forward, in meters, given elapsed time since the
  /// last fix and its speed - or null if we don't have enough to go on.
  double? _extrapolationDistanceMeters(DateTime now) {
    final fixTime = _fixTime;
    final speed = _speedMetersPerSecond;
    if (fixTime == null || speed == null || speed <= 0) return null;

    var elapsed = now.difference(fixTime);
    if (elapsed <= Duration.zero) return 0;
    if (elapsed > maxExtrapolation) elapsed = maxExtrapolation;

    return speed * elapsed.inMilliseconds / 1000;
  }

  TrackPoint _pointAtDistanceAlongTrack(Track track, double targetDistance) {
    final cumulative = track.cumulativeDistanceMeters;
    final points = track.points;

    if (targetDistance <= 0) return points.first;
    if (targetDistance >= cumulative.last) return points.last;

    // cumulative is sorted ascending, so binary search for the segment
    // targetDistance falls in.
    var lo = 0, hi = cumulative.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (cumulative[mid] < targetDistance) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final segmentEnd = lo.clamp(1, points.length - 1);
    final segmentStart = segmentEnd - 1;

    final segStart = cumulative[segmentStart];
    final segEnd = cumulative[segmentEnd];
    final segLength = segEnd - segStart;
    final t = segLength <= 0 ? 0.0 : ((targetDistance - segStart) / segLength).clamp(0.0, 1.0);

    final a = points[segmentStart];
    final b = points[segmentEnd];
    return TrackPoint(a.lat + (b.lat - a.lat) * t, a.lon + (b.lon - a.lon) * t);
  }

  /// Projects [from] forward by [distanceMeters] along [headingDegrees],
  /// using the standard spherical "destination point given distance and
  /// bearing" formula.
  TrackPoint _advanceStraightLine(TrackPoint from, double headingDegrees, double distanceMeters) {
    const earthRadiusMeters = 6371000.0;
    final bearing = headingDegrees * pi / 180;
    final lat1 = from.lat * pi / 180;
    final lon1 = from.lon * pi / 180;
    final angularDistance = distanceMeters / earthRadiusMeters;

    final sinLat2 = sin(lat1) * cos(angularDistance) + cos(lat1) * sin(angularDistance) * cos(bearing);
    final lat2 = asin(sinLat2.clamp(-1.0, 1.0));

    final y = sin(bearing) * sin(angularDistance) * cos(lat1);
    final x = cos(angularDistance) - sin(lat1) * sin(lat2);
    final lon2 = lon1 + atan2(y, x);

    return TrackPoint(lat2 * 180 / pi, lon2 * 180 / pi);
  }
}
