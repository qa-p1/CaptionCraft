import 'package:caption_craft/core/utils/ffmpeg_operation.dart';
import 'package:caption_craft/core/utils/mask_tracking_service.dart';
import 'package:caption_craft/features/editor/models/editor_effect_models.dart';
import 'package:caption_craft/features/editor/widgets/effect_stack_editor_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const initial = EditorEffectMask();
  final result = MaskTrackingResult(
    keyframes: [
      EditorMaskTrackingKeyframe(
        time: const Duration(seconds: 1),
        x: 0.3,
        y: 0.4,
        width: 0.5,
        height: 0.5,
      ),
    ],
    averageConfidence: 0.9,
  );

  EditorEffectMask? merge(
    EditorEffectMask? current, {
    EditorEffectMask started = initial,
  }) => mergeTrackedMaskResult(
    initialMask: started,
    currentMask: current,
    result: result,
    timelineOffset: const Duration(seconds: 1),
    clipId: 'clip',
  );

  test('tracking completion preserves current feather and inversion', () {
    final current = initial.copyWith(feather: 0.8, inverted: true);
    final merged = merge(current)!;
    expect(merged.feather, 0.8);
    expect(merged.inverted, isTrue);
    expect(merged.trackingEnabled, isTrue);
    expect(merged.trackingTargetId, 'clip');
    expect(merged.trackingKeyframes, result.keyframes);
  });

  test('tracking result cannot restore deleted, moved, or cleared masks', () {
    expect(merge(null), isNull);
    expect(merge(initial.copyWith(x: 0.4)), isNull);
    expect(
      merge(initial.copyWith(shape: EditorEffectMaskShape.ellipse)),
      isNull,
    );
    final tracked = initial.copyWith(
      trackingEnabled: true,
      trackingTargetId: 'clip',
      trackingKeyframes: result.keyframes,
    );
    expect(
      merge(
        tracked.copyWith(
          trackingEnabled: false,
          clearTrackingTargetId: true,
          clearTrackingKeyframes: true,
        ),
        started: tracked,
      ),
      isNull,
    );
  });

  test('cancelled tracker does not begin native source probing', () async {
    final operation = FFmpegOperation();
    await operation.cancel();
    await expectLater(
      MaskTrackingService.trackForward(
        sourcePath: 'unavailable.mp4',
        sourceStartTime: Duration.zero,
        sourceDuration: const Duration(seconds: 1),
        timelineOffset: Duration.zero,
        timelineDuration: const Duration(seconds: 1),
        playbackRate: 1,
        reversed: false,
        initialMask: initial,
        operation: operation,
      ),
      throwsA(isA<FFmpegOperationCancelled>()),
    );
  });
}
