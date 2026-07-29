import 'dart:async';
import 'dart:math';

import 'package:flutter_compass/flutter_compass.dart';
import 'package:geolocator/geolocator.dart';

import '../models/nav_state.dart';
import '../models/track.dart';
import '../models/track_point.dart';
import '../models/waypoint.dart';
import 'instructions.dart';

/// How far off the loaded track (in meters) counts as "off route".
const double kOffRouteThresholdMeters = 40;

/// Below this speed over ground (m/s, ~1.8 km/h) a time-to-go estimate is
/// noise, so we report no ETA rather than a wild one.
const double kMinSpeedForEtaMetersPerSecond = 0.5;

/// A single GPS fix, plus the navigation state derived from it once a track
/// has been loaded. [nav] is null while we're just showing where you are.
class LocationUpdate {
  final TrackPoint position;
  final double accuracyMeters;
  final double? headingDegrees;

  /// Smoothed speed over ground in m/s, null if the GPS isn't reporting it.
  final double? speedMetersPerSecond;
  final NavState? nav;

  /// Progress to the active waypoint, null when the track has none left.
  final WaypointProgress? waypoint;

  const LocationUpdate({
    required this.position,
    required this.accuracyMeters,
    required this.headingDegrees,
    required this.speedMetersPerSecond,
    required this.nav,
    required this.waypoint,
  });
}

/// Wires GPS + compass streams together and emits a [LocationUpdate] the UI
/// can render directly. Runs with or without a track: set [track] when a GPX
/// is loaded and subsequent fixes carry turn-by-turn state as well.
class PositionTracker {
  StreamSubscription<Position>? _positionSub;
  StreamSubscription<CompassEvent>? _compassSub;

  final _controller = StreamController<LocationUpdate>.broadcast();
  Stream<LocationUpdate> get stream => _controller.stream;

  Track? _track;
  double? _lastHeading;
  double? _smoothedSpeed;
  int? _lastSegmentIndex;
  int _waypointIndex = 0;
  Position? _lastFix;

  Track? get track => _track;

  /// Swapping the track re-emits the last fix so the route appears with a
  /// position on it straight away, rather than after the next GPS update.
  set track(Track? value) {
    _track = value;
    _lastSegmentIndex = null;
    _waypointIndex = 0;
    final fix = _lastFix;
    if (fix != null) _onPosition(fix);
  }

  /// Manually advance to the next waypoint, for when you've passed one wide
  /// enough that the arrival radius never triggered.
  void skipWaypoint() {
    final waypoints = _track?.waypoints;
    if (waypoints == null || _waypointIndex >= waypoints.length) return;

    _waypointIndex++;
    final fix = _lastFix;
    if (fix != null) _onPosition(fix);
  }

  Future<void> start() async {
    final permission = await _ensurePermission();
    if (!permission) {
      _controller.addError('Location permission denied');
      return;
    }

    _compassSub = FlutterCompass.events?.listen((event) {
      _lastHeading = event.heading;
    });

    // Seed with the last known fix so something shows on screen immediately -
    // a cold GPS fix can take tens of seconds.
    final lastKnown = await Geolocator.getLastKnownPosition();
    if (lastKnown != null && _lastFix == null) _onPosition(lastKnown);

    _positionSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 2, // meters between updates
      ),
    ).listen(_onPosition, onError: _controller.addError);
  }

  void _onPosition(Position pos) {
    _lastFix = pos;

    final raw = TrackPoint(pos.latitude, pos.longitude);
    // Prefer compass heading (works when stationary); fall back to GPS
    // course-over-ground if the compass stream isn't available.
    final heading = _lastHeading ?? (pos.heading.isFinite ? pos.heading : null);
    final speed = _updateSpeed(pos);

    // One projection onto the track per fix, shared by the turn cue and the
    // waypoint distance.
    final track = _track;
    final nearest = track?.nearestPointOn(raw, searchNear: _lastSegmentIndex);
    if (nearest != null) _lastSegmentIndex = nearest.segmentIndex;

    _controller.add(
      LocationUpdate(
        position: raw,
        accuracyMeters: pos.accuracy,
        headingDegrees: heading,
        speedMetersPerSecond: speed,
        nav: track == null ? null : _navFor(track, raw, nearest!, heading),
        waypoint: track == null
            ? null
            : _waypointProgress(track, raw, nearest!, speed),
      ),
    );
  }

  /// Raw GPS speed jumps around enough to make an ETA flicker, so smooth it
  /// with an exponential moving average.
  double? _updateSpeed(Position pos) {
    if (!pos.speed.isFinite || pos.speed < 0) return _smoothedSpeed;

    final previous = _smoothedSpeed;
    _smoothedSpeed = previous == null ? pos.speed : previous * 0.7 + pos.speed * 0.3;
    return _smoothedSpeed;
  }

  /// Advances past any waypoints we've reached, then reports distance and
  /// time to whatever is next.
  WaypointProgress? _waypointProgress(
    Track track,
    TrackPoint raw,
    NearestPointResult nearest,
    double? speed,
  ) {
    final waypoints = track.waypoints;
    if (waypoints.isEmpty) return null;

    // Measuring along the route only works if the waypoints are on it; for
    // files whose waypoints sit off the track we can only do great-circle.
    final alongRoute = track.waypointsFollowRoute;
    final onRoute = nearest.distanceOffTrackMeters <= kOffRouteThresholdMeters;

    double? distance;
    while (_waypointIndex < waypoints.length) {
      final wp = waypoints[_waypointIndex];
      final remaining =
          wp.distanceAlongTrackMeters - nearest.distanceAlongTrackMeters;

      // Reached it, or rode past it on the route without ever getting inside
      // the arrival radius (wrong side of a dual carriageway, say).
      final reached = haversineMeters(raw, wp.position) <= wp.arrivalRadiusMeters;
      final passed = alongRoute && onRoute && remaining < -wp.arrivalRadiusMeters;
      if (reached || passed) {
        _waypointIndex++;
        continue;
      }

      // Distance along the route, not as the crow flies. Any detour back to
      // the route isn't counted - only what's left of the route itself.
      distance = alongRoute
          ? max(0.0, remaining)
          : haversineMeters(raw, wp.position);
      break;
    }

    if (_waypointIndex >= waypoints.length || distance == null) return null;

    return WaypointProgress(
      waypoint: waypoints[_waypointIndex],
      index: _waypointIndex,
      total: waypoints.length,
      distanceMeters: distance,
      timeToGo: speed != null && speed >= kMinSpeedForEtaMetersPerSecond
          ? Duration(seconds: (distance / speed).round())
          : null,
    );
  }

  NavState _navFor(
    Track track,
    TrackPoint raw,
    NearestPointResult nearest,
    double? heading,
  ) {
    return NavState(
      rawPosition: raw,
      projectedPosition: nearest.projected,
      segmentIndex: nearest.segmentIndex,
      distanceOffTrackMeters: nearest.distanceOffTrackMeters,
      distanceAlongTrackMeters: nearest.distanceAlongTrackMeters,
      distanceRemainingMeters:
          track.totalDistanceMeters - nearest.distanceAlongTrackMeters,
      headingDegrees: heading,
      instruction: InstructionGenerator.generate(
        track,
        nearest.segmentIndex,
        nearest.distanceAlongTrackMeters,
      ),
      isOffRoute: nearest.distanceOffTrackMeters > kOffRouteThresholdMeters,
    );
  }

  Future<bool> _ensurePermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) return false;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    return permission == LocationPermission.always ||
        permission == LocationPermission.whileInUse;
  }

  void dispose() {
    _positionSub?.cancel();
    _compassSub?.cancel();
    _controller.close();
  }
}
