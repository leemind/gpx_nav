import 'package:gpx/gpx.dart' as gpxlib;

import '../models/track.dart';
import '../models/track_point.dart';
import '../models/waypoint.dart';

class GpxLoader {
  /// Parses raw GPX XML text into a [Track], including its waypoints.
  ///
  /// Prefers the first track's first segment; falls back to the route
  /// (`<rte>`) if the file has no `<trk>`. Runs Douglas-Peucker simplification
  /// so recorded GPS noise doesn't cause spurious turn-cue chatter later.
  static Track parse(String gpxXml, {double simplifyToleranceMeters = 5}) {
    final doc = gpxlib.GpxReader().fromString(gpxXml);

    List<TrackPoint> rawPoints = [];
    var routeIsPath = false;

    if (doc.trks.isNotEmpty && doc.trks.first.trksegs.isNotEmpty) {
      rawPoints = doc.trks.first.trksegs.first.trkpts
          .map((p) => TrackPoint(p.lat!, p.lon!, elevationMeters: p.ele))
          .toList();
    } else if (doc.rtes.isNotEmpty) {
      rawPoints = doc.rtes.first.rtepts
          .map((p) => TrackPoint(p.lat!, p.lon!, elevationMeters: p.ele))
          .toList();
      routeIsPath = true;
    }

    if (rawPoints.length < 2) {
      throw FormatException('GPX file has fewer than 2 usable points');
    }

    final simplified = _douglasPeucker(rawPoints, simplifyToleranceMeters);
    return Track.fromPoints(
      simplified,
      waypoints: _waypoints(doc, routeIsPath: routeIsPath),
    );
  }

  /// Waypoints come from the route's `<rtept>` list, which - unlike a file's
  /// loose `<wpt>` entries - is guaranteed to sit on the route and be in the
  /// order you'll reach them.
  ///
  /// Routing apps mark the stops you asked for as `<trp:ViaPoint>` and the
  /// points they inserted to pin the route to particular roads as
  /// `<trp:ShapingPoint>`; only the former are worth navigating to. Files with
  /// no such markers, and files with no route at all, fall back to `<rtept>`
  /// and `<wpt>` respectively.
  static List<Waypoint> _waypoints(
    gpxlib.Gpx doc, {
    required bool routeIsPath,
  }) {
    final rtepts =
        doc.rtes.isNotEmpty ? doc.rtes.first.rtepts : const <gpxlib.Wpt>[];

    if (rtepts.isNotEmpty) {
      final via = rtepts.where((p) => _hasTag(p.extensions, 'viapoint'));
      if (via.isNotEmpty) return _toWaypoints(via);

      final marked = rtepts.any((p) => _hasTag(p.extensions, 'shapingpoint'));
      // Without markers every rtept is a real stop - unless we're already
      // using them as the route itself, in which case they'd all be waypoints.
      if (!marked && !routeIsPath) return _toWaypoints(rtepts);
    }

    return _toWaypoints(doc.wpts);
  }

  static List<Waypoint> _toWaypoints(Iterable<gpxlib.Wpt> points) {
    final result = <Waypoint>[];

    for (final (i, p) in points.indexed) {
      if (p.lat == null || p.lon == null) continue;

      result.add(
        Waypoint(
          name: p.name?.trim().isNotEmpty == true
              ? p.name!.trim()
              : 'Waypoint ${i + 1}',
          position: TrackPoint(p.lat!, p.lon!, elevationMeters: p.ele),
          arrivalRadiusMeters:
              _findProximity(p.extensions) ?? kDefaultArrivalRadiusMeters,
        ),
      );
    }

    return result;
  }

  /// True if [extensions] contains a tag with this local name, at any depth
  /// and under any namespace prefix.
  static bool _hasTag(Map<String, Object> extensions, String localName) {
    for (final entry in extensions.entries) {
      if (entry.key.split(':').last.toLowerCase() == localName) return true;

      final value = entry.value;
      if (value is Map<String, Object> && _hasTag(value, localName)) return true;
    }
    return false;
  }

  /// Digs a `<Proximity>` value out of the extensions tree. Writers namespace
  /// it differently (`wptx1:`, `gpxx:`, none at all), so match on the tag name
  /// rather than the full path.
  static double? _findProximity(Map<String, Object> extensions) {
    for (final entry in extensions.entries) {
      final value = entry.value;
      if (value is Map<String, Object>) {
        final nested = _findProximity(value);
        if (nested != null) return nested;
      } else if (entry.key.split(':').last.toLowerCase() == 'proximity') {
        final parsed = double.tryParse(value.toString());
        if (parsed != null && parsed > 0) return parsed;
      }
    }
    return null;
  }

  /// Standard Douglas-Peucker line simplification, distance measured via
  /// the same flat-earth segment projection used elsewhere in the app.
  static List<TrackPoint> _douglasPeucker(List<TrackPoint> points, double toleranceMeters) {
    if (points.length < 3) return points;

    double maxDist = 0;
    int index = 0;
    final first = points.first;
    final last = points.last;

    for (var i = 1; i < points.length - 1; i++) {
      final proj = projectOntoSegment(points[i], first, last);
      final d = haversineMeters(points[i], proj);
      if (d > maxDist) {
        maxDist = d;
        index = i;
      }
    }

    if (maxDist > toleranceMeters) {
      final left = _douglasPeucker(points.sublist(0, index + 1), toleranceMeters);
      final right = _douglasPeucker(points.sublist(index), toleranceMeters);
      return [...left.sublist(0, left.length - 1), ...right];
    } else {
      return [first, last];
    }
  }
}
