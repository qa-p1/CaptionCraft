import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../models/timeline_models.dart';
import '../services/timeline_speed_ramp.dart';
import 'resizable_editor_sheet.dart';

/// Pick a speed curve for a clip. Pops the chosen [SpeedRampPreset].
class SpeedRampSheet extends StatefulWidget {
  const SpeedRampSheet({super.key, required this.clip});

  final TimelineClip clip;

  @override
  State<SpeedRampSheet> createState() => _SpeedRampSheetState();
}

class _SpeedRampSheetState extends State<SpeedRampSheet> {
  SpeedRampPreset _selected = SpeedRampPreset.montage;

  @override
  Widget build(BuildContext context) {
    final clip = widget.clip;
    final after = TimelineSpeedRamp.previewDuration(clip, _selected);
    return ResizableEditorSheet(
      title: 'Speed ramp',
      subtitle: clip.label,
      icon: Icons.speed_rounded,
      initialHeightFactor: 0.62,
      minHeightFactor: 0.45,
      maxHeightFactor: 0.9,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Cuts the clip into speed steps that follow the curve. Linked '
            'audio ramps with it and the pieces stay grouped. Undo restores '
            'the original.',
            style: TextStyle(color: kTextSecondary, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 520 ? 3 : 2;
              const spacing = 10.0;
              final width =
                  (constraints.maxWidth - spacing * (columns - 1)) / columns;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (final preset in SpeedRampPreset.values)
                    SizedBox(
                      width: width,
                      child: _RampCard(
                        preset: preset,
                        selected: preset == _selected,
                        onTap: () => setState(() => _selected = preset),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Text(
            after == null
                ? 'This clip is too short for a speed ramp.'
                : '${_seconds(clip.duration)} → ${_seconds(after)}',
            key: const ValueKey('speed_ramp_summary'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: after == null ? kWarning : kTextPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const ValueKey('speed_ramp_apply'),
            onPressed: after == null
                ? null
                : () => Navigator.of(context).pop(_selected),
            icon: const Icon(Icons.speed_rounded, size: 18),
            label: Text('Apply ${_selected.label}'),
          ),
        ],
      ),
    );
  }

  static String _seconds(Duration value) =>
      '${(value.inMilliseconds / 1000).toStringAsFixed(1)}s';
}

class _RampCard extends StatelessWidget {
  const _RampCard({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final SpeedRampPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      label: '${preset.label} speed ramp. ${preset.description}',
      child: Material(
        color: selected ? kAccent.withValues(alpha: 0.12) : kSurfaceElevated,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: ValueKey('speed_ramp_${preset.name}'),
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? kAccent : kBorder,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 46,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _RampCurvePainter(
                      preset,
                      color: selected ? kAccent : kTextSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  preset.label,
                  style: const TextStyle(
                    color: kTextPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  preset.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: kTextSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Speed over the clip on a log scale, with the 1x line for reference.
class _RampCurvePainter extends CustomPainter {
  _RampCurvePainter(this.preset, {required this.color});

  final SpeedRampPreset preset;
  final Color color;

  static const _minLog = -2.0; // 0.25x
  static const _maxLog = 2.0; // 4x

  double _y(double speed, double height) {
    final log = (speed <= 0 ? _minLog : _log2(speed)).clamp(_minLog, _maxLog);
    return height * (1 - (log - _minLog) / (_maxLog - _minLog));
  }

  static double _log2(double value) => math.log(value) / math.ln2;

  @override
  void paint(Canvas canvas, Size size) {
    final baseline = _y(1, size.height);
    final guide = Paint()
      ..color = kBorder
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, baseline), Offset(size.width, baseline), guide);

    final path = Path();
    const steps = 48;
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final point = Offset(
        t * size.width,
        _y(preset.multiplierAt(t), size.height),
      );
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RampCurvePainter old) =>
      old.preset != preset || old.color != color;
}
