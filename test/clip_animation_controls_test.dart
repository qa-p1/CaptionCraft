import 'package:caption_craft/features/editor/models/clip_motion_presets.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/widgets/clip_animation_controls.dart';
import 'package:caption_craft/features/editor/widgets/motion_preset_gallery.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

TimelineClip _image() => TimelineClip(
  trackId: 'overlay',
  type: TimelineTrackType.image,
  label: 'Image',
  startTime: Duration.zero,
  endTime: const Duration(seconds: 4),
);

void main() {
  group('ClipMotionPreset.appliedTo', () {
    test('recognises each recipe it applied', () {
      for (final preset in ClipMotionPreset.values) {
        expect(ClipMotionPreset.appliedTo(preset.apply(_image())), preset);
      }
    });

    test('a clip without keyframes uses no recipe', () {
      expect(ClipMotionPreset.appliedTo(_image()), isNull);
    });

    test('hand-edited keyframes are no longer a recipe', () {
      final applied = ClipMotionPreset.gentlePush.apply(_image());
      final edited = applied.copyWith(
        keyframes: [
          for (final frame in applied.keyframes)
            frame.copyWith(value: frame.value + 0.05),
        ],
      );
      expect(ClipMotionPreset.appliedTo(edited), isNull);
    });
  });

  test('lengths read in seconds', () {
    expect(formatAnimationLength(350), '0.35 s');
    expect(formatAnimationLength(2000), '2.00 s');
  });

  testWidgets('the strip marks one tile selected and reports taps', (
    tester,
  ) async {
    TransitionType? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClipAnimationStrip(
            keyPrefix: 'in',
            selected: TransitionType.fade,
            onSelected: (type) => picked = type,
          ),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.byKey(const ValueKey('in_fade'))),
      isSemantics(isSelected: true, label: 'Fade'),
    );
    expect(
      tester.getSemantics(find.byKey(const ValueKey('in_none'))),
      isSemantics(isSelected: false, label: 'None'),
    );
    await tester.tap(find.byKey(const ValueKey('in_slideLeft')));
    expect(picked, TransitionType.slideLeft);
  });

  testWidgets('the gallery shows the recipe in use as selected', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MotionPresetGallery(
            selected: ClipMotionPreset.rock,
            onSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      tester.getSemantics(find.byKey(const ValueKey('motion_preset_rock'))),
      isSemantics(isSelected: true),
    );
    expect(
      tester.getSemantics(find.byKey(const ValueKey('motion_preset_float'))),
      isSemantics(isSelected: false),
    );
    expect(tester.takeException(), isNull);
  });
}
