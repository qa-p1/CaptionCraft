import 'package:caption_craft/features/auth/providers/auth_provider.dart';
import 'package:caption_craft/features/editor/models/editor_effect_models.dart';
import 'package:caption_craft/features/editor/models/subtitle_entry.dart';
import 'package:caption_craft/features/editor/models/subtitle_style_model.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/models/word_timing.dart';
import 'package:caption_craft/features/editor/providers/editor_provider.dart';
import 'package:caption_craft/features/editor/providers/subtitle_provider.dart';
import 'package:caption_craft/features/editor/services/timeline_audio_sync.dart';
import 'package:caption_craft/features/editor/services/timeline_editor_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

void main() {
  // Camera A on the base track is the reference. Camera B sits on an overlay
  // track with its audio separated onto an audio track and a caption linked
  // to it. A separate field recorder is on another audio track.
  final camA = TimelineClip(
    id: 'camA',
    trackId: 'base',
    type: TimelineTrackType.video,
    label: 'Cam A',
    startTime: s(2),
    endTime: s(32),
    sourceDuration: s(30),
  );
  final camB = TimelineClip(
    id: 'camB',
    trackId: 'overlay',
    type: TimelineTrackType.video,
    label: 'Cam B',
    startTime: s(10),
    endTime: s(30),
    sourceStartTime: s(5),
    sourceDuration: s(20),
    linkedClipId: 'camB-audio',
    embeddedAudioSeparated: true,
  );
  final camBAudio = TimelineClip(
    id: 'camB-audio',
    trackId: 'b-audio',
    type: TimelineTrackType.audio,
    label: 'Cam B audio',
    startTime: s(10),
    endTime: s(30),
    sourceStartTime: s(5),
    sourceDuration: s(20),
    linkedClipId: 'camB',
    separatedFromClipId: 'camB',
  );
  final recorder = TimelineClip(
    id: 'rec',
    trackId: 'rec-track',
    type: TimelineTrackType.audio,
    label: 'Recorder',
    startTime: s(0),
    endTime: s(25),
    sourceDuration: s(25),
  );
  final music = TimelineClip(
    id: 'music',
    trackId: 'b-audio',
    type: TimelineTrackType.audio,
    label: 'Music bed',
    startTime: s(31),
    endTime: s(40),
    sourceDuration: s(9),
  );
  final caption = SubtitleEntry(
    id: 'cue',
    startTime: s(12),
    endTime: s(14),
    text: 'hello',
    words: [WordTiming(word: 'hello', startTime: s(12), endTime: s(13))],
  );

  EditorTimeline fixture({
    bool lockB = false,
    List<TimelineClip> extraOnBAudio = const [],
  }) {
    final timeline =
        EditorTimeline(
          tracks: [
            TimelineTrack(
              id: 'base',
              name: 'Video',
              type: TimelineTrackType.video,
              section: TimelineTrackSection.baseVideo,
              clips: [camA],
            ),
            TimelineTrack(
              id: 'overlay',
              name: 'Overlay 1',
              type: TimelineTrackType.video,
              section: TimelineTrackSection.overlay,
              isLocked: lockB,
              clips: [camB],
            ),
            TimelineTrack(
              id: 'b-audio',
              name: 'Cam B audio',
              type: TimelineTrackType.audio,
              section: TimelineTrackSection.audio,
              clips: [camBAudio, music, ...extraOnBAudio],
            ),
            TimelineTrack(
              id: 'rec-track',
              name: 'Recorder',
              type: TimelineTrackType.audio,
              section: TimelineTrackSection.audio,
              clips: [recorder],
            ),
          ],
        ).mergeSubtitleEntries(
          subtitles: [caption],
          globalStyle: const SubtitleStyleModel(),
        );
    // Link the caption to Cam B like generated captions are.
    return timeline.copyWith(
      tracks: timeline.tracks.map((track) {
        if (track.type != TimelineTrackType.subtitle) return track;
        return track.copyWith(
          clips: track.clips
              .map((clip) => clip.copyWith(linkedClipId: 'camB'))
              .toList(),
        );
      }).toList(),
    );
  }

  TimelineClip clipIn(EditorTimeline timeline, String id) => timeline.tracks
      .expand((track) => track.clips)
      .firstWhere((clip) => clip.id == id);

  group('selection', () {
    test('picks the base-track clip as reference and folds separated audio '
        'into its video', () {
      final selection = TimelineAudioSync.resolveSelection(fixture(), [
        'rec',
        'camB-audio',
        'camB',
        'camA',
      ]);
      expect(selection.error, isNull);
      expect(selection.reference!.id, 'camA');
      expect(selection.clips.map((clip) => clip.id), ['camA', 'camB', 'rec']);
    });

    test('needs at least two clips with audio', () {
      final selection = TimelineAudioSync.resolveSelection(fixture(), [
        'camB',
        'camB-audio',
      ]);
      expect(selection.error, contains('two or more'));
    });

    test('refuses two clips on the same track', () {
      final selection = TimelineAudioSync.resolveSelection(fixture(), [
        'camB-audio',
        'music',
      ]);
      expect(selection.error, contains('own track'));
    });

    test('refuses reversed clips and mismatched speeds', () {
      final reversed = fixture().copyWith(
        tracks: fixture().tracks
            .map(
              (track) => track.copyWith(
                clips: track.clips
                    .map(
                      (clip) => clip.id == 'rec'
                          ? clip.copyWith(isReversed: true)
                          : clip,
                    )
                    .toList(),
              ),
            )
            .toList(),
      );
      expect(
        TimelineAudioSync.resolveSelection(reversed, ['camA', 'rec']).error,
        contains('reversed'),
      );
      final faster = fixture().copyWith(
        tracks: fixture().tracks
            .map(
              (track) => track.copyWith(
                clips: track.clips
                    .map(
                      (clip) => clip.id == 'rec'
                          ? clip.copyWith(playbackRate: 2, endTime: s(12.5))
                          : clip,
                    )
                    .toList(),
              ),
            )
            .toList(),
      );
      expect(
        TimelineAudioSync.resolveSelection(faster, ['camA', 'rec']).error,
        contains('same speed'),
      );
    });
  });

  test('target start maps the source offset through the playback rate', () {
    final reference = camA.copyWith(playbackRate: 2);
    final other = recorder.copyWith(playbackRate: 2);
    expect(
      TimelineAudioSync.targetStart(
        reference: reference,
        clip: other,
        offset: s(3),
      ),
      s(3.5),
    );
  });

  test('moves a clip with its separated audio and linked captions', () {
    final result = TimelineAudioSync.apply(
      timeline: fixture(),
      entries: [caption],
      starts: {'camB': s(8.5)},
    );
    expect(result.succeeded, isTrue, reason: result.error);
    final timeline = result.timeline!;
    expect(clipIn(timeline, 'camB').startTime, s(8.5));
    expect(clipIn(timeline, 'camB').endTime, s(28.5));
    expect(clipIn(timeline, 'camB').sourceStartTime, s(5));
    expect(clipIn(timeline, 'camB-audio').startTime, s(8.5));
    expect(clipIn(timeline, 'music').startTime, s(31));
    expect(clipIn(timeline, 'camA').startTime, s(2));
    final cue = result.entries!.single;
    expect((cue.startTime, cue.endTime), (s(10.5), s(12.5)));
    expect(cue.words!.single.startTime, s(10.5));
    expect(timeline.subtitleEntries.single.startTime, s(10.5));
  });

  test('a clip in the way blocks the move and is named', () {
    final blocker = TimelineClip(
      id: 'sfx',
      trackId: 'b-audio',
      type: TimelineTrackType.audio,
      label: 'Door slam',
      startTime: s(7),
      endTime: s(9),
      sourceDuration: s(2),
    );
    final result = TimelineAudioSync.apply(
      timeline: fixture(extraOnBAudio: [blocker]),
      entries: [caption],
      starts: {'camB': s(8.5)},
    );
    expect(result.succeeded, isFalse);
    expect(result.error, contains('"Door slam"'));
    expect(result.error, contains('Cam B audio'));
  });

  test('a locked track is never moved', () {
    final result = TimelineAudioSync.apply(
      timeline: fixture(lockB: true),
      entries: [caption],
      starts: {'camB': s(8.5)},
    );
    expect(result.succeeded, isFalse);
    expect(result.error, contains('Unlock "Overlay 1"'));
  });

  test('refuses to move a clip before the start of the timeline', () {
    final result = TimelineAudioSync.apply(
      timeline: fixture(),
      entries: [caption],
      starts: {'rec': s(-1.25)},
    );
    expect(result.succeeded, isFalse);
    expect(result.error, contains('before the start'));
  });

  test('grouped clips move together', () {
    final base = fixture();
    final group = TimelineGroup(id: 'g', name: 'Ramp', clipIds: ['rec']);
    final sfx = TimelineClip(
      id: 'tail',
      trackId: 'rec-track',
      type: TimelineTrackType.audio,
      label: 'Recorder tail',
      startTime: s(25),
      endTime: s(30),
      sourceDuration: s(5),
      groupId: 'g',
    );
    final timeline = base.copyWith(
      groups: [
        group.copyWith(clipIds: ['rec', 'tail']),
      ],
      tracks: base.tracks
          .map(
            (track) => track.id == 'rec-track'
                ? track.copyWith(
                    clips: [
                      recorder.copyWith(groupId: 'g'),
                      sfx,
                    ],
                  )
                : track,
          )
          .toList(),
    );
    final result = TimelineAudioSync.apply(
      timeline: timeline,
      entries: [caption],
      starts: {'rec': s(1)},
    );
    expect(result.succeeded, isTrue, reason: result.error);
    expect(clipIn(result.timeline!, 'rec').startTime, s(1));
    expect(clipIn(result.timeline!, 'tail').startTime, s(26));
  });

  test('a clip linked to the reference cannot be moved on its own', () {
    final result = TimelineAudioSync.apply(
      timeline: fixture(),
      entries: [caption],
      starts: {'camB': s(9), 'camB-audio': s(11)},
    );
    expect(result.succeeded, isFalse);
    expect(result.error, contains('linked'));
  });

  test('nothing linked to the reference may move', () {
    final result = TimelineAudioSync.apply(
      timeline: fixture(),
      entries: [caption],
      starts: {'camB-audio': s(9)},
      referenceId: 'camB',
    );
    expect(result.succeeded, isFalse);
    expect(result.error, contains('reference'));
  });

  test('clips already in sync change nothing', () {
    final timeline = fixture();
    final result = TimelineAudioSync.apply(
      timeline: timeline,
      entries: [caption],
      starts: {'camB': s(10)},
    );
    expect(result.succeeded, isTrue);
    expect(result.movedClipIds, isEmpty);
    expect(identical(result.timeline, timeline), isTrue);
  });

  test('the controller applies the sync as one undo step', () {
    final container = ProviderContainer(
      overrides: [currentUserProvider.overrideWithValue(null)],
    );
    addTearDown(container.dispose);
    final editor = container.read(editorProvider.notifier);
    final subtitles = container.read(subtitleProvider.notifier);
    subtitles.loadSubtitles([caption]);
    editor.loadProject(
      videoPath: 'missing.mp4',
      projectId: 'sync',
      projectName: 'Sync',
      timeline: fixture(),
    );
    final controller = TimelineEditorController(
      editor: editor,
      subtitles: subtitles,
      playheadPosition: () => Duration.zero,
    );
    addTearDown(controller.dispose);

    final result = controller.applyAudioSync({'camB': s(8.5), 'rec': s(3)});
    expect(result.succeeded, isTrue, reason: result.error);
    final timeline = container.read(editorProvider).timeline;
    expect(clipIn(timeline, 'camB').startTime, s(8.5));
    expect(clipIn(timeline, 'rec').startTime, s(3));
    expect(container.read(subtitleProvider).entries.single.startTime, s(10.5));

    editor.undo();
    final restored = container.read(editorProvider).timeline;
    expect(clipIn(restored, 'camB').startTime, s(10));
    expect(clipIn(restored, 'rec').startTime, s(0));
    expect(container.read(subtitleProvider).entries.single.startTime, s(12));
  });
}
