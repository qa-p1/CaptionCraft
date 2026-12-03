import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/services/auto_reframe_planner.dart';
import 'package:flutter_test/flutter_test.dart';

const _landscape = 16 / 9;
const _portrait = 9 / 16;

List<AutoReframeSample> _samples(
  List<double> centers, {
  Duration step = const Duration(milliseconds: 200),
  double confidence = 1,
}) => [
  for (var i = 0; i < centers.length; i++)
    AutoReframeSample(
      time: step * i,
      centerX: centers[i],
      centerY: 0.5,
      confidence: confidence,
    ),
];

void main() {
  group('fill scale and axis', () {
    test('landscape into portrait pans horizontally at 16:9 / 9:16', () {
      expect(
        AutoReframePlanner.axisFor(
          sourceAspect: _landscape,
          canvasAspect: _portrait,
        ),
        AutoReframeAxis.horizontal,
      );
      expect(
        AutoReframePlanner.fillScale(
          sourceAspect: _landscape,
          canvasAspect: _portrait,
        ),
        closeTo((16 / 9) / (9 / 16), 1e-9),
      );
    });

    test('portrait into landscape pans vertically', () {
      expect(
        AutoReframePlanner.axisFor(
          sourceAspect: _portrait,
          canvasAspect: _landscape,
        ),
        AutoReframeAxis.vertical,
      );
    });

    test('matching shapes need no reframe and scale 1', () {
      expect(
        AutoReframePlanner.axisFor(sourceAspect: 1, canvasAspect: 1),
        AutoReframeAxis.none,
      );
      expect(AutoReframePlanner.fillScale(sourceAspect: 1, canvasAspect: 1), 1);
    });

    test('scale never exceeds the transform limit', () {
      expect(
        AutoReframePlanner.fillScale(sourceAspect: 8, canvasAspect: 0.5),
        AutoReframePlanner.maximumScale,
      );
    });
  });

  group('offsetForCenter', () {
    const scale = 2.0;
    const axis = AutoReframeAxis.horizontal;

    test('a centred subject needs no offset', () {
      expect(
        AutoReframePlanner.offsetForCenter(
          center: 0.5,
          scale: scale,
          axis: axis,
        ),
        0,
      );
    });

    test('a subject right of centre moves the frame left', () {
      final offset = AutoReframePlanner.offsetForCenter(
        center: 0.6,
        scale: scale,
        axis: axis,
      );
      expect(offset, closeTo(-0.1 * scale * kTimelineDesignWidth, 1e-9));
    });

    test('offsets stop where the frame edge would show', () {
      final limit = (scale - 1) / 2 * kTimelineDesignWidth;
      expect(
        AutoReframePlanner.offsetForCenter(center: 1, scale: scale, axis: axis),
        -limit,
      );
      expect(
        AutoReframePlanner.offsetForCenter(center: 0, scale: scale, axis: axis),
        limit,
      );
    });

    test('vertical offsets use the design height', () {
      expect(
        AutoReframePlanner.offsetForCenter(
          center: 0.6,
          scale: scale,
          axis: AutoReframeAxis.vertical,
        ),
        closeTo(-0.1 * scale * kTimelineDesignHeight, 1e-9),
      );
    });
  });

  group('plan', () {
    test('a still subject becomes one static placement', () {
      final plan = AutoReframePlanner.plan(
        sourceAspect: _landscape,
        canvasAspect: _portrait,
        clipDuration: const Duration(seconds: 4),
        samples: _samples(List.filled(20, 0.62)),
      );
      expect(plan.moves, isFalse);
      expect(
        plan.offsetX,
        closeTo(
          AutoReframePlanner.offsetForCenter(
            center: 0.62,
            scale: plan.scale,
            axis: AutoReframeAxis.horizontal,
          ),
          1e-9,
        ),
      );
      expect(plan.offsetY, 0);
    });

    test('small wobble is absorbed by the dead zone', () {
      final wobble = [
        for (var i = 0; i < 30; i++) 0.5 + (i.isEven ? 0.006 : -0.006),
      ];
      final plan = AutoReframePlanner.plan(
        sourceAspect: _landscape,
        canvasAspect: _portrait,
        clipDuration: const Duration(seconds: 6),
        samples: _samples(wobble),
      );
      expect(plan.moves, isFalse);
    });

    test('a walking subject gives few keyframes spanning the clip', () {
      final walk = [for (var i = 0; i <= 40; i++) 0.3 + 0.4 * i / 40];
      final plan = AutoReframePlanner.plan(
        sourceAspect: _landscape,
        canvasAspect: _portrait,
        clipDuration: const Duration(seconds: 8),
        samples: _samples(walk),
      );
      expect(plan.moves, isTrue);
      expect(plan.keyframes.length, lessThan(12));
      expect(plan.keyframes.first.time, Duration.zero);
      expect(plan.keyframes.last.time, const Duration(seconds: 8));
      expect(
        plan.keyframes.every(
          (frame) => frame.property == TimelineKeyframeProperty.positionX,
        ),
        isTrue,
      );
      // Walking right means the frame travels left.
      expect(plan.keyframes.last.value, lessThan(plan.keyframes.first.value));
      final limit = (plan.scale - 1) / 2 * kTimelineDesignWidth;
      for (final frame in plan.keyframes) {
        expect(frame.value.abs(), lessThanOrEqualTo(limit + 1e-9));
      }
    });

    test('lost samples hold the last confident position', () {
      final samples = [
        ..._samples(List.filled(10, 0.5)),
        for (var i = 10; i < 20; i++)
          AutoReframeSample(
            time: const Duration(milliseconds: 200) * i,
            centerX: 0.95,
            centerY: 0.5,
            confidence: 0.1,
          ),
      ];
      final plan = AutoReframePlanner.plan(
        sourceAspect: _landscape,
        canvasAspect: _portrait,
        clipDuration: const Duration(seconds: 4),
        samples: samples,
      );
      expect(plan.moves, isFalse);
      expect(plan.offsetX, closeTo(0, 1e-9));
    });

    test('a mirrored clip tracks the mirrored position', () {
      final plain = AutoReframePlanner.plan(
        sourceAspect: _landscape,
        canvasAspect: _portrait,
        clipDuration: const Duration(seconds: 2),
        samples: _samples(List.filled(10, 0.7)),
      );
      final mirrored = AutoReframePlanner.plan(
        sourceAspect: _landscape,
        canvasAspect: _portrait,
        clipDuration: const Duration(seconds: 2),
        samples: _samples(List.filled(10, 0.7)),
        flipX: true,
      );
      expect(mirrored.offsetX, closeTo(-plain.offsetX, 1e-9));
    });

    test('matching shapes leave the clip centred', () {
      final plan = AutoReframePlanner.plan(
        sourceAspect: 1,
        canvasAspect: 1,
        clipDuration: const Duration(seconds: 2),
        samples: _samples([0.2, 0.8]),
      );
      expect(plan.axis, AutoReframeAxis.none);
      expect(plan.scale, 1);
      expect(plan.moves, isFalse);
    });
  });

  test('apply replaces crop, fit and position animation only', () {
    final clip = TimelineClip(
      id: 'clip',
      trackId: 'track',
      type: TimelineTrackType.video,
      label: 'Clip',
      startTime: Duration.zero,
      endTime: const Duration(seconds: 4),
      fitMode: ClipFitMode.cover,
      crop: const ClipCropSettings(left: 0.2),
      keyframes: [
        TimelineKeyframe(
          time: Duration.zero,
          property: TimelineKeyframeProperty.positionX,
          value: 40,
        ),
        TimelineKeyframe(
          time: Duration.zero,
          property: TimelineKeyframeProperty.opacity,
          value: 0.5,
        ),
      ],
    );
    final plan = AutoReframePlanner.still(
      sourceAspect: _landscape,
      canvasAspect: _portrait,
      centerX: 0.4,
      centerY: 0.5,
    );
    final result = AutoReframePlanner.apply(clip, plan);
    expect(result.fitMode, ClipFitMode.contain);
    expect(result.crop.isIdentity, isTrue);
    expect(result.transform.scale, closeTo(plan.scale, 1e-9));
    expect(result.transform.offsetX, closeTo(plan.offsetX, 1e-9));
    expect(result.keyframes.map((frame) => frame.property), [
      TimelineKeyframeProperty.opacity,
    ]);
  });
}
