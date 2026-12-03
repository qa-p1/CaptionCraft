import 'dart:math' as math;

import '../models/timeline_models.dart';

/// Where the subject is at one moment, as the centre of its box in
/// normalized source coordinates (0..1 across the full source frame).
class AutoReframeSample {
  const AutoReframeSample({
    required this.time,
    required this.centerX,
    required this.centerY,
    this.confidence = 1,
  });

  /// Clip-relative time.
  final Duration time;
  final double centerX;
  final double centerY;
  final double confidence;
}

/// Which way the reframed window can travel across the source.
enum AutoReframeAxis { none, horizontal, vertical }

/// The placement that makes a clip fill a canvas of another shape while
/// keeping a subject centred.
class AutoReframePlan {
  const AutoReframePlan({
    required this.scale,
    required this.axis,
    required this.offsetX,
    required this.offsetY,
    required this.keyframes,
  });

  /// Scale applied on top of a contained fit. At this scale the source just
  /// covers the canvas.
  final double scale;
  final AutoReframeAxis axis;

  /// Static offsets used when there is no movement to keyframe, in timeline
  /// design units (see [kTimelineDesignWidth]).
  final double offsetX;
  final double offsetY;

  /// Position keyframes for the travelling axis. Empty when the window holds
  /// still.
  final List<TimelineKeyframe> keyframes;

  bool get moves => keyframes.isNotEmpty;
}

/// Turns tracked subject positions into a fill scale and a smooth, sparse set
/// of position keyframes.
///
/// The model mirrors preview and export: a contained clip is scaled about its
/// centre and then offset by `offsetX * canvasWidth / 390` and
/// `offsetY * canvasHeight / 360`. A subject at normalized `cx` therefore sits
/// at the canvas centre when `offsetX = -(cx - 0.5) * scale * 390`, and the
/// frame never reveals the canvas edge while `|offsetX| <= (scale - 1) / 2 *
/// 390`.
class AutoReframePlanner {
  AutoReframePlanner._();

  /// Largest supported clip scale; matches the transform clamp.
  static const maximumScale = 4.0;

  /// Samples below this confidence are treated as lost and hold the last
  /// good position.
  static const minimumConfidence = 0.35;

  static AutoReframeAxis axisFor({
    required double sourceAspect,
    required double canvasAspect,
  }) {
    if (!_validAspect(sourceAspect) || !_validAspect(canvasAspect)) {
      return AutoReframeAxis.none;
    }
    final ratio = sourceAspect / canvasAspect;
    if ((ratio - 1).abs() < 0.01) return AutoReframeAxis.none;
    return ratio > 1 ? AutoReframeAxis.horizontal : AutoReframeAxis.vertical;
  }

  /// The scale, on top of a contained fit, at which the source covers the
  /// canvas.
  static double fillScale({
    required double sourceAspect,
    required double canvasAspect,
  }) {
    if (!_validAspect(sourceAspect) || !_validAspect(canvasAspect)) return 1;
    final ratio = sourceAspect / canvasAspect;
    final scale = ratio >= 1 ? ratio : 1 / ratio;
    return scale.clamp(1.0, maximumScale).toDouble();
  }

  /// The offset that centres a subject at normalized [center] on the
  /// travelling axis, clamped so the frame stays covered.
  static double offsetForCenter({
    required double center,
    required double scale,
    required AutoReframeAxis axis,
  }) {
    if (axis == AutoReframeAxis.none) return 0;
    final reference = axis == AutoReframeAxis.horizontal
        ? kTimelineDesignWidth
        : kTimelineDesignHeight;
    final limit = math.max(0.0, (scale - 1) / 2 * reference);
    final raw = -(center.clamp(0.0, 1.0) - 0.5) * scale * reference;
    return raw.clamp(-limit, limit).toDouble();
  }

  static AutoReframePlan plan({
    required double sourceAspect,
    required double canvasAspect,
    required Duration clipDuration,
    required List<AutoReframeSample> samples,
    bool flipX = false,
    bool flipY = false,
    Duration smoothingWindow = const Duration(milliseconds: 900),
    double deadZone = 0.03,
    double tolerance = 0.012,
  }) {
    final axis = axisFor(
      sourceAspect: sourceAspect,
      canvasAspect: canvasAspect,
    );
    final scale = fillScale(
      sourceAspect: sourceAspect,
      canvasAspect: canvasAspect,
    );
    if (axis == AutoReframeAxis.none || samples.isEmpty) {
      return AutoReframePlan(
        scale: scale,
        axis: axis,
        offsetX: 0,
        offsetY: 0,
        keyframes: const [],
      );
    }

    double centerOf(AutoReframeSample sample) {
      final horizontal = axis == AutoReframeAxis.horizontal;
      final value = horizontal ? sample.centerX : sample.centerY;
      final mirrored = horizontal ? flipX : flipY;
      return mirrored ? 1 - value : value;
    }

    final durationUs = math.max(0, clipDuration.inMicroseconds);
    final ordered = [...samples]
      ..sort((first, second) => first.time.compareTo(second.time));

    // Lost samples hold the last confident position instead of jumping.
    final times = <int>[];
    final targets = <double>[];
    double? held;
    for (final sample in ordered) {
      final time = sample.time.inMicroseconds.clamp(0, durationUs).toInt();
      if (sample.confidence >= minimumConfidence || held == null) {
        held = offsetForCenter(
          center: centerOf(sample),
          scale: scale,
          axis: axis,
        );
      }
      if (times.isNotEmpty && times.last == time) {
        targets[targets.length - 1] = held;
      } else {
        times.add(time);
        targets.add(held);
      }
    }

    final reference = axis == AutoReframeAxis.horizontal
        ? kTimelineDesignWidth
        : kTimelineDesignHeight;
    final smoothed = _movingAverage(times, targets, smoothingWindow);
    final steady = _applyDeadZone(smoothed, deadZone * reference);

    // A window that barely moves is better as a single static placement.
    final spread = steady.reduce(math.max) - steady.reduce(math.min);
    if (spread < tolerance * reference || durationUs == 0) {
      final mean = steady.reduce((a, b) => a + b) / steady.length;
      return AutoReframePlan(
        scale: scale,
        axis: axis,
        offsetX: axis == AutoReframeAxis.horizontal ? mean : 0,
        offsetY: axis == AutoReframeAxis.vertical ? mean : 0,
        keyframes: const [],
      );
    }

    // Hold the first and last positions across the untracked ends.
    final points = <(int, double)>[
      if (times.first > 0) (0, steady.first),
      for (var i = 0; i < times.length; i++) (times[i], steady[i]),
      if (times.last < durationUs) (durationUs, steady.last),
    ];
    final kept = _simplify(points, tolerance * reference);
    final property = axis == AutoReframeAxis.horizontal
        ? TimelineKeyframeProperty.positionX
        : TimelineKeyframeProperty.positionY;
    final keyframes = [
      for (final (time, value) in kept)
        TimelineKeyframe(
          time: Duration(microseconds: time),
          property: property,
          value: value,
        ),
    ];
    return AutoReframePlan(
      scale: scale,
      axis: axis,
      offsetX: axis == AutoReframeAxis.horizontal ? kept.first.$2 : 0,
      offsetY: axis == AutoReframeAxis.vertical ? kept.first.$2 : 0,
      keyframes: keyframes,
    );
  }

  /// A plan that holds a subject at one normalized point for the whole clip.
  static AutoReframePlan still({
    required double sourceAspect,
    required double canvasAspect,
    required double centerX,
    required double centerY,
    bool flipX = false,
    bool flipY = false,
  }) {
    final axis = axisFor(
      sourceAspect: sourceAspect,
      canvasAspect: canvasAspect,
    );
    final scale = fillScale(
      sourceAspect: sourceAspect,
      canvasAspect: canvasAspect,
    );
    final x = flipX ? 1 - centerX : centerX;
    final y = flipY ? 1 - centerY : centerY;
    return AutoReframePlan(
      scale: scale,
      axis: axis,
      offsetX: axis == AutoReframeAxis.horizontal
          ? offsetForCenter(center: x, scale: scale, axis: axis)
          : 0,
      offsetY: axis == AutoReframeAxis.vertical
          ? offsetForCenter(center: y, scale: scale, axis: axis)
          : 0,
      keyframes: const [],
    );
  }

  /// Applies [plan] to [clip]: a contained fit scaled to cover, no crop, and
  /// position keyframes replacing any earlier position or scale animation.
  static TimelineClip apply(TimelineClip clip, AutoReframePlan plan) {
    final kept = clip.keyframes.where(
      (frame) =>
          frame.property != TimelineKeyframeProperty.positionX &&
          frame.property != TimelineKeyframeProperty.positionY &&
          frame.property != TimelineKeyframeProperty.scale,
    );
    return clip.copyWith(
      fitMode: ClipFitMode.contain,
      crop: const ClipCropSettings(),
      transform: clip.transform.copyWith(
        scale: plan.scale,
        offsetX: plan.offsetX,
        offsetY: plan.offsetY,
      ),
      keyframes: [...kept, ...plan.keyframes]
        ..sort((first, second) => first.time.compareTo(second.time)),
    );
  }

  static bool _validAspect(double value) => value.isFinite && value > 0;

  /// Centred, time-based moving average, so uneven sampling does not skew
  /// the result.
  static List<double> _movingAverage(
    List<int> times,
    List<double> values,
    Duration window,
  ) {
    final half = window.inMicroseconds ~/ 2;
    if (half <= 0 || values.length < 3) return [...values];
    final result = <double>[];
    var start = 0;
    var end = 0;
    var sum = 0.0;
    for (var i = 0; i < values.length; i++) {
      while (end < values.length && times[end] <= times[i] + half) {
        sum += values[end];
        end++;
      }
      while (times[start] < times[i] - half) {
        sum -= values[start];
        start++;
      }
      result.add(sum / (end - start));
    }
    return result;
  }

  /// The camera only follows once the subject drifts more than [zone] from
  /// where it is pointed, which removes small wobble without lagging far.
  static List<double> _applyDeadZone(List<double> values, double zone) {
    if (values.isEmpty || zone <= 0) return [...values];
    var camera = values.first;
    return [
      for (final value in values)
        camera = value > camera + zone
            ? value - zone
            : value < camera - zone
            ? value + zone
            : camera,
    ];
  }

  /// Ramer–Douglas–Peucker reduction: keeps the fewest points whose linear
  /// interpolation stays within [epsilon] of the smoothed path.
  static List<(int, double)> _simplify(
    List<(int, double)> points,
    double epsilon,
  ) {
    if (points.length <= 2) return points;
    final keep = List<bool>.filled(points.length, false);
    keep[0] = true;
    keep[points.length - 1] = true;
    final stack = <(int, int)>[(0, points.length - 1)];
    while (stack.isNotEmpty) {
      final (first, last) = stack.removeLast();
      if (last - first < 2) continue;
      final (t0, v0) = points[first];
      final (t1, v1) = points[last];
      var worst = -1.0;
      var worstIndex = -1;
      for (var i = first + 1; i < last; i++) {
        final (t, v) = points[i];
        final expected = t1 == t0 ? v0 : v0 + (v1 - v0) * (t - t0) / (t1 - t0);
        final error = (v - expected).abs();
        if (error > worst) {
          worst = error;
          worstIndex = i;
        }
      }
      if (worst > epsilon) {
        keep[worstIndex] = true;
        stack
          ..add((first, worstIndex))
          ..add((worstIndex, last));
      }
    }
    return [
      for (var i = 0; i < points.length; i++)
        if (keep[i]) points[i],
    ];
  }
}
