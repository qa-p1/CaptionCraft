import 'dart:io';

import 'package:caption_craft/core/theme/app_theme.dart';
import 'package:caption_craft/features/auth/providers/auth_provider.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/providers/editor_provider.dart';
import 'package:caption_craft/features/editor/screens/editor_screen.dart';
import 'package:caption_craft/features/editor/widgets/studio_tools_sheet.dart';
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
    id: 'studio-hub',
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

const _toolIds = [
  'transcript',
  'remove_pauses',
  'scenes',
  'beats',
  'sync_audio',
  'voiceover',
  'sfx',
  'layouts',
  'reframe',
  'guides',
  'speed_ramp',
  'label',
  'caption_lab',
  'translate',
];

void main() {
  setUpAll(() {
    media = Directory.systemTemp.createTempSync('cc-studio-hub-wiring-');
    File(p.join(media.path, 'clip.mp4')).writeAsBytesSync([0]);
    File(p.join(media.path, 'song.wav')).writeAsBytesSync([0]);
  });
  tearDownAll(() => media.deleteSync(recursive: true));

  testWidgets('the dock opens Studio tools listing every tool', (tester) async {
    await _pumpEditor(tester, filesExist: true);
    await _tapKey(tester, 'dock_primary_studio_tools');
    expect(find.byType(StudioToolsSheet), findsOneWidget);
    for (final id in _toolIds) {
      final tile = find.byKey(ValueKey('studio_tool_$id'));
      await tester.scrollUntilVisible(
        tile,
        80,
        scrollable: find
            .descendant(
              of: find.byType(StudioToolsSheet),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(tile, findsOneWidget, reason: id);
    }
    expect(tester.takeException(), isNull);
    await _closeEditor(tester);
  });

  for (final selection in [null, 'song', 'clip']) {
    for (final id in _toolIds) {
      testWidgets('Studio tool $id with ${selection ?? 'nothing'} selected '
          'opens or explains without crashing', (tester) async {
        final container = await _pumpEditor(tester, filesExist: true);
        if (selection != null) {
          container.read(editorProvider.notifier).selectClip(selection);
          await tester.pumpAndSettle();
        }
        await _tapKey(tester, 'dock_primary_studio_tools');
        final tile = find.byKey(ValueKey('studio_tool_$id'));
        await tester.scrollUntilVisible(
          tile,
          80,
          scrollable: find
              .descendant(
                of: find.byType(StudioToolsSheet),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.tap(tile);
        await tester.pump();
        await _settleIo(tester, () => false);
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(StudioToolsSheet), findsNothing);
        expect(tester.takeException(), isNull);
        await _closeEditor(tester);
      });
    }
  }
}
