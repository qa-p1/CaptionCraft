import 'package:caption_craft/core/utils/effect_animation_plan.dart';
import 'package:caption_craft/core/utils/timeline_export_service.dart';
import 'package:caption_craft/features/editor/models/editor_effect_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('extending constant tail cannot change authored pulse commands', () {
    final effect = EditorEffect(
      type: EditorEffectType.gaussianBlur,
      keyframes: [_key(0, 2), _key(200, 32), _key(400, 2)],
    );
    String graph(Duration duration) =>
        TimelineExportService.buildEditorEffectGraphPlanForTesting(
          effect,
          animationDuration: duration,
        ).filterGraph;
    expect(
      graph(const Duration(seconds: 600)),
      graph(const Duration(seconds: 1)),
    );
  });

  test('Hold steps and global-scope offsets retain actual key boundaries', () {
    final effect = EditorEffect(
      type: EditorEffectType.gaussianBlur,
      keyframes: [
        _key(500, 2, EditorEffectInterpolation.hold),
        _key(700, 32, EditorEffectInterpolation.hold),
        _key(900, 2),
      ],
    );
    final times = effectAnimationTimes(
      effect: effect,
      duration: const Duration(seconds: 600),
      parameterTimeOffset: const Duration(milliseconds: 500),
      framesPerSecond: 30,
    );
    expect(
      times,
      containsAll([
        const Duration(microseconds: 199999),
        const Duration(milliseconds: 200),
        const Duration(microseconds: 399999),
        const Duration(milliseconds: 400),
      ]),
    );
    final graph = TimelineExportService.buildEditorEffectGraphPlanForTesting(
      effect,
      animationDuration: const Duration(seconds: 600),
      parameterTimeOffset: const Duration(milliseconds: 500),
      filterTimeOffset: const Duration(seconds: 100),
    ).filterGraph;
    expect(graph, contains('100.200000'));
    expect(graph, contains('100.400000'));
  });

  test(
    'dense automation plans scale with authored keys and preserve values',
    () {
      final effect = EditorEffect(
        type: EditorEffectType.gaussianBlur,
        keyframes: [
          for (var index = 0; index < 2500; index++)
            _key(index * 10, index.isEven ? 2 : 32),
        ],
      );
      final plan = TimelineExportService.buildEditorEffectGraphPlanForTesting(
        effect,
        animationDuration: const Duration(seconds: 600),
        framesPerSecond: 30,
      );
      expect(plan.filterGraph, contains('sendcmd'));
      expect(plan.filterGraph.length, lessThan(3 * 1024 * 1024));
      for (final index in [0, 127, 1249, 2499]) {
        expect(
          effect.parameterAt('radius', Duration(milliseconds: index * 10)),
          index.isEven ? 2 : 32,
        );
      }
      expect(effect.parameterAt('radius', const Duration(seconds: 500)), 32);
    },
  );
}

EditorEffectParameterKeyframe _key(
  int milliseconds,
  double value, [
  EditorEffectInterpolation interpolation = EditorEffectInterpolation.linear,
]) => EditorEffectParameterKeyframe(
  parameter: 'radius',
  time: Duration(milliseconds: milliseconds),
  value: value,
  interpolation: interpolation,
);
