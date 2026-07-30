import 'package:flutter/material.dart';

/// Top-right speed limit display: grey border while you're at or under the
/// limit (or the limit's unknown), red border once you're over it.
class SpeedLimitBadge extends StatelessWidget {
  final double? limitMph;
  final double? currentSpeedMph;

  const SpeedLimitBadge({
    super.key,
    required this.limitMph,
    required this.currentSpeedMph,
  });

  @override
  Widget build(BuildContext context) {
    final limit = limitMph;
    final speed = currentSpeedMph;
    final overLimit = limit != null && speed != null && speed > limit;

    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(
          color: overLimit ? Colors.red.shade700 : Colors.grey.shade500,
          width: 4,
        ),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 1)),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        limit == null ? '–' : limit.round().toString(),
        style: TextStyle(
          fontSize: limit == null ? 22 : 18,
          fontWeight: FontWeight.w800,
          color: Colors.black87,
        ),
      ),
    );
  }
}
