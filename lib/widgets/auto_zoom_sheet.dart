import 'package:flutter/material.dart';

import '../models/auto_zoom_settings.dart';

/// Bottom sheet for tuning auto-zoom while you're out with it. Changes are
/// applied as the sliders move, so you can watch the map respond.
Future<void> showAutoZoomSheet(
  BuildContext context, {
  required AutoZoomSettings settings,
  required ValueChanged<AutoZoomSettings> onChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => _AutoZoomSheet(settings: settings, onChanged: onChanged),
  );
}

class _AutoZoomSheet extends StatefulWidget {
  final AutoZoomSettings settings;
  final ValueChanged<AutoZoomSettings> onChanged;

  const _AutoZoomSheet({required this.settings, required this.onChanged});

  @override
  State<_AutoZoomSheet> createState() => _AutoZoomSheetState();
}

class _AutoZoomSheetState extends State<_AutoZoomSheet> {
  late AutoZoomSettings _settings = widget.settings;

  void _update(AutoZoomSettings next) {
    setState(() => _settings = next);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _settings.enabled;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Auto-zoom',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                ),
                Switch(
                  value: enabled,
                  onChanged: (v) => _update(_settings.copyWith(enabled: v)),
                ),
              ],
            ),
            const Text(
              'Zooms in as you slow down and out as you speed up.',
              style: TextStyle(fontSize: 13, color: Colors.black54),
            ),
            const SizedBox(height: 8),
            _SliderRow(
              label: 'Zoom in (stopped)',
              value: _settings.zoomedInLevel,
              min: kMinZoom,
              max: kMaxZoom,
              divisions: ((kMaxZoom - kMinZoom) * 2).round(),
              display: 'z${_settings.zoomedInLevel.toStringAsFixed(1)}',
              enabled: enabled,
              onChanged: (v) => _update(_settings.copyWith(zoomedInLevel: v)),
            ),
            _SliderRow(
              label: 'Zoom out (at speed)',
              value: _settings.zoomedOutLevel,
              min: kMinZoom,
              max: kMaxZoom,
              divisions: ((kMaxZoom - kMinZoom) * 2).round(),
              display: 'z${_settings.zoomedOutLevel.toStringAsFixed(1)}',
              enabled: enabled,
              onChanged: (v) => _update(_settings.copyWith(zoomedOutLevel: v)),
            ),
            _SliderRow(
              label: 'Full zoom out at',
              value: _settings.fullZoomOutSpeedKmh,
              min: 10,
              max: 160,
              divisions: 30,
              display: '${_settings.fullZoomOutSpeedKmh.round()} km/h',
              enabled: enabled,
              onChanged: (v) =>
                  _update(_settings.copyWith(fullZoomOutSpeedKmh: v)),
            ),
          ],
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  final String label;
  final String display;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final bool enabled;
  final ValueChanged<double> onChanged;

  const _SliderRow({
    required this.label,
    required this.display,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  color: enabled ? Colors.black87 : Colors.black38,
                ),
              ),
            ),
            Text(
              display,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: enabled ? Colors.black87 : Colors.black38,
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: enabled ? onChanged : null,
        ),
      ],
    );
  }
}
