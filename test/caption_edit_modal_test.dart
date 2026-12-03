import 'package:caption_craft/core/theme/app_theme.dart';
import 'package:caption_craft/features/editor/models/subtitle_entry.dart';
import 'package:caption_craft/features/editor/models/subtitle_style_model.dart';
import 'package:caption_craft/features/editor/providers/editor_provider.dart';
import 'package:caption_craft/features/editor/providers/playback_provider.dart';
import 'package:caption_craft/features/editor/providers/subtitle_provider.dart';
import 'package:caption_craft/features/editor/widgets/subtitle_edit_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final cues = [
    for (var i = 0; i < 3; i++)
      SubtitleEntry(
        id: 'cue_$i',
        startTime: Duration(seconds: i * 3),
        endTime: Duration(seconds: i * 3 + 2),
        text: 'Line $i',
      ),
  ];

  Future<ProviderContainer> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container
        .read(subtitleProvider.notifier)
        .initializeFromProject(
          entries: cues,
          globalStyle: const SubtitleStyleModel(),
        );
    container
        .read(editorProvider.notifier)
        .loadProject(videoPath: 'v.mp4', projectId: 'p', projectName: 'P');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(body: SubtitleEditModal(entry: cues.first)),
        ),
      ),
    );
    await tester.pump();
    return container;
  }

  String textOf(ProviderContainer container, String id) => container
      .read(subtitleProvider)
      .entries
      .firstWhere((entry) => entry.id == id)
      .text;

  testWidgets('walks through captions, saving each edit', (tester) async {
    final container = await pump(tester);
    expect(find.textContaining('Caption 1 of 3'), findsOneWidget);
    final previous = tester.widget<IconButton>(
      find.byKey(const ValueKey('caption_edit_previous')),
    );
    expect(
      previous.onPressed,
      isNull,
      reason: 'First caption has no previous.',
    );

    await tester.enterText(
      find.byKey(const ValueKey('caption_edit_text')),
      'First fixed',
    );
    await tester.tap(find.byKey(const ValueKey('caption_edit_next')));
    await tester.pump();

    expect(textOf(container, 'cue_0'), 'First fixed');
    expect(find.textContaining('Caption 2 of 3'), findsOneWidget);
    expect(find.text('Line 1'), findsOneWidget);
    expect(
      container.read(playbackProvider).seekRequestId,
      greaterThan(0),
      reason: 'The playhead follows the caption being edited.',
    );

    await tester.enterText(
      find.byKey(const ValueKey('caption_edit_text')),
      'Second fixed',
    );
    await tester.tap(find.byKey(const ValueKey('caption_edit_previous')));
    await tester.pump();
    expect(textOf(container, 'cue_1'), 'Second fixed');
    expect(find.text('First fixed'), findsOneWidget);
  });

  testWidgets('warns about lines that are too long to read', (tester) async {
    await pump(tester);
    expect(find.text('Return adds a line break.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('caption_edit_text')),
      'This caption keeps going far past what anyone can read at a glance',
    );
    await tester.pump();
    expect(find.textContaining('Long line'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('caption_edit_text')),
      'This caption keeps going\nfar past a glance',
    );
    await tester.pump();
    expect(find.textContaining('Long line'), findsNothing);
  });

  testWidgets('an empty caption is not saved', (tester) async {
    final container = await pump(tester);
    await tester.enterText(
      find.byKey(const ValueKey('caption_edit_text')),
      '   ',
    );
    await tester.tap(find.byKey(const ValueKey('caption_edit_done')));
    await tester.pump();
    expect(textOf(container, 'cue_0'), 'Line 0');
    expect(find.textContaining('cannot be empty'), findsOneWidget);
  });
}
