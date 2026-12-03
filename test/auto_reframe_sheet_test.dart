import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/services/auto_reframe_planner.dart';
import 'package:caption_craft/features/editor/widgets/auto_reframe_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

TimelineClip _clip() => TimelineClip(
  id: 'clip',
  trackId: 'track',
  type: TimelineTrackType.video,
  label: 'Interview',
  startTime: Duration.zero,
  endTime: const Duration(seconds: 6),
);

class _Host {
  AutoReframeResult? result;
  bool closed = false;
}

Future<_Host> _open(
  WidgetTester tester, {
  double sourceAspect = 16 / 9,
  CanvasAspectRatioPreset canvas = CanvasAspectRatioPreset.original,
  AutoReframeTracker? track,
}) async {
  tester.view.physicalSize = const Size(430, 932);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final host = _Host();
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                host.result = await showModalBottomSheet<AutoReframeResult>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => AutoReframeSheet(
                    clip: _clip(),
                    sourceAspect: sourceAspect,
                    currentCanvas: canvas,
                    frame: Future.value(null),
                    track: track,
                  ),
                );
                host.closed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return host;
}

Future<void> _tapApply(WidgetTester tester) async {
  final apply = find.byKey(const ValueKey('auto_reframe_apply'));
  await tester.ensureVisible(apply);
  await tester.tap(apply);
  await tester.pumpAndSettle();
}

void main() {
  test('suggests the opposite orientation when the canvas matches', () {
    expect(
      AutoReframeSheet.suggestedTarget(
        sourceAspect: 16 / 9,
        currentCanvas: CanvasAspectRatioPreset.original,
      ),
      CanvasAspectRatioPreset.ratio9x16,
    );
    expect(
      AutoReframeSheet.suggestedTarget(
        sourceAspect: 9 / 16,
        currentCanvas: CanvasAspectRatioPreset.ratio9x16,
      ),
      CanvasAspectRatioPreset.ratio16x9,
    );
    expect(
      AutoReframeSheet.suggestedTarget(
        sourceAspect: 16 / 9,
        currentCanvas: CanvasAspectRatioPreset.ratio1x1,
      ),
      CanvasAspectRatioPreset.ratio1x1,
    );
  });

  testWidgets('holding the framing returns a still plan for the shape', (
    tester,
  ) async {
    final host = await _open(
      tester,
      track: (_, _) async => throw UnimplementedError(),
    );
    await tester.tap(
      find.byKey(const ValueKey('auto_reframe_target_ratio1x1')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('auto_reframe_follow')));
    await tester.pump();
    expect(find.text('Keeps this framing for the whole clip.'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('auto_reframe_canvas_note')),
      findsOneWidget,
    );
    await _tapApply(tester);

    expect(host.result?.target, CanvasAspectRatioPreset.ratio1x1);
    expect(host.result?.plan.moves, isFalse);
    expect(host.result?.plan.scale, closeTo(16 / 9, 1e-9));
  });

  testWidgets('following tracks from the box and returns keyframes', (
    tester,
  ) async {
    Rect? trackedBox;
    final host = await _open(
      tester,
      track: (box, onProgress) async {
        trackedBox = box;
        onProgress(0.5);
        return [
          for (var i = 0; i <= 30; i++)
            AutoReframeSample(
              time: Duration(milliseconds: 200 * i),
              centerX: 0.3 + 0.4 * i / 30,
              centerY: 0.5,
            ),
        ];
      },
    );
    // Drag the box right before tracking.
    final box = find.byKey(const ValueKey('auto_reframe_box'));
    await tester.ensureVisible(box);
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(tester.getCenter(box));
    for (var i = 0; i < 8; i++) {
      await gesture.moveBy(const Offset(10, 0));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();
    await _tapApply(tester);

    expect(trackedBox, isNotNull);
    expect(trackedBox!.center.dx, greaterThan(0.5));
    expect(host.result?.target, CanvasAspectRatioPreset.ratio9x16);
    expect(host.result?.plan.moves, isTrue);
    expect(
      host.result!.plan.keyframes.every(
        (frame) => frame.property == TimelineKeyframeProperty.positionX,
      ),
      isTrue,
    );
  });

  testWidgets('a tracking failure stays open with a plain message', (
    tester,
  ) async {
    final host = await _open(
      tester,
      track: (_, _) async =>
          throw Exception('The selected region could not be followed.'),
    );
    await _tapApply(tester);

    expect(host.closed, isFalse);
    final error = find.byKey(const ValueKey('auto_reframe_error'));
    expect(error, findsOneWidget);
    expect(
      find.descendant(
        of: error,
        matching: find.textContaining(
          'The selected region could not be followed.',
        ),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Exception'), findsNothing);
    expect(find.byKey(const ValueKey('auto_reframe_apply')), findsOneWidget);
  });

  testWidgets('the same shape explains there is nothing to do', (tester) async {
    await _open(tester, sourceAspect: 9 / 16);
    await tester.tap(
      find.byKey(const ValueKey('auto_reframe_target_ratio9x16')),
    );
    await tester.pump();

    expect(
      find.byKey(const ValueKey('auto_reframe_same_shape')),
      findsOneWidget,
    );
    final apply = tester.widget<ButtonStyleButton>(
      find.byKey(const ValueKey('auto_reframe_apply')),
    );
    expect(apply.onPressed, isNull);
  });

  testWidgets('photos reframe without the follow option', (tester) async {
    final host = await _open(tester);
    expect(find.byKey(const ValueKey('auto_reframe_follow')), findsNothing);
    await _tapApply(tester);
    expect(host.result?.plan.axis, AutoReframeAxis.horizontal);
    expect(host.result?.plan.moves, isFalse);
  });
}
