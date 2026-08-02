import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as ll;

import '../models/auto_zoom_settings.dart';
import '../models/nav_state.dart';
import '../models/track.dart';
import '../models/track_point.dart';
import '../services/gpx_loader.dart';
import '../services/incoming_gpx.dart';
import '../services/persistent_tile_provider.dart';
import '../services/position_interpolator.dart';
import '../services/position_tracker.dart';
import '../services/speed_limit_service.dart';
import '../widgets/auto_zoom_sheet.dart';
import '../widgets/instruction_banner.dart';
import '../widgets/speed_limit_badge.dart';
import '../widgets/waypoint_banner.dart';

enum ViewMode { northUp, trackUp, tilted3d }

/// How long the map stays where the user put it after a manual pan/zoom
/// before automatic follow takes over again.
const kDefaultFollowResumeDelay = Duration(minutes: 2);

class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    this.followResumeDelay = kDefaultFollowResumeDelay,
  });

  /// Idle time after a manual map gesture before follow-mode resumes.
  final Duration followResumeDelay;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final MapController _mapController = MapController();

  Track? _track;
  late final PositionTracker _tracker;
  LocationUpdate? _fix;
  ViewMode _viewMode = ViewMode.northUp;

  /// While false the camera is left alone - the user has panned the map and
  /// we don't want new fixes yanking it back.
  bool _following = true;
  Timer? _followResumeTimer;

  AutoZoomSettings _autoZoom = const AutoZoomSettings();

  late final SpeedLimitService _speedLimitService;
  double? _speedLimitMph;

  final PositionInterpolator _interpolator = PositionInterpolator();

  // Built once, not in build() - reconstructing a tile provider on every
  // rebuild is a real performance cost (it'd open a fresh connection to the
  // tile server each time). See persistent_tile_provider.dart.
  final PersistentTileProvider _tileProvider = PersistentTileProvider();

  NavState? get _navState => _fix?.nav;

  /// Current speed in mph, for comparing against [_speedLimitMph] - the
  /// tracker reports speed in m/s (SI, matches geolocator).
  double? get _currentSpeedMph {
    final mps = _fix?.speedMetersPerSecond;
    return mps == null ? null : mps * 2.2369362921;
  }

  @override
  void initState() {
    super.initState();

    // Location runs from launch, with or without a route loaded - otherwise
    // the map can't show you where you are until you've picked a GPX.
    _tracker = PositionTracker();

    _speedLimitService = SpeedLimitService();
    _speedLimitService.limitMphStream.listen((limit) {
      if (mounted) setState(() => _speedLimitMph = limit);
    });

    _tracker.stream.listen(
      (fix) {
        setState(() => _fix = fix);
        _speedLimitService.onPosition(fix.position);
        // Camera and marker updates now come from _LiveLocationLayer's own
        // render loop, which reads through the interpolator - this just
        // gives it a new real fix to estimate from/correct toward.
        _interpolator.onFix(
          rawPosition: fix.position,
          speedMetersPerSecond: fix.speedMetersPerSecond,
          headingDegrees: fix.headingDegrees,
          track: _track,
          distanceAlongTrackMeters: fix.nav?.distanceAlongTrackMeters,
        );
      },
      onError: (err) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Location error: $err')),
          );
        }
      },
    );
    _tracker.start();

    // Routes opened from Files, an email attachment or the share sheet.
    IncomingGpx.listen(_parseAndLoad);
    IncomingGpx.takeLaunchFile().then((xml) {
      if (xml != null) _parseAndLoad(xml);
    });
  }

  @override
  void dispose() {
    _followResumeTimer?.cancel();
    _tracker.dispose();
    _speedLimitService.dispose();
    super.dispose();
  }

  Future<void> _loadGpx() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['gpx'],
    );
    if (result == null || result.files.isEmpty) return;

    try {
      // readAsBytes() pulls the data on demand, so we don't have to ask the
      // picker to buffer every picked file up front.
      final bytes = await result.files.single.readAsBytes();
      _parseAndLoad(utf8.decode(bytes));
    } catch (e) {
      _showError('Could not read file: $e');
    }
  }

  void _parseAndLoad(String gpxXml) {
    try {
      _loadTrack(GpxLoader.parse(gpxXml));
    } catch (e) {
      _showError('Could not load GPX: $e');
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  void _loadTrack(Track track) {
    _tracker.track = track;

    // Showing the whole route is more useful than staying glued to a fix that
    // may be nowhere near it, so pause follow-mode until the user recentres.
    _followResumeTimer?.cancel();
    _followResumeTimer = null;

    setState(() {
      _track = track;
      _following = false;
    });

    final bounds = LatLngBounds.fromPoints(
      track.points.map((p) => ll.LatLng(p.lat, p.lon)).toList(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _mapController.fitCamera(CameraFit.bounds(bounds: bounds, padding: const EdgeInsets.all(40)));
    });
  }

  /// Follows your actual GPS position (smoothly interpolated between real
  /// fixes), not the projection onto the track - projecting would drag the
  /// camera to a route that might be miles away. Called by
  /// [_LiveLocationLayer] on every render tick, not just on real fixes.
  void _updateCameraTo(TrackPoint position, double? headingDegrees, double? speedMetersPerSecond) {
    if (!_following) return;

    final target = ll.LatLng(position.lat, position.lon);

    double rotation = 0;
    if (_viewMode != ViewMode.northUp && headingDegrees != null) {
      rotation = -headingDegrees;
    }

    _mapController.moveAndRotate(target, _zoomForSpeed(speedMetersPerSecond), rotation);
  }

  /// Speed-linked zoom, or whatever zoom the map is already at when auto-zoom
  /// is off or we have no speed to go on.
  double _zoomForSpeed(double? speedMetersPerSecond) {
    final current = _mapController.camera.zoom;
    if (!_autoZoom.enabled || speedMetersPerSecond == null) return current;

    final wanted = _autoZoom.zoomFor(speedMetersPerSecond);
    // Leave the map alone for changes too small to be worth a redraw.
    return (wanted - current).abs() < kAutoZoomMinStep ? current : wanted;
  }

  void _openAutoZoomSheet() {
    showAutoZoomSheet(
      context,
      settings: _autoZoom,
      onChanged: (settings) {
        setState(() => _autoZoom = settings);
        // No need to force a camera refresh here - the render loop reads
        // _autoZoom fresh every ~50ms, so a slider drag shows up on its own
        // within a tick or two.
      },
    );
  }

  /// A manual pan/zoom suspends follow-mode; it comes back on its own once
  /// the map has been left alone for [MapScreen.followResumeDelay].
  void _onPositionChanged(MapCamera camera, bool hasGesture) {
    if (!hasGesture) return;

    _followResumeTimer?.cancel();
    _followResumeTimer = Timer(widget.followResumeDelay, _resumeFollow);
    if (_following) setState(() => _following = false);
  }

  void _resumeFollow() {
    _followResumeTimer?.cancel();
    _followResumeTimer = null;
    if (!mounted) return;

    // The render loop picks this up on its next tick (within ~50ms), so no
    // need to force a camera move here.
    setState(() => _following = true);
  }

  /// Snap the camera back to the current fix and re-arm follow-mode straight
  /// away, without waiting out the resume delay.
  void _recentre() => _resumeFollow();

  void _skipWaypoint() => _tracker.skipWaypoint();

  void _cycleViewMode() {
    setState(() {
      _viewMode = switch (_viewMode) {
        ViewMode.northUp => ViewMode.trackUp,
        ViewMode.trackUp => ViewMode.tilted3d,
        ViewMode.tilted3d => ViewMode.northUp,
      };
      if (_viewMode == ViewMode.northUp) {
        _mapController.rotate(0);
      }
    });
  }

  String get _viewModeLabel => switch (_viewMode) {
        ViewMode.northUp => 'North Up',
        ViewMode.trackUp => 'Track Up',
        ViewMode.tilted3d => '3D',
      };

  @override
  Widget build(BuildContext context) {
    final track = _track;

    return Scaffold(
      body: Stack(
        children: [
          _buildMap(track),

          // Top controls: load GPX + cycle view mode.
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  FloatingActionButton.small(
                    heroTag: 'load',
                    onPressed: _loadGpx,
                    child: const Icon(Icons.folder_open),
                  ),
                  const SizedBox(width: 12),
                  FloatingActionButton.extended(
                    heroTag: 'mode',
                    onPressed: _cycleViewMode,
                    icon: const Icon(Icons.threed_rotation),
                    label: Text(_viewModeLabel),
                  ),
                  const Spacer(),
                  SpeedLimitBadge(
                    limitMph: _speedLimitMph,
                    currentSpeedMph: _currentSpeedMph,
                  ),
                  const SizedBox(width: 12),
                  FloatingActionButton.small(
                    heroTag: 'autozoom',
                    onPressed: _openAutoZoomSheet,
                    tooltip: 'Auto-zoom settings',
                    // Muted while auto-zoom is switched off.
                    backgroundColor: _autoZoom.enabled ? null : Colors.grey.shade300,
                    foregroundColor: _autoZoom.enabled ? null : Colors.black45,
                    child: const Icon(Icons.speed),
                  ),
                  const SizedBox(width: 12),
                  FloatingActionButton.small(
                    heroTag: 'recentre',
                    // No fix yet means there's nothing to centre on.
                    onPressed: _fix == null ? null : _recentre,
                    // Hollow crosshair while follow-mode is suspended.
                    child: Icon(
                      _following ? Icons.my_location : Icons.location_searching,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Waypoint + turn-cue banners along the bottom of the screen.
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: _buildBanners(),
          ),
        ],
      ),
    );
  }

  /// Stacked in portrait; side by side in landscape, where vertical space is
  /// scarce and there's width going spare.
  Widget _buildBanners() {
    final banners = <Widget>[
      if (_fix?.waypoint != null) WaypointBanner(progress: _fix!.waypoint!, onSkip: _skipWaypoint),
      if (_navState != null)
        InstructionBanner(
          instruction: _navState!.instruction,
          isOffRoute: _navState!.isOffRoute,
        ),
    ];

    if (MediaQuery.orientationOf(context) == Orientation.portrait) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, banner) in banners.indexed) ...[
            if (i > 0) const SizedBox(height: 12),
            banner,
          ],
        ],
      );
    }

    return IntrinsicHeight(
      child: Row(
        // Equal heights, so a two-line waypoint box doesn't leave the turn
        // cue floating at a different size beside it.
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, banner) in banners.indexed) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(child: banner),
          ],
        ],
      ),
    );
  }

  Widget _buildMap(Track? track) {
    final mapWidget = FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: const ll.LatLng(51.5, -0.1),
        initialZoom: 13,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all,
        ),
        onPositionChanged: _onPositionChanged,
      ),
      children: [
        TileLayer(
          // Swap for your own tile server / API key in production -
          // the public OSM tile server has a usage policy and isn't
          // meant for high-volume or commercial apps.
          urlTemplate: 'https://api.maptiler.com/maps/streets-v4/{z}/{x}/{y}.png?key=sdPTabXH0tyXlzma5kCR',
          userAgentPackageName: 'tech.sailstudio.gpx_nav',
          tileProvider: _tileProvider,
        ),
        if (track != null)
          PolylineLayer(
            polylines: [
              Polyline(
                points: track.points.map((p) => ll.LatLng(p.lat, p.lon)).toList(),
                strokeWidth: 5,
                color: Colors.blueAccent,
              ),
            ],
          ),
        // GPX waypoints, with the one we're heading for drawn larger.
        if (track != null && track.waypoints.isNotEmpty)
          CircleLayer(
            circles: [
              for (final (i, w) in track.waypoints.indexed)
                CircleMarker(
                  point: ll.LatLng(w.position.lat, w.position.lon),
                  radius: i == _fix?.waypoint?.index ? 9 : 5,
                  color: Colors.red,
                  borderColor: Colors.white,
                  borderStrokeWidth: 2,
                ),
            ],
          ),
        // Live "you are here" dot + on-route arrow, smoothly interpolated
        // between GPS fixes - runs its own render loop, so it doesn't force
        // the layers above to repaint every frame.
        _LiveLocationLayer(
          interpolator: _interpolator,
          accuracyMeters: _fix?.accuracyMeters,
          onFrame: _updateCameraTo,
        ),
      ],
    );

    if (_viewMode != ViewMode.tilted3d) return mapWidget;

    // Cheap perspective tilt for a "3D" feel. This is a visual trick, not
    // a real 3D renderer - flutter_map is a flat 2D tile map underneath.
    // If you need genuine pitch/perspective tiles, swap flutter_map for
    // maplibre_gl instead (see README).
    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.identity()
        ..setEntry(3, 2, 0.0015)
        ..rotateX(-1.0), // radians; tune tilt angle to taste
      child: mapWidget,
    );
  }
}

/// The familiar "you are here" dot: solid blue with a white ring.
class _LocationDot extends StatelessWidget {
  const _LocationDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.blue,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 1)),
        ],
      ),
    );
  }
}

/// Smoothly animates the "you are here" dot and the on-route nav arrow
/// between real GPS fixes - phone GNSS chips typically only produce a fix
/// once a second, which reads as jerky next to something like Google Maps.
///
/// Runs its own ticker and calls setState on itself only, not the parent -
/// see [PositionInterpolator] for the dead-reckoning math. This means the
/// tile/polyline/waypoint layers around it don't get rebuilt on every render
/// tick, just this one small widget.
class _LiveLocationLayer extends StatefulWidget {
  final PositionInterpolator interpolator;
  final double? accuracyMeters;

  /// Called every render tick with the latest displayed raw position, so the
  /// parent can drive the camera off the same smoothed data the dot uses.
  final void Function(TrackPoint position, double? headingDegrees, double? speedMetersPerSecond) onFrame;

  const _LiveLocationLayer({
    required this.interpolator,
    required this.accuracyMeters,
    required this.onFrame,
  });

  @override
  State<_LiveLocationLayer> createState() => _LiveLocationLayerState();
}

class _LiveLocationLayerState extends State<_LiveLocationLayer> with SingleTickerProviderStateMixin {
  // ~20Hz: smooth enough to watch without redrawing (and burning battery) at
  // a full 60fps for something that only moves a few metres between frames.
  static const _renderInterval = Duration(milliseconds: 50);

  // How far the displayed position eases toward the latest estimate on each
  // render tick. Low enough to smooth GPS jitter and correction jumps when a
  // real fix disagrees with the dead-reckoned guess; high enough not to
  // visibly lag a moving vehicle.
  static const _smoothingAlpha = 0.25;

  late final Ticker _ticker;
  DateTime _lastRender = DateTime.now();
  TrackPoint? _displayedRaw;
  TrackPoint? _displayedProjected;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _onTick(Duration _) {
    final now = DateTime.now();
    if (now.difference(_lastRender) < _renderInterval) return;
    _lastRender = now;

    final rawTarget = widget.interpolator.estimatedRawPosition(now);
    if (rawTarget == null) return; // no fix yet

    final projectedTarget = widget.interpolator.estimatedProjectedPosition(now);

    final nextRaw = _eased(_displayedRaw, rawTarget);
    final nextProjected = projectedTarget == null ? null : _eased(_displayedProjected, projectedTarget);

    setState(() {
      _displayedRaw = nextRaw;
      _displayedProjected = nextProjected;
    });

    widget.onFrame(
      nextRaw,
      widget.interpolator.lastHeadingDegrees,
      widget.interpolator.lastSpeedMetersPerSecond,
    );
  }

  TrackPoint _eased(TrackPoint? current, TrackPoint target) {
    if (current == null) return target;
    return TrackPoint(
      current.lat + (target.lat - current.lat) * _smoothingAlpha,
      current.lon + (target.lon - current.lon) * _smoothingAlpha,
    );
  }

  @override
  Widget build(BuildContext context) {
    final raw = _displayedRaw;
    if (raw == null) return const SizedBox.shrink();

    final heading = widget.interpolator.lastHeadingDegrees;
    final accuracy = widget.accuracyMeters;

    return Stack(
      fit: StackFit.expand,
      children: [
        if (accuracy != null)
          CircleLayer(
            circles: [
              CircleMarker(
                point: ll.LatLng(raw.lat, raw.lon),
                radius: accuracy,
                useRadiusInMeter: true,
                color: Colors.blue.withValues(alpha: 0.12),
                borderColor: Colors.blue.withValues(alpha: 0.3),
                borderStrokeWidth: 1,
              ),
            ],
          ),
        MarkerLayer(
          markers: [
            // Where you actually are.
            Marker(
              point: ll.LatLng(raw.lat, raw.lon),
              width: 22,
              height: 22,
              child: const _LocationDot(),
            ),
            // Where you are along the route - only present once a track is
            // loaded, and can be a long way from the dot if you're off route.
            if (_displayedProjected != null)
              Marker(
                point: ll.LatLng(_displayedProjected!.lat, _displayedProjected!.lon),
                width: 40,
                height: 40,
                child: Transform.rotate(
                  angle: (heading ?? 0) * pi / 180,
                  child: const Icon(Icons.navigation, color: Colors.blue, size: 36),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
