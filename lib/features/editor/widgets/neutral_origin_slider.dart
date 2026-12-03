import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// A slider track that fills from a neutral value (0 for exposure, 1x for
/// contrast) to the thumb, with a tick at the neutral point. A plain slider
/// fills from the left, so an untouched "Highlights 0%" looks half applied.
class NeutralOriginTrackShape extends SliderTrackShape
    with BaseSliderTrackShape {
  const NeutralOriginTrackShape({required this.origin});

  /// Where the neutral value sits along the track, from 0 to 1.
  final double origin;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
  }) {
    final track = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final canvas = context.canvas;
    final radius = Radius.circular(track.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(track, radius),
      Paint()..color = sliderTheme.inactiveTrackColor ?? kBorder,
    );
    final fraction = textDirection == TextDirection.rtl ? 1 - origin : origin;
    final originX = track.left + track.width * fraction.clamp(0.0, 1.0);
    final left = math.min(originX, thumbCenter.dx);
    final right = math.max(originX, thumbCenter.dx);
    if (right - left > 0.5) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(left, track.top - 1, right, track.bottom + 1),
          radius,
        ),
        Paint()..color = sliderTheme.activeTrackColor ?? kAccent,
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(originX, track.center.dy),
          width: 2,
          height: track.height + 8,
        ),
        const Radius.circular(1),
      ),
      Paint()..color = kTextTertiary,
    );
  }
}

/// [SliderThemeData] for a slider whose neutral value is [neutral].
SliderThemeData neutralOriginSliderTheme(
  BuildContext context, {
  required double neutral,
  required double minimum,
  required double maximum,
}) {
  final span = maximum - minimum;
  final origin = span <= 0 ? 0.0 : (neutral - minimum) / span;
  return SliderTheme.of(context).copyWith(
    trackShape: NeutralOriginTrackShape(origin: origin),
    tickMarkShape: SliderTickMarkShape.noTickMark,
    activeTrackColor: kAccent,
    inactiveTrackColor: kBorder,
  );
}
