import 'package:caption_craft/features/auth/providers/auth_provider.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/providers/editor_provider.dart';
import 'package:caption_craft/features/editor/widgets/timeline_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

void main() {
  late ProviderContainer container;

  TimelineClip video(String id, num start, num end) => TimelineClip(
    id: id,
    trackId: 'base',
    type: TimelineTrackType.video,
    label: id,
    assetId: 'media',
    startTime: s(start),
    endTime: s(end),
    sourceStartTime: s(10 + start),
    sourceDuration: s(end - start),
  );

  Future<void> pumpTimeline(WidgetTester tester, TimelineTrimMode mode) async {
    await tester.binding.setSurfaceSize(const Size(900, 420));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    container = ProviderContainer(
      overrides: [currentUserProvider.overrideWithValue(null)],
    );
    addTearDown(container.dispose);
    final editor = container.read(editorProvider.notifier);
    editor.loadProject(
      videoPath: 'missing.mp4',
      projectId: 'trim-modes',
      projectName: 'Trim modes',
      timeline: EditorTimeline(
        assets: [
          EditorAssetReference(
            id: 'media',
            type: EditorAssetType.video,
            label: 'Media',
            metadata: const {'durationMs': 60000},
          ),
        ],
        tracks: [
          TimelineTrack(
            id: 'base',
            name: 'Video',
            type: TimelineTrackType.video,
            section: TimelineTrackSection.baseVideo,
            clips: [video('a', 0, 2), video('b', 2, 4), video('c', 4, 6)],
          ),
          TimelineTrack(
            id: 'titles',
            name: 'Titles',
            type: TimelineTrackType.text,
            section: TimelineTrackSection.textSubtitle,
            clips: [
              TimelineClip(
                id: 'title',
                trackId: 'titles',
                type: TimelineTrackType.text,
                label: 'Title',
                text: 'Title',
                startTime: s(4.5),
                endTime: s(5.5),
              ),
            ],
          ),
        ],
        workspaceSettings: TimelineWorkspaceSettings(
          trimMode: mode,
          snapping: const TimelineSnapSettings(enabled: false),
        ),
      ),
    );
    editor
      ..selectTrack('base')
      ..selectClip('b');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          home: const Scaffold(body: TimelinePanel()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  TimelineClip clip(String id) => container
      .read(editorProvider)
      .timeline
      .tracks
      .expand((track) => track.clips)
      .firstWhere((clip) => clip.id == id);

  /// Clip b is two seconds long; its trim handles sit on its edges.
  double pixelsPerSecond(WidgetTester tester) =>
      (tester.getCenter(find.byKey(const ValueKey('timeline_trim_end_b'))).dx -
          tester
              .getCenter(find.byKey(const ValueKey('timeline_trim_start_b')))
              .dx) /
      2;

  Future<void> drag(WidgetTester tester, Finder target, double dx) async {
    final gesture = await tester.startGesture(tester.getCenter(target));
    await tester.pump(
      timelineEditHoldDurationForTesting + const Duration(milliseconds: 20),
    );
    for (var step = 0; step < 4; step++) {
      await gesture.moveBy(Offset(dx / 4, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('standard trim cannot push into the next clip', (tester) async {
    await pumpTimeline(tester, TimelineTrimMode.standard);
    final pps = pixelsPerSecond(tester);
    await drag(
      tester,
      find.byKey(const ValueKey('timeline_trim_end_b')),
      pps * 0.5,
    );
    expect(clip('b').endTime, s(4));
    expect(clip('c').startTime, s(4));
  });

  testWidgets('ripple trim pushes later clips and synced titles', (
    tester,
  ) async {
    await pumpTimeline(tester, TimelineTrimMode.ripple);
    final pps = pixelsPerSecond(tester);
    await drag(
      tester,
      find.byKey(const ValueKey('timeline_trim_end_b')),
      pps * 0.5,
    );
    final grown = clip('b').endTime - s(4);
    expect(grown, greaterThan(s(0.3)));
    expect(
      clip('c').startTime,
      clip('b').endTime,
      reason: 'No gap, no overlap.',
    );
    expect(clip('c').endTime, s(6) + grown);
    expect(clip('title').startTime, s(4.5) + grown);
    expect(clip('b').sourceDuration, clip('b').duration);
  });

  testWidgets('ripple trim on a start edge keeps the clip in place', (
    tester,
  ) async {
    await pumpTimeline(tester, TimelineTrimMode.ripple);
    final pps = pixelsPerSecond(tester);
    await drag(
      tester,
      find.byKey(const ValueKey('timeline_trim_start_b')),
      pps * 0.5,
    );
    final cut = s(4) - clip('b').endTime;
    expect(cut, greaterThan(s(0.3)));
    expect(clip('b').startTime, s(2));
    expect(clip('b').sourceStartTime, s(12) + cut, reason: 'The head is gone.');
    expect(clip('c').startTime, clip('b').endTime);
    expect(clip('title').startTime, s(4.5) - cut);
  });

  testWidgets('roll moves the cut and keeps the total length', (tester) async {
    await pumpTimeline(tester, TimelineTrimMode.roll);
    final pps = pixelsPerSecond(tester);
    await drag(
      tester,
      find.byKey(const ValueKey('timeline_trim_end_b')),
      pps * 0.5,
    );
    final moved = clip('b').endTime - s(4);
    expect(moved, greaterThan(s(0.3)));
    expect(clip('c').startTime, clip('b').endTime);
    expect(clip('c').endTime, s(6), reason: 'Total length is unchanged.');
    expect(clip('c').sourceStartTime, s(14) + moved);
    expect(clip('title').startTime, s(4.5), reason: 'Nothing else moves.');
  });

  testWidgets('slide moves a clip between its neighbours', (tester) async {
    await pumpTimeline(tester, TimelineTrimMode.slide);
    final pps = pixelsPerSecond(tester);
    await drag(
      tester,
      find.byKey(const ValueKey('timeline_clip_b')),
      pps * 0.5,
    );
    final moved = clip('b').startTime - s(2);
    expect(moved, greaterThan(s(0.3)));
    expect(clip('b').duration, s(2), reason: 'The clip keeps its length.');
    expect(clip('b').sourceStartTime, s(12), reason: 'And its content.');
    expect(clip('a').endTime, clip('b').startTime);
    expect(clip('c').startTime, clip('b').endTime);
    expect(clip('c').endTime, s(6));
  });

  testWidgets('the toolbar switches trim mode', (tester) async {
    await pumpTimeline(tester, TimelineTrimMode.standard);
    await tester.tap(find.byKey(const ValueKey('timeline_trim_mode')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('timeline_trim_mode_roll')));
    await tester.pumpAndSettle();
    expect(
      container.read(editorProvider).timeline.workspaceSettings.trimMode,
      TimelineTrimMode.roll,
    );
  });

  testWidgets('the track menu turns sync lock off and on', (tester) async {
    await pumpTimeline(tester, TimelineTrimMode.standard);
    bool synced() => container
        .read(editorProvider)
        .timeline
        .tracks
        .firstWhere((track) => track.id == 'titles')
        .syncLocked;
    Future<void> openMenu() async {
      final label = find.byKey(const ValueKey('timeline_track_titles'));
      tester.widget<GestureDetector>(label).onTap?.call();
      await tester.pump();
      tester.widget<GestureDetector>(label).onTap?.call();
      await tester.pumpAndSettle();
    }

    expect(synced(), isTrue);
    await openMenu();
    await tester.tap(find.byKey(const ValueKey('track_menu_sync_lock')));
    await tester.pumpAndSettle();
    expect(synced(), isFalse);
    await openMenu();
    await tester.tap(find.byKey(const ValueKey('track_menu_sync_lock')));
    await tester.pumpAndSettle();
    expect(synced(), isTrue);
    expect(tester.takeException(), isNull);
  });
}
