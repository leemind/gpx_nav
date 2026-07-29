import 'package:flutter/material.dart';

import '../models/nav_state.dart';

class InstructionBanner extends StatelessWidget {
  final Instruction instruction;
  final bool isOffRoute;

  const InstructionBanner({
    super.key,
    required this.instruction,
    required this.isOffRoute,
  });

  IconData get _icon => switch (instruction.cue) {
        TurnCue.straight => Icons.arrow_upward,
        TurnCue.bearLeft => Icons.turn_slight_left,
        TurnCue.bearRight => Icons.turn_slight_right,
        TurnCue.turnLeft => Icons.turn_left,
        TurnCue.turnRight => Icons.turn_right,
        TurnCue.arriving => Icons.flag,
      };

  String get _distanceLabel {
    final d = instruction.distanceMeters;
    if (d < 1000) return '${d.round()} m';
    return '${(d / 1000).toStringAsFixed(1)} km';
  }

  @override
  Widget build(BuildContext context) {
    final color = isOffRoute ? Colors.red.shade700 : Colors.black87;

    return Material(
      elevation: 4,
      borderRadius: BorderRadius.circular(12),
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_icon, size: 32, color: color),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isOffRoute ? 'Off route' : instruction.label,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
                if (!isOffRoute)
                  Text(
                    _distanceLabel,
                    style: const TextStyle(fontSize: 13, color: Colors.black54),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
