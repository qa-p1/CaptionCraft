import 'dart:async';

import 'package:caption_craft/core/theme/app_theme.dart';
import 'package:caption_craft/core/utils/beat_detection_service.dart';
import 'package:caption_craft/core/utils/scene_detection_service.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/widgets/beat_detection_sheet.dart';
import 'package:caption_craft/features/editor/widgets/scene_split_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

final song = TimelineClip(
  id: 'song',
  trackId: 'music',
  type: TimelineTrackType.audio,
  label: 'Song',
  startTime: s(2),
  endTime: s(12),
  sourceDuration: s(10),
);

final holiday = TimelineClip(
  id: 'holiday',
  trackId: 'base',
  type: TimelineTrackType.video,
  label: 'Holiday',
  startTime: s(0),
  endTime: s(20),
  sourceDuration: s(20),
);

/// 120 BPM from 0.5 s to 9.5 s of source time; phase 1 is the downbeat.
final analysis = BeatAnalysis(
  bpm: 120,
  beats: [for (var i = 0; i < 19; i++) s(0.5 + i * 0.5)],
  confidence: 0.9,
  downbeatPhase: 1,
);

Future<T?> pumpSheet<T>(
  WidgetTester tester,
  Widget sheet,
  void Function(T? outcome) onClosed, {
  bool settle = true,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(430, 1400);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              final outcome = await showModalBottomSheet<T>(
                context: context,
                isScrollControlled: true,
                builder: (_) => sheet,
              );
              onClosed(outcome);
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }
  return null;
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('BeatDetectionSheet', () {
    testWidgets('shows tempo and count, thins and nudges the beats, and adds '
        'markers', (tester) async {
      List<Duration>? added;
      BeatDetectionOutcome? outcome;
      var closed = false;
      await pumpSheet<BeatDetectionOutcome>(
        tester,
        BeatDetectionSheet(
          clip: song,
          analyse: () async => analysis,
          onAddMarkers: (beats) {
            added = beats;
            return BeatActionResult.success(beats.length);
          },
          onCutClips: (_) => const BeatActionResult.failure('unused'),
        ),
        (value) {
          outcome = value;
          closed = true;
        },
      );
      expect(find.text('120 BPM'), findsOneWidget);
      expect(find.textContaining('19 beats'), findsOneWidget);

      await tapKey(tester, 'beats_spacing_bars');
      // Phase 1: beats 1, 5, 9, 13, 17 → source 1, 3, 5, 7, 9 s.
      expect(find.textContaining('5 beats'), findsOneWidget);
      await tapKey(tester, 'beats_offset_plus');
      await tapKey(tester, 'beats_offset_plus');
      expect(find.text('+20 ms'), findsOneWidget);

      await tapKey(tester, 'beats_add_markers');
      expect(closed, isTrue);
      expect(added, [s(3.02), s(5.02), s(7.02), s(9.02), s(11.02)]);
      expect(outcome?.action, BeatDetectionAction.markers);
      expect(outcome?.count, 5);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed cut keeps the sheet open with the reason', (
      tester,
    ) async {
      var closed = false;
      List<Duration>? cutAt;
      await pumpSheet<BeatDetectionOutcome>(
        tester,
        BeatDetectionSheet(
          clip: song,
          analyse: () async => analysis,
          onAddMarkers: (_) => const BeatActionResult.success(0),
          onCutClips: (beats) {
            cutAt = beats;
            return const BeatActionResult.failure('Those clips are locked.');
          },
        ),
        (_) => closed = true,
      );
      await tapKey(tester, 'beats_spacing_every_second');
      await tapKey(tester, 'beats_offset_minus');
      await tapKey(tester, 'beats_cut');
      expect(closed, isFalse);
      expect(cutAt, [
        for (var i = 1; i < 19; i += 2) s(2 + 0.5 + i * 0.5 - 0.01),
      ]);
      expect(find.text('Those clips are locked.'), findsOneWidget);
    });

    testWidgets('readable analysis errors disable the actions', (tester) async {
      await pumpSheet<BeatDetectionOutcome>(
        tester,
        BeatDetectionSheet(
          clip: song,
          analyse: () async =>
              throw const BeatDetectionException('This clip has no audio.'),
          onAddMarkers: (_) => const BeatActionResult.success(0),
          onCutClips: (_) => const BeatActionResult.success(0),
        ),
        (_) {},
      );
      expect(find.text('This clip has no audio.'), findsOneWidget);
      final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey('beats_cut')),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('an unexpected failure is still readable', (tester) async {
      await pumpSheet<BeatDetectionOutcome>(
        tester,
        BeatDetectionSheet(
          clip: song,
          analyse: () async => throw StateError('boom'),
          onAddMarkers: (_) => const BeatActionResult.success(0),
          onCutClips: (_) => const BeatActionResult.success(0),
        ),
        (_) {},
      );
      expect(find.textContaining("Could not read"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no confident tempo is explained and blocks the actions', (
      tester,
    ) async {
      await pumpSheet<BeatDetectionOutcome>(
        tester,
        BeatDetectionSheet(
          clip: song,
          analyse: () async =>
              BeatAnalysis(bpm: 97, beats: [s(1), s(2)], confidence: 0.1),
          onAddMarkers: (_) => const BeatActionResult.success(0),
          onCutClips: (_) => const BeatActionResult.success(0),
        ),
        (_) {},
      );
      expect(find.textContaining('No steady beat'), findsOneWidget);
      final button = tester.widget<OutlinedButton>(
        find.byKey(const ValueKey('beats_add_markers')),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('closing while listening does not throw', (tester) async {
      final pending = Completer<BeatAnalysis>();
      await pumpSheet<BeatDetectionOutcome>(
        tester,
        BeatDetectionSheet(
          clip: song,
          analyse: () => pending.future,
          onAddMarkers: (_) => const BeatActionResult.success(0),
          onCutClips: (_) => const BeatActionResult.success(0),
        ),
        (_) {},
        settle: false,
      );
      expect(find.textContaining('Listening'), findsOneWidget);
      await tester.tapAt(const Offset(20, 20));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(BeatDetectionSheet), findsNothing);
      pending.complete(analysis);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('SceneSplitSheet', () {
    testWidgets('finds scenes at the chosen sensitivity, seeks and splits', (
      tester,
    ) async {
      final asked = <SceneSensitivity>[];
      final seeks = <Duration>[];
      List<Duration>? splitAt;
      SceneSplitOutcome? outcome;
      await pumpSheet<SceneSplitOutcome>(
        tester,
        SceneSplitSheet(
          clip: holiday,
          detect: (sensitivity) async {
            asked.add(sensitivity);
            return [s(4.25), s(9.5)];
          },
          onSplit: (cuts) {
            splitAt = cuts;
            return null;
          },
          onSeek: seeks.add,
        ),
        (value) => outcome = value,
      );
      final split = tester.widget<FilledButton>(
        find.byKey(const ValueKey('scene_split')),
      );
      expect(split.onPressed, isNull);

      await tapKey(tester, 'scene_sensitivity_strict');
      await tapKey(tester, 'scene_find');
      expect(asked, [SceneSensitivity.strict]);
      expect(find.text('0:04.25'), findsOneWidget);
      expect(find.text('0:09.50'), findsOneWidget);
      expect(find.text('Split into 3 clips'), findsOneWidget);

      await tapKey(tester, 'scene_cut_1');
      expect(seeks, [s(9.5)]);

      await tapKey(tester, 'scene_split');
      expect(splitAt, [s(4.25), s(9.5)]);
      expect(outcome?.clips, 3);
    });

    testWidgets('changing sensitivity clears old results', (tester) async {
      await pumpSheet<SceneSplitOutcome>(
        tester,
        SceneSplitSheet(
          clip: holiday,
          detect: (_) async => [s(5)],
          onSplit: (_) => null,
        ),
        (_) {},
      );
      await tapKey(tester, 'scene_find');
      expect(find.text('Split into 2 clips'), findsOneWidget);
      await tapKey(tester, 'scene_sensitivity_sensitive');
      expect(find.text('0:05.00'), findsNothing);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('scene_split')))
            .onPressed,
        isNull,
      );
    });

    testWidgets('no scenes and errors are readable', (tester) async {
      var calls = 0;
      await pumpSheet<SceneSplitOutcome>(
        tester,
        SceneSplitSheet(
          clip: holiday,
          detect: (_) async {
            calls++;
            if (calls == 1) return const [];
            throw const SceneDetectionException(
              "Could not read this clip's "
              'video.',
            );
          },
          onSplit: (_) => 'should not split',
        ),
        (_) {},
      );
      await tapKey(tester, 'scene_find');
      expect(find.textContaining('No scene changes'), findsOneWidget);
      await tapKey(tester, 'scene_find');
      expect(find.text("Could not read this clip's video."), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed split stays open with the reason', (tester) async {
      var closed = false;
      await pumpSheet<SceneSplitOutcome>(
        tester,
        SceneSplitSheet(
          clip: holiday,
          detect: (_) async => [s(5)],
          onSplit: (_) => 'Unlock the track to split this clip',
        ),
        (_) => closed = true,
      );
      await tapKey(tester, 'scene_find');
      await tapKey(tester, 'scene_split');
      expect(closed, isFalse);
      expect(find.text('Unlock the track to split this clip'), findsOneWidget);
    });
  });
}
