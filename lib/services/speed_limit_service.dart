import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/track_point.dart';

/// Looks up the speed limit of the nearest tagged road to a GPS fix, using
/// OpenStreetMap's `maxspeed` data via the public Overpass API.
///
/// This is a "what road am I probably on" lookup, not routing - it asks
/// Overpass for every tagged road within [searchRadiusMeters] and picks
/// whichever one's geometry the fix actually sits closest to (reusing the
/// same point-to-segment projection the route-tracking code uses).
///
/// Queries are throttled by both distance and time so a live GPS stream
/// doesn't hammer Overpass. The public instance has a fair-use policy
/// (https://operations.osmfoundation.org/policies/overpass/) that isn't
/// meant for frequent polling from every install of an app - fine for your
/// own use and testing, but for anything wider you'd want a self-hosted
/// Overpass mirror or a commercial maxspeed feed instead.
class SpeedLimitService {
  final Uri endpoint;
  final double searchRadiusMeters;
  final double requeryDistanceMeters;
  final Duration minInterval;
  final http.Client _client;

  SpeedLimitService({
    Uri? endpoint,
    this.searchRadiusMeters = 50,
    this.requeryDistanceMeters = 60,
    this.minInterval = const Duration(seconds: 8),
    http.Client? client,
  })  : endpoint = endpoint ?? Uri.parse('https://overpass-api.de/api/interpreter'),
        _client = client ?? http.Client();

  final _controller = StreamController<double?>.broadcast();

  /// Speed limit of the nearest tagged road, in mph. Null means either no
  /// tagged road was found nearby, or we haven't looked yet.
  Stream<double?> get limitMphStream => _controller.stream;

  TrackPoint? _lastQueryPoint;
  DateTime? _lastQueryTime;
  bool _inFlight = false;
  double? _lastResult;

  /// Call on every GPS fix. Only actually queries Overpass once we've moved
  /// far enough, or long enough has passed, since the last lookup - not on
  /// every single fix.
  void onPosition(TrackPoint pos) {
    final last = _lastQueryPoint;
    final now = DateTime.now();

    final movedEnough =
        last == null || haversineMeters(last, pos) >= requeryDistanceMeters;
    final longEnough =
        _lastQueryTime == null || now.difference(_lastQueryTime!) >= minInterval;

    if (_inFlight || !movedEnough || !longEnough) return;

    _lastQueryPoint = pos;
    _lastQueryTime = now;
    unawaited(_query(pos));
  }

  Future<void> _query(TrackPoint pos) async {
    _inFlight = true;
    try {
      final limit = await _fetchNearestMaxspeed(pos);
      _lastResult = limit;
      _controller.add(limit);
    } catch (_) {
      // Network hiccup, timeout, or nothing tagged nearby - keep showing
      // whatever we last knew rather than flashing to "unknown" on a blip.
      _controller.add(_lastResult);
    } finally {
      _inFlight = false;
    }
  }

  Future<double?> _fetchNearestMaxspeed(TrackPoint pos) async {
    final query = '[out:json][timeout:10];'
        'way(around:$searchRadiusMeters,${pos.lat},${pos.lon})[highway][maxspeed];'
        'out geom tags;';

    final response = await _client
        .post(endpoint, body: {'data': query})
        .timeout(const Duration(seconds: 12));

    if (response.statusCode != 200) return null;

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final elements = decoded['elements'] as List<dynamic>? ?? [];
    if (elements.isEmpty) return null;

    String? bestMaxspeed;
    String? bestHighway;
    var bestDistance = double.infinity;

    for (final element in elements) {
      final tags = element['tags'] as Map<String, dynamic>?;
      final maxspeed = tags?['maxspeed'] as String?;
      if (maxspeed == null) continue;

      final geometry = element['geometry'] as List<dynamic>?;
      if (geometry == null || geometry.length < 2) continue;

      final wayPoints = [
        for (final g in geometry)
          TrackPoint((g['lat'] as num).toDouble(), (g['lon'] as num).toDouble()),
      ];

      for (var i = 0; i < wayPoints.length - 1; i++) {
        final proj = projectOntoSegment(pos, wayPoints[i], wayPoints[i + 1]);
        final d = haversineMeters(pos, proj);
        if (d < bestDistance) {
          bestDistance = d;
          bestMaxspeed = maxspeed;
          bestHighway = tags?['highway'] as String?;
        }
      }
    }

    if (bestMaxspeed == null) return null;
    return parseMaxspeedMph(bestMaxspeed, highway: bestHighway);
  }

  void dispose() {
    _controller.close();
    _client.close();
  }
}

/// Parses an OSM `maxspeed` tag value into mph. Handles explicit values
/// ("30 mph", or a bare number, assumed km/h per OSM convention when no unit
/// is given), the UK-specific implicit-limit tags ("GB:nsl_single" etc.),
/// and the generic `national` value.
double? parseMaxspeedMph(String raw, {String? highway}) {
  final value = raw.trim().toLowerCase();

  if (value == 'national' || value == 'signals' || value == 'variable') {
    return _nationalLimitMph(highway);
  }

  if (value.startsWith('gb:')) {
    return switch (value) {
      'gb:motorway' => 70,
      'gb:nsl_dual' => 70,
      'gb:nsl_single' => 60,
      'gb:urban' => 30,
      _ => _nationalLimitMph(highway),
    };
  }

  final mphMatch = RegExp(r'^(\d+(\.\d+)?)\s*mph$').firstMatch(value);
  if (mphMatch != null) return double.tryParse(mphMatch.group(1)!);

  final numericMatch = RegExp(r'^(\d+(\.\d+)?)(\s*km/?h)?$').firstMatch(value);
  if (numericMatch != null) {
    final kmh = double.tryParse(numericMatch.group(1)!);
    return kmh == null ? null : kmh * 0.621371;
  }

  return null;
}

/// Best-effort UK national speed limit by road type, for when `maxspeed` is
/// `national` rather than an explicit number. OSM alone can't reliably tell
/// single from dual carriageway without extra tags this lookup doesn't
/// request, so trunk/primary roads are assumed dual (70) - that errs toward
/// the faster limit rather than the slower one. Treat this as indicative,
/// not authoritative.
double _nationalLimitMph(String? highway) {
  switch (highway) {
    case 'motorway':
    case 'motorway_link':
    case 'trunk':
    case 'trunk_link':
    case 'primary':
    case 'primary_link':
      return 70;
    default:
      return 60;
  }
}
