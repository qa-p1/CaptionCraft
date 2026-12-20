import 'package:caption_craft/core/theme/app_theme.dart';
import 'package:caption_craft/features/editor/models/subtitle_entry.dart';
import 'package:caption_craft/features/editor/models/word_timing.dart';
import 'package:caption_craft/features/editor/services/timeline_range_removal.dart';
import 'package:caption_craft/features/editor/services/transcript_editing.dart';
import 'package:caption_craft/features/editor/widgets/transcript_editor_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

WordTiming w(String word, num start, num end) =>
    WordTiming(word: word, startTime: s(start), endTime: s(end));

void main() {
  final transcript = buildTranscript([
    SubtitleEntry(
      id: 'a',
      startTime: s(0),
      endTime: s(3),
      text: 'Um hello there friend',
      words: [
        w('Um', 0, 0.4),
        w('hello', 0.6, 1),
        w('there', 1.1, 1.5),
        w('friend', 1.6, 2.4),
      ],
    ),
    SubtitleEntry(
      id: 'b',
      startTime: s(3),
      endTime: s(5),
      text: 'uh, goodbye friend',
      words: [w('uh,', 3, 3.3), w('goodbye', 3.5, 4.2), w('friend', 4.3, 4.9)],
    ),
  ]);

  Future<_Harness> open(
    WidgetTester tester, {
    List<TranscriptWord>? words,
    String? Function(List<TimelineSpan> spans)? onApply,
    bool canCreateCaptions = false,
  }) async {
    final harness = _Harness();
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
                harness.outcome =
                    await showModalBottomSheet<TranscriptEditorOutcome>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => TranscriptEditorSheet(
                        words: words ?? transcript,
                        padding: Duration.zero,
                        canCreateCaptions: canCreateCaptions,
                        onApply:
                            onApply ??
                            (spans) {
                              harness.applied = spans;
                              return null;
                            },
                      ),
                    );
                harness.closed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return harness;
  }

  FilledButton applyButton(WidgetTester tester) => tester.widget<FilledButton>(
    find.byKey(const ValueKey('transcript_apply')),
  );

  testWidgets('tapping words selects them and updates the cut button', (
    tester,
  ) async {
    await open(tester);
    expect(applyButton(tester).onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('transcript_word_1')));
    await tester.pump();
    expect(find.text('Cut 1 word (0:00.4)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('transcript_word_2')));
    await tester.pump();
    expect(find.text('Cut 2 words (0:00.9)'), findsOneWidget);
    expect(applyButton(tester).onPressed, isNotNull);

    // Tapping again deselects.
    await tester.tap(find.byKey(const ValueKey('transcript_word_1')));
    await tester.pump();
    expect(find.text('Cut 1 word (0:00.4)'), findsOneWidget);
  });

  testWidgets('fits a narrow phone without overflow', (tester) async {
    await open(tester);
    tester.view.physicalSize = const Size(320, 800);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('transcript_word_1')));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  for (final (size, keyboard, scale) in const [
    (Size(320, 568), 260.0, 1.0),
    (Size(390, 844), 336.0, 1.3),
  ]) {
    testWidgets('stays usable with the keyboard up on $size at $scale', (
      tester,
    ) async {
      await open(tester);
      tester.view.physicalSize = size;
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.resetViewInsets);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('transcript_word_1')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(
        find.byKey(const ValueKey('transcript_apply')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('transcript_apply')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('select fillers picks um and uh', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('transcript_select_fillers')));
    await tester.pump();
    expect(find.text('Cut 2 words (0:00.7)'), findsOneWidget);
  });

  testWidgets('search highlights matches and can select them', (tester) async {
    await open(tester);
    await tester.enterText(
      find.byKey(const ValueKey('transcript_search')),
      'FRIEND',
    );
    await tester.pump();
    expect(find.text('2 matches'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('transcript_select_matches')));
    await tester.pump();
    expect(find.text('Cut 2 words (0:01.4)'), findsOneWidget);
  });

  testWidgets('applying passes merged spans and closes on success', (
    tester,
  ) async {
    final harness = await open(tester);
    for (final index in [1, 2, 4]) {
      await tester.tap(find.byKey(ValueKey('transcript_word_$index')));
      await tester.pump();
    }
    await tester.tap(find.byKey(const ValueKey('transcript_apply')));
    await tester.pumpAndSettle();
    expect(harness.applied, [
      TimelineSpan(s(0.6), s(1.5)),
      TimelineSpan(s(3), s(3.3)),
    ]);
    expect(harness.closed, isTrue);
    expect(harness.outcome?.cutWords, 3);
    expect(harness.outcome?.createCaptions, isFalse);
    expect(find.byType(TranscriptEditorSheet), findsNothing);
  });

  testWidgets('an apply error stays on screen and keeps the selection', (
    tester,
  ) async {
    await open(
      tester,
      onApply: (_) =>
          'Unlock "Music" first: cutting time would move its clips.',
    );
    await tester.tap(find.byKey(const ValueKey('transcript_word_0')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('transcript_apply')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('transcript_error')), findsOneWidget);
    expect(find.textContaining('Unlock "Music"'), findsOneWidget);
    expect(find.byType(TranscriptEditorSheet), findsOneWidget);
    expect(find.text('Cut 1 word (0:00.4)'), findsOneWidget);
  });

  testWidgets('long-press and drag selects a run of words', (tester) async {
    await open(tester);
    final from = tester.getCenter(
      find.byKey(const ValueKey('transcript_word_1')),
    );
    final to = tester.getCenter(
      find.byKey(const ValueKey('transcript_word_3')),
    );
    final gesture = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveTo(to);
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(find.text('Cut 3 words (0:01.8)'), findsOneWidget);
  });

  testWidgets('without captions it explains and offers to create them', (
    tester,
  ) async {
    final harness = await open(
      tester,
      words: const [],
      canCreateCaptions: true,
    );
    expect(find.byKey(const ValueKey('transcript_empty')), findsOneWidget);
    expect(find.text('Create captions first'), findsOneWidget);
    expect(find.byKey(const ValueKey('transcript_apply')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('transcript_create_captions')));
    await tester.pumpAndSettle();
    expect(find.byType(TranscriptEditorSheet), findsNothing);
    expect(harness.outcome?.createCaptions, isTrue);
  });
}

class _Harness {
  TranscriptEditorOutcome? outcome;
  List<TimelineSpan>? applied;
  bool closed = false;
}
