import 'package:caption_craft/core/theme/app_theme.dart';
import 'package:caption_craft/features/auth/providers/auth_provider.dart';
import 'package:caption_craft/features/editor/models/subtitle_entry.dart';
import 'package:caption_craft/features/editor/models/subtitle_style_model.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/models/word_timing.dart';
import 'package:caption_craft/features/editor/providers/editor_provider.dart';
import 'package:caption_craft/features/editor/providers/subtitle_provider.dart';
import 'package:caption_craft/features/editor/screens/editor_screen.dart';
import 'package:caption_craft/features/editor/widgets/sync_by_audio_sheet.dart';
import 'package:caption_craft/features/editor/widgets/transcript_editor_sheet.dart';
import 'package:caption_craft/shared/models/project_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

Project _project() {
  const duration = Duration(seconds: 6);
  final videoAsset = EditorAssetReference(
    id: 'video-asset',
    type: EditorAssetType.video,
    label: 'Cam A',
    sourcePath: 'missing-cam-a.mp4',
    metadata: const {'durationMs': 6000, 'hasAudio': true},
  );
  final audioAsset = EditorAssetReference(
    id: 'audio-asset',
    type: EditorAssetType.audio,
    label: 'Recorder',
    sourcePath: 'missing-recorder.wav',
    metadata: const {'durationMs': 6000, 'hasAudio': true},
  );
  final cue = SubtitleEntry(
    id: 'cue',
    startTime: s(1),
    endTime: s(2),
    text: 'um hello',
    words: [
      WordTiming(word: 'um', startTime: s(1), endTime: s(1.3)),
      WordTiming(word: 'hello', startTime: s(1.4), endTime: s(1.9)),
    ],
  );
  final timeline =
      EditorTimeline(
        assets: [videoAsset, audioAsset],
        tracks: [
          TimelineTrack(
            id: 'video-track',
            name: 'Video',
            type: TimelineTrackType.video,
            section: TimelineTrackSection.baseVideo,
            clips: [
              TimelineClip(
                id: 'cam-a',
                trackId: 'video-track',
                type: TimelineTrackType.video,
                label: 'Cam A',
                assetId: videoAsset.id,
                startTime: Duration.zero,
                endTime: duration,
                sourceDuration: duration,
              ),
            ],
          ),
          TimelineTrack(
            id: 'audio-track',
            name: 'Recorder',
            type: TimelineTrackType.audio,
            section: TimelineTrackSection.audio,
            clips: [
              TimelineClip(
                id: 'recorder',
                trackId: 'audio-track',
                type: TimelineTrackType.audio,
                label: 'Recorder',
                assetId: audioAsset.id,
                startTime: s(1),
                endTime: s(6),
                sourceDuration: s(5),
              ),
            ],
          ),
        ],
      ).mergeSubtitleEntries(
        subtitles: [cue],
        globalStyle: const SubtitleStyleModel(),
      );
  return Project(
    id: 'studio-wiring',
    name: 'Studio wiring',
    videoPath: 'missing-cam-a.mp4',
    durationMs: duration.inMilliseconds,
    subtitles: [cue],
    timeline: timeline,
  )..cacheVideoAvailability(true);
}

Future<ProviderContainer> _pumpEditor(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(() {
    tester.view.resetDevicePixelRatio();
    tester.view.resetPhysicalSize();
  });
  final container = ProviderContainer(
    overrides: [currentUserProvider.overrideWithValue(null)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        home: EditorScreen(project: _project()),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 650));
  return container;
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Sync audio in the Timeline dock opens the sync sheet and '
      'reports unreadable sources without crashing', (tester) async {
    final container = await _pumpEditor(tester);
    container.read(editorProvider.notifier).selectClipIds([
      'cam-a',
      'recorder',
    ]);
    await tester.pumpAndSettle();

    await _tapKey(tester, 'dock_primary_timeline');
    await _tapKey(tester, 'dock_primary_selection');
    final tool = find.byKey(const ValueKey('dock_tool_sync_audio'));
    await tester.ensureVisible(tool);
    await tester.pumpAndSettle();
    await tester.tap(tool);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // The sheet checks the real files; let that IO finish.
    for (
      var i = 0;
      i < 20 && find.textContaining('Listening').evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();

    expect(find.byType(SyncByAudioSheet), findsOneWidget);
    expect(find.text('The audio source is unavailable.'), findsNWidgets(2));
    expect(find.textContaining('reference clip could not be read'), findsOne);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Transcript in the caption tools opens the transcript editor', (
    tester,
  ) async {
    final container = await _pumpEditor(tester);
    final captionId = container
        .read(editorProvider)
        .timeline
        .tracks
        .where((track) => track.type == TimelineTrackType.subtitle)
        .expand((track) => track.clips)
        .single
        .id;
    container.read(editorProvider.notifier).selectClip(captionId);
    await tester.pumpAndSettle();
    // "Style" opens the caption workflow, which switches the dock to the
    // caption tools behind the style sheet.
    await _tapKey(tester, 'dock_primary_subtitles');
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    await _tapKey(tester, 'dock_tool_transcript');
    expect(find.byType(TranscriptEditorSheet), findsOneWidget);
    expect(find.byKey(const ValueKey('transcript_word_0')), findsOneWidget);
    expect(find.text('um'), findsOneWidget);

    // Cut "um": 1.0–1.3 s plus 50 ms padding each side.
    await tester.tap(find.byKey(const ValueKey('transcript_word_0')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('transcript_apply')));
    await tester.pumpAndSettle();
    expect(find.byType(TranscriptEditorSheet), findsNothing);
    final timeline = container.read(editorProvider).timeline;
    expect(timeline.duration, s(5.6));
    expect(timeline.subtitleEntries.single.text, 'hello');
    expect(container.read(subtitleProvider).entries.single.text, 'hello');
    expect(find.textContaining('Cut 1 word'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
