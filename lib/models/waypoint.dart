import 'track_point.dart';

/// Used when a GPX waypoint doesn't carry its own arrival radius.
const double kDefaultArrivalRadiusMeters = 60;

/// How far off the track a waypoint can sit and still count as being "on the
/// route" for ordering purposes.
const double kWaypointOnRouteToleranceMeters = 500;

/// A `<wpt>` from the GPX file, placed in route order.
class Waypoint {
  final String name;
  final TrackPoint position;

  /// How close counts as "reached". Garmin-flavoured files carry this as
  /// `<wptx1:Proximity>`; otherwise [kDefaultArrivalRadiusMeters].
  final double arrivalRadiusMeters;

  /// Distance from the start of the track to this waypoint's projection onto
  /// it. GPX lists waypoints in arbitrary order, so this is what puts them in
  /// the order you'll actually reach them.
  final double distanceAlongTrackMeters;

  const Waypoint({
    required this.name,
    required this.position,
    this.arrivalRadiusMeters = kDefaultArrivalRadiusMeters,
    this.distanceAlongTrackMeters = 0,
  });

  Waypoint atDistanceAlong(double meters) => Waypoint(
        name: name,
        position: position,
        arrivalRadiusMeters: arrivalRadiusMeters,
        distanceAlongTrackMeters: meters,
      );
}

/// Live progress towards the active waypoint.
class WaypointProgress {
  final Waypoint waypoint;
  final int index; // 0-based position in the track's waypoint list
  final int total;

  /// DTW: distance still to ride along the route to reach the waypoint.
  /// Falls back to great-circle distance for files whose waypoints don't sit
  /// on the route (see [Track.waypointsFollowRoute]).
  final double distanceMeters;

  /// TTW: [distanceMeters] at current speed over ground. Null when we're too
  /// slow (or stopped) for the estimate to mean anything.
  final Duration? timeToGo;

  const WaypointProgress({
    required this.waypoint,
    required this.index,
    required this.total,
    required this.distanceMeters,
    required this.timeToGo,
  });
}
