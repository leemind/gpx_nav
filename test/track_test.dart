import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_nav/models/track.dart';
import 'package:gpx_nav/models/track_point.dart';
import 'package:gpx_nav/services/instructions.dart';

void main() {
  group('haversineMeters', () {
    test('distance between identical points is zero', () {
      const p = TrackPoint(51.5, -0.1);
      expect(haversineMeters(p, p), 0);
    });

    test('roughly correct for a known short distance', () {
      // ~111m per 0.001 deg latitude near the equator/mid-latitudes.
      const p1 = TrackPoint(51.5, -0.1);
      const p2 = TrackPoint(51.501, -0.1);
      expect(haversineMeters(p1, p2), closeTo(111, 5));
    });
  });

  group('Track.nearestPointOn', () {
    test('finds a point exactly on a straight segment', () {
      final track = Track.fromPoints([
        const TrackPoint(51.500, -0.100),
        const TrackPoint(51.510, -0.100),
      ]);
      final result = track.nearestPointOn(const TrackPoint(51.505, -0.100));
      expect(result.distanceOffTrackMeters, closeTo(0, 1));
      expect(result.segmentIndex, 0);
    });

    test('flags a point off the track', () {
      final track = Track.fromPoints([
        const TrackPoint(51.500, -0.100),
        const TrackPoint(51.510, -0.100),
      ]);
      // ~0.001 deg lon offset at this latitude is roughly 70m.
      final result = track.nearestPointOn(const TrackPoint(51.505, -0.101));
      expect(result.distanceOffTrackMeters, greaterThan(30));
    });
  });

  group('InstructionGenerator', () {
    test('detects a straight segment', () {
      final track = Track.fromPoints([
        const TrackPoint(51.500, -0.100),
        const TrackPoint(51.505, -0.100),
        const TrackPoint(51.510, -0.100),
      ]);
      final instruction = InstructionGenerator.generate(track, 0, 0);
      expect(instruction.cue.toString(), contains('straight'));
    });

    test('detects a right turn', () {
      final track = Track.fromPoints([
        const TrackPoint(51.500, -0.110),
        const TrackPoint(51.500, -0.100), // heading east
        const TrackPoint(51.495, -0.100), // heading south = right turn
      ]);
      final instruction = InstructionGenerator.generate(track, 0, 0);
      expect(instruction.cue.toString(), contains('urnRight'));
    });
  });
}
