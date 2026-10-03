import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/widgets/keyframe_graph_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'keyboard selects one existing key and edits either curve handle',
    (tester) async {
      var clip = TimelineClip(
        id: 'animated',
        trackId: 'video',
        type: TimelineTrackType.video,
        label: 'Animated',
        startTime: Duration.zero,
        endTime: const Duration(seconds: 3),
        keyframes: [
          for (var index = 0; index < 3; index++)
            TimelineKeyframe(
              id: 'key-$index',
              time: Duration(seconds: index),
              property: TimelineKeyframeProperty.opacity,
              value: index / 2,
            ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => KeyframeGraphEditor(
                clip: clip,
                properties: const [TimelineKeyframeProperty.opacity],
                initialProperty: TimelineKeyframeProperty.opacity,
                playhead: Duration.zero,
                frameRate: 30,
                onChanged: (frames, _) =>
                    setState(() => clip = clip.copyWith(keyframes: frames)),
                onSeek: (_) {},
                onEditStart: () {},
                onEditEnd: () {},
              ),
            ),
          ),
        ),
      );
      final graphFocus = tester
          .widget<Focus>(
            find.byKey(const ValueKey('keyframe_graph_keyboard_target')),
          )
          .focusNode!;
      graphFocus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(
        tester
            .widget<DropdownButton<String>>(
              find.byKey(const ValueKey('keyframe_graph_key_picker')),
            )
            .value,
        'key-1',
      );
      final firstX = clip.keyframes[1].effectiveCurve.x1;
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(
        clip.keyframes[1].effectiveCurve.x1,
        closeTo(firstX + 0.02, 0.000001),
      );
      final secondY = clip.keyframes[1].effectiveCurve.y2;
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(
        clip.keyframes[1].effectiveCurve.y2,
        closeTo(secondY + 0.02, 0.000001),
      );
      expect(
        clip.keyframes.first.interpolation,
        TimelineKeyframeInterpolation.linear,
      );
      expect(
        clip.keyframes.last.interpolation,
        TimelineKeyframeInterpolation.linear,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
