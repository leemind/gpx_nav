import 'dart:math';

/// A single point on a track. Kept as plain lat/lon (+ optional elevation)
/// so all the geometry code stays testable without any Flutter/map deps.
class TrackPoint {
  final double lat;
  final double lon;
  final double? elevationMeters;

  const TrackPoint(this.lat, this.lon, {this.elevationMeters});

  @override
  String toString() => 'TrackPoint($lat, $lon)';
}

/// Great-circle distance between two points, in meters.
double haversineMeters(TrackPoint p1, TrackPoint p2) {
  const r = 6371000.0;
  final dLat = (p2.lat - p1.lat) * pi / 180;
  final dLon = (p2.lon - p1.lon) * pi / 180;
  final a = sin(dLat / 2) * sin(dLat / 2) +
      cos(p1.lat * pi / 180) *
          cos(p2.lat * pi / 180) *
          sin(dLon / 2) *
          sin(dLon / 2);
  return r * 2 * atan2(sqrt(a), sqrt(1 - a));
}

/// Initial bearing (degrees, 0-360, 0 = north) from [from] to [to].
double bearingBetween(TrackPoint from, TrackPoint to) {
  final lat1 = from.lat * pi / 180;
  final lat2 = to.lat * pi / 180;
  final dLon = (to.lon - from.lon) * pi / 180;
  final y = sin(dLon) * cos(lat2);
  final x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon);
  return (atan2(y, x) * 180 / pi + 360) % 360;
}

/// Projects [p] onto the segment [a]->[b] using a local flat-earth
/// approximation (fine for segment lengths of a few km, which is the
/// normal spacing in a recorded GPX track).
TrackPoint projectOntoSegment(TrackPoint p, TrackPoint a, TrackPoint b) {
  const mPerDegLat = 111320.0;
  final mPerDegLon = 111320.0 * cos(a.lat * pi / 180);

  double toX(TrackPoint pt) => (pt.lon - a.lon) * mPerDegLon;
  double toY(TrackPoint pt) => (pt.lat - a.lat) * mPerDegLat;

  final bx = toX(b), by = toY(b);
  final px = toX(p), py = toY(p);

  final abLenSq = bx * bx + by * by;
  final t = abLenSq == 0 ? 0.0 : ((px * bx + py * by) / abLenSq).clamp(0.0, 1.0);

  final projX = t * bx;
  final projY = t * by;

  return TrackPoint(
    a.lat + projY / mPerDegLat,
    a.lon + projX / mPerDegLon,
  );
}
