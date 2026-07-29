import 'track_point.dart';

enum TurnCue { straight, bearLeft, bearRight, turnLeft, turnRight, arriving }

class Instruction {
  final TurnCue cue;
  final double distanceMeters; // distance to the point the cue applies at
  const Instruction(this.cue, this.distanceMeters);

  String get label => switch (cue) {
        TurnCue.straight => 'Continue straight',
        TurnCue.bearLeft => 'Bear left',
        TurnCue.bearRight => 'Bear right',
        TurnCue.turnLeft => 'Turn left',
        TurnCue.turnRight => 'Turn right',
        TurnCue.arriving => 'Approaching end of route',
      };
}

/// Everything the UI needs to redraw after a new GPS/compass fix.
class NavState {
  final TrackPoint rawPosition;
  final TrackPoint projectedPosition;
  final int segmentIndex;
  final double distanceOffTrackMeters;
  final double distanceAlongTrackMeters;
  final double distanceRemainingMeters;
  final double? headingDegrees; // compass heading, null if unavailable
  final Instruction instruction;
  final bool isOffRoute;

  const NavState({
    required this.rawPosition,
    required this.projectedPosition,
    required this.segmentIndex,
    required this.distanceOffTrackMeters,
    required this.distanceAlongTrackMeters,
    required this.distanceRemainingMeters,
    required this.headingDegrees,
    required this.instruction,
    required this.isOffRoute,
  });
}
