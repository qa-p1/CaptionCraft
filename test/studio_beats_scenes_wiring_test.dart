import 'dart:io';

import 'package:caption_craft/core/theme/app_theme.dart';
import 'package:caption_craft/features/auth/providers/auth_provider.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/providers/editor_provider.dart';
import 'package:caption_craft/features/editor/screens/editor_screen.dart';
import 'package:caption_craft/features/editor/widgets/beat_detection_sheet.dart';
import 'package:caption_craft/features/editor/widgets/scene_split_sheet.dart';
import 'package:caption_craft/shared/models/project_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

late Directory media;

Project _project({required bool filesExist}) {
  const duration = Duration(seconds: 8);
  final videoPath = filesExist
      ? p.join(media.path, 'clip.mp4')
      : 'missing-clip.mp4';
  final songPath = filesExist
      ? p.join(media.path, 'song.wav')
      : 'missing-song.wav';
  final videoAsset = EditorAssetReference(
    id: 'video-asset',
    type: EditorAssetType.video,
    label: 'Clip',
    sourcePath: videoPath,
    metadata: const {'durationMs': 8000, 'hasAudio': false},
  );
  final songAsset = EditorAssetReference(
    id: 'song-asset',
    type: EditorAssetType.audio,
    label: 'Song',
    sourcePath: songPath,
    metadata: const {'durationMs': 8000, 'hasAudio': true},
  );
  final timeline = EditorTimeline(
    assets: [videoAsset, songAsset],
    tracks: [
      TimelineTrack(
        id: 'video-track',
        name: 'Video',
        type: TimelineTrackType.video,
        section: TimelineTrackSection.baseVideo,
        clips: [
          TimelineClip(
            id: 'clip',
            trackId: 'video-track',
            type: TimelineTrackType.video,
            label: 'Clip',
            assetId: videoAsset.id,
            startTime: Duration.zero,
            endTime: duration,
            sourceDuration: duration,
          ),
        ],
      ),
      TimelineTrack(
        id: 'music-track',
        name: 'Music',
        type: TimelineTrackType.audio,
        section: TimelineTrackSection.audio,
        clips: [
          TimelineClip(
            id: 'song',
            trackId: 'music-track',
            type: TimelineTrackType.audio,
            label: 'Song',
            assetId: songAsset.id,
            startTime: Duration.zero,
            endTime: duration,
            sourceDuration: duration,
          ),
        ],
      ),
    ],
  );
  return Project(
    id: 'beats-scenes',
    name: 'Beats and scenes',
    videoPath: videoPath,
    durationMs: duration.inMilliseconds,
    subtitles: const [],
    timeline: timeline,
  )..cacheVideoAvailability(true);
}

/// FFmpegKit has no platform side in widget tests: every call fails the
/// way a broken native library would, so the sheets show their errors.
void _failFfmpegKit(WidgetTester tester) {
  const methods = MethodChannel('flutter.arthenica.com/ffmpeg_kit');
  const events = MethodChannel('flutter.arthenica.com/ffmpeg_kit_event');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(events, (_) async => null);
  messenger.setMockMethodCallHandler(
    methods,
    (call) async => throw PlatformException(code: 'unavailable'),
  );
  addTearDown(() {
    messenger.setMockMethodCallHandler(events, null);
    messenger.setMockMethodCallHandler(methods, null);
  });
}

/// Unmounts the editor and runs out its preview timers.
Future<void> _closeEditor(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(minutes: 1));
}

Future<ProviderContainer> _pumpEditor(
  WidgetTester tester, {
  required bool filesExist,
}) async {
  _failFfmpegKit(tester);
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
        home: EditorScreen(project: _project(filesExist: filesExist)),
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

/// Lets real file checks and failing plugin calls finish.
Future<void> _settleIo(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 40 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUpAll(() {
    media = Directory.systemTemp.createTempSync('cc-beats-scenes-wiring-');
    // Existence is all the editor checks before opening the sheets.
    File(p.join(media.path, 'clip.mp4')).writeAsBytesSync([0]);
    File(p.join(media.path, 'song.wav')).writeAsBytesSync([0]);
  });
  tearDownAll(() => media.deleteSync(recursive: true));

  testWidgets('Beats in the Audio tools opens the beat sheet and reports an '
      'unreadable file without crashing', (tester) async {
    final container = await _pumpEditor(tester, filesExist: true);
    container.read(editorProvider.notifier).selectClip('song');
    await tester.pumpAndSettle();

    await _tapKey(tester, 'dock_primary_audio');
    final tool = find.byKey(const ValueKey('dock_tool_beats'));
    await tester.ensureVisible(tool);
    await tester.pumpAndSettle();
    await tester.tap(tool);
    await tester.pump();
    await _settleIo(
      tester,
      () => find.textContaining('Could not read').evaluate().isNotEmpty,
    );
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(BeatDetectionSheet), findsOneWidget);
    expect(find.textContaining('Could not read'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('beats_cut')))
          .onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);
    await _closeEditor(tester);
  });

  testWidgets('Beats with a missing source explains instead of opening', (
    tester,
  ) async {
    final container = await _pumpEditor(tester, filesExist: false);
    container.read(editorProvider.notifier).selectClip('song');
    await tester.pumpAndSettle();

    await _tapKey(tester, 'dock_primary_audio');
    await tester.tap(find.byKey(const ValueKey('dock_tool_beats')));
    await tester.pump();
    await _settleIo(
      tester,
      () => find.text('The audio source is unavailable.').evaluate().isNotEmpty,
    );
    expect(find.byType(BeatDetectionSheet), findsNothing);
    expect(find.text('The audio source is unavailable.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _closeEditor(tester);
  });

  testWidgets('Scenes in the Timing tools opens the scene sheet and reports '
      'an unreadable file without crashing', (tester) async {
    final container = await _pumpEditor(tester, filesExist: true);
    container.read(editorProvider.notifier).selectClip('clip');
    await tester.pumpAndSettle();

    await _tapKey(tester, 'dock_primary_timing');
    final tool = find.byKey(const ValueKey('dock_tool_split_scenes'));
    await tester.ensureVisible(tool);
    await tester.pumpAndSettle();
    await tester.tap(tool);
    await tester.pump();
    await _settleIo(
      tester,
      () => find.byType(SceneSplitSheet).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    expect(find.byType(SceneSplitSheet), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('scene_find')));
    await tester.pump();
    await _settleIo(
      tester,
      () => find.byKey(const ValueKey('scene_error')).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not read'), findsOneWidget);
    // Nothing was split.
    expect(
      container
          .read(editorProvider)
          .timeline
          .tracks
          .firstWhere((track) => track.id == 'video-track')
          .clips,
      hasLength(1),
    );
    expect(tester.takeException(), isNull);
    await _closeEditor(tester);
  });

  testWidgets('Scenes is off for an audio clip', (tester) async {
    final container = await _pumpEditor(tester, filesExist: true);
    container.read(editorProvider.notifier).selectClip('song');
    await tester.pumpAndSettle();
    await _tapKey(tester, 'dock_primary_timing');
    final tool = find.byKey(const ValueKey('dock_tool_split_scenes'));
    await tester.ensureVisible(tool);
    await tester.pumpAndSettle();
    await tester.tap(tool);
    await tester.pumpAndSettle();
    expect(find.byType(SceneSplitSheet), findsNothing);
    expect(tester.takeException(), isNull);
    await _closeEditor(tester);
  });
}
