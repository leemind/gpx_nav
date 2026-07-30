import 'package:flutter/material.dart';

import '../models/waypoint.dart';

/// Distance and time to the active waypoint, with a manual "next" button for
/// when you pass one wide enough that its arrival radius never fires.
class WaypointBanner extends StatelessWidget {
  final WaypointProgress progress;
  final VoidCallback onSkip;

  const WaypointBanner({
    super.key,
    required this.progress,
    required this.onSkip,
  });

  String get _dtwLabel {
    final d = progress.distanceMeters;
    if (d < 1000) return '${d.round()} m';
    return '${(d / 1000).toStringAsFixed(1)} km';
  }

  String get _ttwLabel {
    final t = progress.timeToGo;
    if (t == null) return '--';
    if (t.inMinutes < 1) return '<1 min';
    if (t.inHours < 1) return '${t.inMinutes} min';
    return '${t.inHours} h ${t.inMinutes % 60} min';
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 4,
      borderRadius: BorderRadius.circular(12),
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          children: [
            const Icon(Icons.place, size: 32, color: Colors.black87),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    progress.waypoint.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      _Stat(label: 'DTW', value: _dtwLabel),
                      const SizedBox(width: 16),
                      _Stat(label: 'TTW', value: _ttwLabel),
                      const SizedBox(width: 16),
                      Text(
                        '${progress.index + 1}/${progress.total}',
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.black38,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: onSkip,
              icon: const Icon(Icons.skip_next),
              tooltip: 'Skip to next waypoint',
              color: Colors.black87,
            ),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;

  const _Stat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: Colors.black38,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          value,
          style: const TextStyle(fontSize: 13, color: Colors.black54),
        ),
      ],
    );
  }
}
