// Prints the waypoints a GPX file yields, and how they sit relative to the
// route. Run with: dart run tool/check_waypoints.dart <file.gpx> [more.gpx]
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:gpx_nav/services/gpx_loader.dart';

void main(List<String> args) {
  for (final path in args) {
    final track = GpxLoader.parse(File(path).readAsStringSync());
    print('\n${path.split('/').last}');
    print('  points=${track.points.length} '
        'total=${(track.totalDistanceMeters / 1000).toStringAsFixed(1)}km '
        'waypoints=${track.waypoints.length}');
    for (final w in track.waypoints) {
      final n = track.nearestPointOn(w.position);
      print('    along=${(w.distanceAlongTrackMeters / 1000).toStringAsFixed(1).padLeft(6)}km '
          'off=${n.distanceOffTrackMeters.round().toString().padLeft(6)}m '
          'r=${w.arrivalRadiusMeters.round()}m  ${w.name}');
    }
  }
}
