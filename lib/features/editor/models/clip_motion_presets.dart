import 'timeline_models.dart';

/// Motion recipes use ordinary keyframes, keeping preview, graph editing,
/// persistence and export on the same interpolation path.
enum ClipMotionPreset {
  gentlePush('Gentle push'),
  pullBack('Pull back'),
  float('Float'),
  punch('Punch'),
  rock('Rock'),
  sweep('Pan sweep');

  const ClipMotionPreset(this.label);
  final String label;

  /// The one property this recipe keyframes.
  TimelineKeyframeProperty get property => switch (this) {
    gentlePush || pullBack || punch => TimelineKeyframeProperty.scale,
    float => TimelineKeyframeProperty.positionY,
    rock => TimelineKeyframeProperty.rotation,
    sweep => TimelineKeyframeProperty.positionX,
  };

  /// The recipe [clip]'s keyframes still match exactly, if any. Editing a
  /// recipe's keyframes by hand makes it a custom motion again.
  static ClipMotionPreset? appliedTo(TimelineClip clip) {
    if (clip.keyframes.isEmpty) return null;
    for (final preset in values) {
      final current = [
        for (final frame in clip.keyframes)
          if (frame.property == preset.property) frame,
      ];
      if (current.isEmpty) continue;
      final expected = [
        for (final frame in preset.apply(clip).keyframes)
          if (frame.property == preset.property) frame,
      ];
      if (expected.length != current.length) continue;
      var same = true;
      for (var i = 0; i < expected.length && same; i++) {
        same =
            expected[i].time == current[i].time &&
            (expected[i].value - current[i].value).abs() < 1e-6;
      }
      if (same) return preset;
    }
    return null;
  }

  TimelineClip apply(TimelineClip clip) {
    if (!clip.supportsTransformKeyframes || clip.duration.inMicroseconds <= 0) {
      return clip;
    }
    final base = switch (property) {
      TimelineKeyframeProperty.scale => clip.transform.scale,
      TimelineKeyframeProperty.positionY => clip.transform.offsetY,
      TimelineKeyframeProperty.rotation => clip.transform.rotation,
      _ => clip.transform.offsetX,
    };
    final samples = switch (this) {
      gentlePush => [(0.0, base), (1.0, base * 1.15)],
      pullBack => [(0.0, base * 1.15), (1.0, base)],
      float => [(0.0, base), (0.25, base - 24), (0.75, base + 24), (1.0, base)],
      punch => [
        (0.0, base * 0.8),
        (0.16, base * 1.12),
        (0.3, base * 0.97),
        (0.42, base),
        (1.0, base),
      ],
      rock => [
        (0.0, base),
        (0.25, base - 0.07),
        (0.75, base + 0.07),
        (1.0, base),
      ],
      sweep => [(0.0, base - 64), (1.0, base + 64)],
    };
    // Very short clips can quantize two samples to the same timestamp.
    final frames = <int, TimelineKeyframe>{};
    for (final sample in samples) {
      final time = (clip.duration.inMicroseconds * sample.$1).round();
      frames[time] = TimelineKeyframe(
        time: Duration(microseconds: time),
        property: property,
        value: property == TimelineKeyframeProperty.scale
            ? sample.$2.clamp(0.2, 4.0)
            : sample.$2,
        interpolation: TimelineKeyframeInterpolation.easeInOut,
        curve: TimelineBezierCurve.easeInOut,
      );
    }
    return clip.copyWith(
      keyframes: [
        ...clip.keyframes.where((frame) => frame.property != property),
        ...frames.values,
      ]..sort((a, b) => a.time.compareTo(b.time)),
    );
  }
}
