import 'track_point.dart';
import 'waypoint.dart';

/// Result of projecting a live GPS fix onto the loaded track.
class NearestPointResult {
  final int segmentIndex; // index i such that the point falls on points[i]->points[i+1]
  final TrackPoint projected;
  final double distanceOffTrackMeters;
  final double distanceAlongTrackMeters;

  const NearestPointResult({
    required this.segmentIndex,
    required this.projected,
    required this.distanceOffTrackMeters,
    required this.distanceAlongTrackMeters,
  });
}

/// A loaded GPX track: an ordered list of points plus cumulative distance
/// along the route, precomputed once at load time.
class Track {
  final List<TrackPoint> points;
  final List<double> cumulativeDistanceMeters; // same length as points

  /// Waypoints from the GPX, sorted by how far along the track they fall -
  /// unless [waypointsFollowRoute] is false, in which case they're in the
  /// order the file listed them.
  final List<Waypoint> waypoints;

  /// Whether every waypoint sits on the route, so that
  /// [Waypoint.distanceAlongTrackMeters] can be trusted for ordering and for
  /// measuring distance along the route rather than as the crow flies.
  final bool waypointsFollowRoute;

  Track._(
    this.points,
    this.cumulativeDistanceMeters,
    this.waypoints,
    this.waypointsFollowRoute,
  );

  factory Track.fromPoints(
    List<TrackPoint> points, {
    List<Waypoint> waypoints = const [],
  }) {
    if (points.length < 2) {
      throw ArgumentError('Track needs at least 2 points');
    }
    final cumulative = <double>[0.0];
    for (var i = 1; i < points.length; i++) {
      cumulative.add(
        cumulative[i - 1] + haversineMeters(points[i - 1], points[i]),
      );
    }

    final track = Track._(points, cumulative, const [], false);
    if (waypoints.isEmpty) return track;

    // Project each waypoint onto the route so they can be visited in the
    // order they're actually reached, whatever order the file listed them in.
    final projected = [
      for (final w in waypoints)
        (waypoint: w, nearest: track.nearestPointOn(w.position)),
    ];

    // Projection only means something for waypoints that sit on the route.
    // Files pairing a track with POIs from elsewhere (a different leg, say)
    // would otherwise all collapse onto whichever end of the track is
    // closest, so fall back to the order the file listed them in.
    final allOnRoute = projected.every(
      (p) => p.nearest.distanceOffTrackMeters <= kWaypointOnRouteToleranceMeters,
    );

    final ordered = [
      for (final p in projected)
        p.waypoint.atDistanceAlong(p.nearest.distanceAlongTrackMeters),
    ];
    if (allOnRoute) {
      ordered.sort((a, b) =>
          a.distanceAlongTrackMeters.compareTo(b.distanceAlongTrackMeters));
    }

    return Track._(points, cumulative, ordered, allOnRoute);
  }

  double get totalDistanceMeters => cumulativeDistanceMeters.last;

  /// Finds the closest point ON the track to [pos], searching every segment.
  /// Fine for tracks up to a few thousand points; for very long tracks
  /// you'd want to restrict the search to a window around the last known
  /// segment index instead of scanning the whole thing every fix.
  NearestPointResult nearestPointOn(TrackPoint pos, {int? searchNear, int windowSize = 200}) {
    var startIdx = 0;
    var endIdx = points.length - 2;

    if (searchNear != null) {
      startIdx = (searchNear - windowSize).clamp(0, points.length - 2);
      endIdx = (searchNear + windowSize).clamp(0, points.length - 2);
    }

    var bestSegment = startIdx;
    var bestProjected = points[startIdx];
    var bestDist = double.infinity;

    for (var i = startIdx; i <= endIdx; i++) {
      final proj = projectOntoSegment(pos, points[i], points[i + 1]);
      final d = haversineMeters(pos, proj);
      if (d < bestDist) {
        bestDist = d;
        bestSegment = i;
        bestProjected = proj;
      }
    }

    final distAlong = cumulativeDistanceMeters[bestSegment] +
        haversineMeters(points[bestSegment], bestProjected);

    return NearestPointResult(
      segmentIndex: bestSegment,
      projected: bestProjected,
      distanceOffTrackMeters: bestDist,
      distanceAlongTrackMeters: distAlong,
    );
  }
}
