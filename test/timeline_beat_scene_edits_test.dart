import 'dart:ui';

import 'package:caption_craft/features/auth/providers/auth_provider.dart';
import 'package:caption_craft/features/editor/models/subtitle_entry.dart';
import 'package:caption_craft/features/editor/models/subtitle_style_model.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/providers/editor_provider.dart';
import 'package:caption_craft/features/editor/providers/subtitle_provider.dart';
import 'package:caption_craft/features/editor/services/timeline_beat_scene_edits.dart';
import 'package:caption_craft/features/editor/services/timeline_editor_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

TimelineClip video(
  String id,
  String track,
  num start,
  num end, {
  TimelineTrackType type = TimelineTrackType.video,
  num sourceStart = 0,
  String? linkedClipId,
  bool embeddedAudioSeparated = false,
}) => TimelineClip(
  id: id,
  trackId: track,
  type: type,
  label: id,
  startTime: s(start),
  endTime: s(end),
  sourceStartTime: s(sourceStart),
  sourceDuration: s(end - start),
  linkedClipId: linkedClipId,
  embeddedAudioSeparated: embeddedAudioSeparated,
);

final music = TimelineClip(
  id: 'music',
  trackId: 'music-track',
  type: TimelineTrackType.audio,
  label: 'Song',
  startTime: s(0),
  endTime: s(20),
  sourceDuration: s(20),
);

EditorTimeline fixture({
  bool lockBase = false,
  bool lockOverlay = false,
  List<TimelineMarker> markers = const [],
}) => EditorTimeline(
  markers: markers,
  tracks: [
    TimelineTrack(
      id: 'base',
      name: 'Base',
      type: TimelineTrackType.video,
      section: TimelineTrackSection.baseVideo,
      isLocked: lockBase,
      clips: [
        video(
          'a',
          'base',
          0,
          6,
          linkedClipId: 'a-audio',
          embeddedAudioSeparated: true,
        ),
        video('b', 'base', 6, 12),
        video('c', 'base', 25, 30),
      ],
    ),
    TimelineTrack(
      id: 'overlay',
      name: 'Overlay',
      type: TimelineTrackType.video,
      section: TimelineTrackSection.overlay,
      isLocked: lockOverlay,
      clips: [
        video('photo', 'overlay', 2, 8, type: TimelineTrackType.image),
        video('sticker', 'overlay', 9, 11, type: TimelineTrackType.sticker),
      ],
    ),
    TimelineTrack(
      id: 'a-audio-track',
      name: 'Cam audio',
      type: TimelineTrackType.audio,
      section: TimelineTrackSection.audio,
      clips: [
        TimelineClip(
          id: 'a-audio',
          trackId: 'a-audio-track',
          type: TimelineTrackType.audio,
          label: 'a audio',
          startTime: s(0),
          endTime: s(6),
          sourceDuration: s(6),
          linkedClipId: 'a',
          separatedFromClipId: 'a',
        ),
      ],
    ),
    TimelineTrack(
      id: 'music-track',
      name: 'Music',
      type: TimelineTrackType.audio,
      section: TimelineTrackSection.audio,
      clips: [music],
    ),
  ],
);

TimelineClip? find(EditorTimeline timeline, String id) => timeline.tracks
    .expand((track) => track.clips)
    .where((clip) => clip.id == id)
    .firstOrNull;

List<TimelineClip> clipsOn(EditorTimeline timeline, String trackId) =>
    timeline.tracks.firstWhere((track) => track.id == trackId).clips;

({
  ProviderContainer container,
  EditorNotifier editor,
  TimelineEditorController controller,
})
harness(EditorTimeline timeline) {
  final container = ProviderContainer(
    overrides: [currentUserProvider.overrideWithValue(null)],
  );
  addTearDown(container.dispose);
  final editor = container.read(editorProvider.notifier);
  final subtitles = container.read(subtitleProvider.notifier);
  editor.loadProject(
    videoPath: 'missing.mp4',
    projectId: 'beats',
    projectName: 'Beats',
    timeline: timeline,
  );
  final controller = TimelineEditorController(
    editor: editor,
    subtitles: subtitles,
    playheadPosition: () => Duration.zero,
  );
  addTearDown(controller.dispose);
  return (container: container, editor: editor, controller: controller);
}

void main() {
  group('beat markers', () {
    test('replace only the beat markers inside the clip range', () {
      final timeline = fixture(
        markers: [
          TimelineMarker(
            id: 'old-in',
            position: s(3),
            label: 'Beat 1',
            type: TimelineMarkerType.beat,
          ),
          TimelineMarker(
            id: 'old-out',
            position: s(25),
            label: 'Beat 9',
            type: TimelineMarkerType.beat,
          ),
          TimelineMarker(id: 'chapter', position: s(4), label: 'Intro'),
        ],
      );
      final next = TimelineBeatSceneEdits.replaceBeatMarkers(
        timeline,
        from: s(0),
        to: s(20),
        beats: [s(1), s(1.5), s(2)],
      );
      expect(next.markers.map((marker) => marker.id), contains('old-out'));
      expect(next.markers.map((marker) => marker.id), contains('chapter'));
      expect(
        next.markers.map((marker) => marker.id),
        isNot(contains('old-in')),
      );
      final beats = next.markers
          .where(
            (marker) =>
                marker.type == TimelineMarkerType.beat &&
                marker.position < s(20),
          )
          .toList();
      expect(beats.map((marker) => marker.position), [s(1), s(1.5), s(2)]);
      expect(beats.first.label, 'Beat 1');
      expect(beats.first.color, const Color(0xFF67E8F9));
      // Sorted by time.
      final positions = next.markers.map((marker) => marker.position).toList();
      expect(positions, [...positions]..sort());
    });

    test('adding markers is one undo step', () {
      final h = harness(fixture());
      h.editor.setTimeline(
        TimelineBeatSceneEdits.replaceBeatMarkers(
          h.container.read(editorProvider).timeline,
          from: s(0),
          to: s(20),
          beats: [s(1), s(2)],
        ),
      );
      expect(h.container.read(editorProvider).timeline.markers, hasLength(2));
      h.editor.undo();
      expect(h.container.read(editorProvider).timeline.markers, isEmpty);
    });
  });

  group('split points', () {
    test('keep pieces at least the minimum long', () {
      final clip = video('x', 'base', 10, 12);
      expect(
        TimelineBeatSceneEdits.splitPointsFor(clip, [
          s(9),
          s(10),
          s(10.05),
          s(10.5),
          s(10.55),
          s(11),
          s(11.95),
          s(12),
        ], minimumPiece: s(0.1)),
        [s(10.5), s(11)],
      );
    });

    test('minimum piece is two frames, never below the split floor', () {
      expect(TimelineBeatSceneEdits.minimumPiece(30), s(0.1));
      expect(
        TimelineBeatSceneEdits.minimumPiece(12),
        const Duration(microseconds: 166667),
      );
    });
  });

  group('cut to beats plan', () {
    final beats = [for (var i = 1; i < 20; i++) s(i)];

    test('without a selection cuts the base video clips under the music', () {
      final plan = TimelineBeatSceneEdits.planBeatCuts(
        timeline: fixture(),
        music: music,
        beats: beats,
        selectedClipIds: {'music'},
      );
      expect(plan.error, isNull);
      expect(plan.usedSelection, isFalse);
      expect(plan.splits.keys, unorderedEquals(['a', 'b']));
      expect(plan.splits['a'], [s(1), s(2), s(3), s(4), s(5)]);
      expect(plan.splits['b'], [s(7), s(8), s(9), s(10), s(11)]);
      expect(plan.cutCount, 10);
    });

    test('with selected visual clips cuts only those', () {
      final plan = TimelineBeatSceneEdits.planBeatCuts(
        timeline: fixture(),
        music: music,
        beats: beats,
        selectedClipIds: {'music', 'photo', 'sticker', 'a-audio'},
      );
      expect(plan.usedSelection, isTrue);
      // Stickers are not video or image; audio is never cut.
      expect(plan.splits.keys, ['photo']);
      expect(plan.splits['photo'], [s(3), s(4), s(5), s(6), s(7)]);
    });

    test('never cuts the video whose audio is the music', () {
      final timeline = fixture();
      final aAudio = find(timeline, 'a-audio')!;
      final plan = TimelineBeatSceneEdits.planBeatCuts(
        timeline: timeline,
        music: aAudio,
        beats: [s(1), s(2), s(3)],
        selectedClipIds: {'a-audio'},
      );
      expect(plan.splits.containsKey('a'), isFalse);
    });

    test('locked tracks are left alone and counted', () {
      final plan = TimelineBeatSceneEdits.planBeatCuts(
        timeline: fixture(lockOverlay: true),
        music: music,
        beats: beats,
        selectedClipIds: {'photo', 'b'},
      );
      expect(plan.splits.keys, ['b']);
      expect(plan.lockedClips, 1);
    });

    test('everything locked gives a readable error', () {
      final plan = TimelineBeatSceneEdits.planBeatCuts(
        timeline: fixture(lockBase: true),
        music: music,
        beats: beats,
        selectedClipIds: const {},
      );
      expect(plan.splits, isEmpty);
      expect(plan.error, contains('locked'));
    });

    test('nothing to cut gives a readable error', () {
      final plan = TimelineBeatSceneEdits.planBeatCuts(
        timeline: fixture(),
        music: music,
        beats: [s(25.5)],
        selectedClipIds: const {},
      );
      expect(plan.splits, isEmpty);
      expect(plan.error, isNotNull);
    });

    test('beats that would leave a sliver are skipped', () {
      final plan = TimelineBeatSceneEdits.planBeatCuts(
        timeline: fixture(),
        music: music,
        beats: [s(0.02), s(3), s(3.04), s(5.98), s(6.03), s(9)],
        selectedClipIds: const {},
      );
      expect(plan.splits['a'], [s(3)]);
      expect(plan.splits['b'], [s(9)]);
    });
  });

  group('applying splits', () {
    test('cuts every clip at every point as one undo step, with separated '
        'audio following its video', () {
      final h = harness(fixture());
      final plan = TimelineBeatSceneEdits.planBeatCuts(
        timeline: h.container.read(editorProvider).timeline,
        music: music,
        beats: [s(2), s(4), s(8)],
        selectedClipIds: const {},
      );
      final done = TimelineBeatSceneEdits.applySplits(
        plan.splits,
        editor: h.editor,
        controller: h.controller,
      );
      expect(done, 3);
      final timeline = h.container.read(editorProvider).timeline;
      expect(
        clipsOn(timeline, 'base').map((clip) => (clip.startTime, clip.endTime)),
        [
          (s(0), s(2)),
          (s(2), s(4)),
          (s(4), s(6)),
          (s(6), s(8)),
          (s(8), s(12)),
          (s(25), s(30)),
        ],
      );
      // Source timing follows the cut.
      final pieces = clipsOn(timeline, 'base');
      expect(pieces[1].sourceStartTime, s(2));
      expect(pieces[1].sourceDuration, s(2));
      // The separated audio of "a" was split with it.
      expect(
        clipsOn(
          timeline,
          'a-audio-track',
        ).map((clip) => (clip.startTime, clip.endTime)),
        [(s(0), s(2)), (s(2), s(4)), (s(4), s(6))],
      );
      // The music itself is untouched.
      expect(clipsOn(timeline, 'music-track'), hasLength(1));

      expect(h.container.read(editorProvider).canUndo, isTrue);
      h.editor.undo();
      final restored = h.container.read(editorProvider).timeline;
      expect(clipsOn(restored, 'base'), hasLength(3));
      expect(clipsOn(restored, 'a-audio-track'), hasLength(1));
      expect(h.container.read(editorProvider).canUndo, isFalse);
      h.editor.redo();
      expect(
        clipsOn(h.container.read(editorProvider).timeline, 'base'),
        hasLength(6),
      );
    });

    test('captions linked to a cut clip split with it and undo together', () {
      final cue = SubtitleEntry(
        id: 'cue',
        startTime: s(7),
        endTime: s(9),
        text: 'hello there',
      );
      final container = ProviderContainer(
        overrides: [currentUserProvider.overrideWithValue(null)],
      );
      addTearDown(container.dispose);
      final editor = container.read(editorProvider.notifier);
      final subtitles = container.read(subtitleProvider.notifier);
      subtitles.loadSubtitles([cue]);
      final base = fixture().mergeSubtitleEntries(
        subtitles: [cue],
        globalStyle: const SubtitleStyleModel(),
      );
      // Link the caption to clip "b".
      final linked = base.copyWith(
        tracks: [
          for (final track in base.tracks)
            track.copyWith(
              clips: [
                for (final clip in track.clips)
                  clip.type == TimelineTrackType.subtitle
                      ? clip.copyWith(linkedClipId: 'b')
                      : clip,
              ],
            ),
        ],
      );
      editor.loadProject(
        videoPath: 'missing.mp4',
        projectId: 'beats',
        projectName: 'Beats',
        timeline: linked,
      );
      final controller = TimelineEditorController(
        editor: editor,
        subtitles: subtitles,
        playheadPosition: () => Duration.zero,
      );
      addTearDown(controller.dispose);

      final done = TimelineBeatSceneEdits.applySplits(
        {
          'b': [s(8), s(10)],
        },
        editor: editor,
        controller: controller,
      );
      expect(done, 2);
      expect(container.read(subtitleProvider).entries, hasLength(2));
      expect(
        container.read(editorProvider).timeline.subtitleEntries,
        hasLength(2),
      );

      editor.undo();
      expect(container.read(subtitleProvider).entries, hasLength(1));
      expect(
        container.read(editorProvider).timeline.subtitleEntries.single.endTime,
        s(9),
      );
      expect(
        clipsOn(container.read(editorProvider).timeline, 'base'),
        hasLength(3),
      );
      expect(container.read(editorProvider).canUndo, isFalse);
    });

    test('splitting a clip at its scenes takes its separated audio along '
        'and undoes in one step', () {
      final h = harness(fixture());
      final clip = find(h.container.read(editorProvider).timeline, 'a')!;
      final points = TimelineBeatSceneEdits.splitPointsFor(clip, [
        s(1.5),
        s(4.25),
      ], minimumPiece: TimelineBeatSceneEdits.minimumPiece(30));
      final done = TimelineBeatSceneEdits.applySplits(
        {clip.id: points},
        editor: h.editor,
        controller: h.controller,
      );
      expect(done, 2);
      final timeline = h.container.read(editorProvider).timeline;
      final pieces = clipsOn(timeline, 'base').where((c) => c.endTime <= s(6));
      expect(pieces.map((c) => (c.startTime, c.endTime)), [
        (s(0), s(1.5)),
        (s(1.5), s(4.25)),
        (s(4.25), s(6)),
      ]);
      final audio = clipsOn(timeline, 'a-audio-track');
      expect(audio.map((c) => (c.startTime, c.endTime)), [
        (s(0), s(1.5)),
        (s(1.5), s(4.25)),
        (s(4.25), s(6)),
      ]);
      // Each audio piece stays linked to its own video piece.
      for (final piece in audio.skip(1)) {
        expect(pieces.map((c) => c.id), contains(piece.separatedFromClipId));
      }
      h.editor.undo();
      expect(
        clipsOn(h.container.read(editorProvider).timeline, 'base'),
        hasLength(3),
      );
      expect(h.container.read(editorProvider).canUndo, isFalse);
    });

    test('an empty plan changes nothing and records no history', () {
      final h = harness(fixture());
      final done = TimelineBeatSceneEdits.applySplits(
        const {},
        editor: h.editor,
        controller: h.controller,
      );
      expect(done, 0);
      expect(h.container.read(editorProvider).canUndo, isFalse);
    });
  });
}
