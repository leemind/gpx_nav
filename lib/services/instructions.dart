import '../models/nav_state.dart';
import '../models/track.dart';
import '../models/track_point.dart';

/// Generates a simple turn cue by comparing the bearing of the current
/// track segment to the bearing of a segment a bit further ahead. No road
/// graph involved - purely geometric, so it works on any loaded GPX.
class InstructionGenerator {
  /// How far ahead (in points) to look when checking for a direction change.
  /// Bump this if your simplified track still has closely-spaced points.
  static const int _lookaheadPoints = 3;

  static Instruction generate(Track track, int segmentIndex, double distanceAlongTrackMeters) {
    final points = track.points;
    final aheadIndex = (segmentIndex + 1 + _lookaheadPoints).clamp(0, points.length - 1);

    if (segmentIndex + 1 >= points.length - 1) {
      final distToEnd = track.totalDistanceMeters - distanceAlongTrackMeters;
      return Instruction(TurnCue.arriving, distToEnd);
    }

    final currentBearing = bearingBetween(points[segmentIndex], points[segmentIndex + 1]);
    final nextBearing = bearingBetween(points[segmentIndex + 1], points[aheadIndex]);

    var delta = nextBearing - currentBearing;
    delta = ((delta + 180) % 360) - 180; // normalize to -180..180

    final distanceToTurn =
        track.cumulativeDistanceMeters[segmentIndex + 1] - distanceAlongTrackMeters;

    final TurnCue cue;
    if (delta.abs() < 15) {
      cue = TurnCue.straight;
    } else if (delta > 15 && delta <= 45) {
      cue = TurnCue.bearRight;
    } else if (delta > 45) {
      cue = TurnCue.turnRight;
    } else if (delta < -15 && delta >= -45) {
      cue = TurnCue.bearLeft;
    } else {
      cue = TurnCue.turnLeft;
    }

    return Instruction(cue, distanceToTurn < 0 ? 0 : distanceToTurn);
  }
}
