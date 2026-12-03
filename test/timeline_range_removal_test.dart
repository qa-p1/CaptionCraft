import 'package:caption_craft/features/auth/providers/auth_provider.dart';
import 'package:caption_craft/features/editor/models/subtitle_entry.dart';
import 'package:caption_craft/features/editor/models/subtitle_style_model.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/models/word_timing.dart';
import 'package:caption_craft/features/editor/providers/editor_provider.dart';
import 'package:caption_craft/features/editor/providers/subtitle_provider.dart';
import 'package:caption_craft/features/editor/services/timeline_editor_controller.dart';
import 'package:caption_craft/features/editor/services/timeline_range_removal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

TimelineSpan span(num start, num end) => TimelineSpan(s(start), s(end));

void main() {
  final video = TimelineClip(
    id: 'video',
    trackId: 'base',
    type: TimelineTrackType.video,
    label: 'Talking head',
    startTime: Duration.zero,
    endTime: s(10),
    sourceStartTime: s(20),
    sourceDuration: s(10),
    assetId: 'asset',
    embeddedAudioSeparated: true,
    linkedClipId: 'audio',
  );
  final audio = TimelineClip(
    id: 'audio',
    trackId: 'voice',
    type: TimelineTrackType.audio,
    label: 'Talking head audio',
    startTime: Duration.zero,
    endTime: s(10),
    sourceStartTime: s(20),
    sourceDuration: s(10),
    assetId: 'asset',
    linkedClipId: 'video',
    separatedFromClipId: 'video',
  );
  final music = TimelineClip(
    id: 'music',
    trackId: 'music-track',
    type: TimelineTrackType.audio,
    label: 'Music',
    startTime: s(6),
    endTime: s(6.5),
    sourceDuration: s(30),
  );
  final caption = SubtitleEntry(
    id: 'cue',
    startTime: s(2),
    endTime: s(4),
    text: 'hello there friend',
    words: [
      WordTiming(word: 'hello', startTime: s(2), endTime: s(2.5)),
      WordTiming(word: 'there', startTime: s(2.6), endTime: s(3)),
      WordTiming(word: 'friend', startTime: s(3.2), endTime: s(4)),
    ],
  );

  EditorTimeline fixture({bool lockMusic = false}) =>
      EditorTimeline(
        tracks: [
          TimelineTrack(
            id: 'base',
            name: 'Video',
            type: TimelineTrackType.video,
            section: TimelineTrackSection.baseVideo,
            clips: [video],
          ),
          TimelineTrack(
            id: 'voice',
            name: 'Voice',
            type: TimelineTrackType.audio,
            section: TimelineTrackSection.audio,
            clips: [audio],
          ),
          TimelineTrack(
            id: 'music-track',
            name: 'Music',
            type: TimelineTrackType.audio,
            section: TimelineTrackSection.audio,
            isLocked: lockMusic,
            clips: [music],
          ),
        ],
        markers: [
          TimelineMarker(id: 'inside', position: s(1.5), label: 'pause'),
          TimelineMarker(id: 'after', position: s(8), label: 'outro'),
        ],
      ).mergeSubtitleEntries(
        subtitles: [caption],
        globalStyle: const SubtitleStyleModel(),
      );

  test('mapTime collapses removed spans onto their start', () {
    final ranges = [span(1, 2), span(5, 7)];
    expect(TimelineRangeRemoval.mapTime(s(0.5), ranges), s(0.5));
    expect(TimelineRangeRemoval.mapTime(s(1.5), ranges), s(1));
    expect(TimelineRangeRemoval.mapTime(s(3), ranges), s(2));
    expect(TimelineRangeRemoval.mapTime(s(6), ranges), s(4));
    expect(TimelineRangeRemoval.mapTime(s(10), ranges), s(7));
  });

  test('normalize merges overlaps and clamps to the timeline', () {
    expect(
      TimelineRangeRemoval.normalize([
        span(5, 7),
        span(-1, 1),
        span(6, 8),
        span(9, 12),
      ], limit: s(10)),
      [span(0, 1), span(5, 8), span(9, 10)],
    );
  });

  test('removes spans from every track and closes the gaps', () {
    final result = TimelineRangeRemoval.remove(
      timeline: fixture(),
      entries: [caption],
      spans: [span(5, 7), span(1, 2)],
    );
    expect(result.succeeded, isTrue, reason: result.error);
    expect(result.removed, s(3));
    final timeline = result.timeline!;
    expect(timeline.duration, s(7));

    final videos = timeline.tracks
        .firstWhere((track) => track.id == 'base')
        .clips;
    expect(videos.map((clip) => (clip.startTime, clip.endTime)), [
      (s(0), s(1)),
      (s(1), s(4)),
      (s(4), s(7)),
    ]);
    // Each piece plays the source that was originally at that moment.
    expect(videos.map((clip) => clip.sourceStartTime), [s(20), s(22), s(27)]);
    expect(videos.map((clip) => clip.sourceDuration), [s(1), s(3), s(3)]);
    expect(videos.first.id, 'video');

    final voice = timeline.tracks
        .firstWhere((track) => track.id == 'voice')
        .clips;
    expect(voice, hasLength(3));
    for (var i = 0; i < 3; i++) {
      expect(voice[i].startTime, videos[i].startTime);
      expect(voice[i].sourceStartTime, videos[i].sourceStartTime);
      // Separated audio stays attached to the matching video piece.
      expect(voice[i].separatedFromClipId, videos[i].id);
      expect(videos[i].linkedClipId, voice[i].id);
    }

    // The music sliver sat entirely inside a removed span.
    expect(
      timeline.tracks.firstWhere((track) => track.id == 'music-track').clips,
      isEmpty,
    );

    expect(timeline.markers.map((marker) => marker.id), ['after']);
    expect(timeline.markers.single.position, s(5));
  });

  test('captions and their word timings move with the cut', () {
    final result = TimelineRangeRemoval.remove(
      timeline: fixture(),
      entries: [caption],
      spans: [span(1, 2), span(2.5, 2.6)],
    );
    final cues = result.entries!;
    expect(cues, hasLength(2));
    expect((cues[0].startTime, cues[0].endTime), (s(1), s(1.5)));
    expect((cues[1].startTime, cues[1].endTime), (s(1.5), s(2.9)));
    expect(cues[0].words!.map((word) => word.word), ['hello']);
    expect(cues[1].words!.map((word) => word.word), ['there', 'friend']);
    expect(cues[1].words!.first.startTime, s(1.5));
    expect(cues[1].words!.last.endTime, s(2.9));
  });

  test('refuses to move clips on a locked track', () {
    final result = TimelineRangeRemoval.remove(
      timeline: fixture(lockMusic: true),
      entries: [caption],
      spans: [span(1, 2)],
    );
    expect(result.succeeded, isFalse);
    expect(result.error, contains('Unlock "Music"'));
  });

  test('the controller applies the cut as one undoable step', () {
    final container = ProviderContainer(
      overrides: [currentUserProvider.overrideWithValue(null)],
    );
    addTearDown(container.dispose);
    final editor = container.read(editorProvider.notifier);
    final subtitles = container.read(subtitleProvider.notifier);
    subtitles.loadSubtitles([caption]);
    editor.loadProject(
      videoPath: 'missing.mp4',
      projectId: 'jump-cut',
      projectName: 'Jump cut',
      timeline: fixture(),
    );
    final controller = TimelineEditorController(
      editor: editor,
      subtitles: subtitles,
      playheadPosition: () => Duration.zero,
    );
    addTearDown(controller.dispose);

    final result = controller.removeTimeRanges([span(1, 2), span(5, 7)]);
    expect(result.succeeded, isTrue, reason: result.error);
    expect(container.read(editorProvider).timeline.duration, s(7));
    final cue = container.read(subtitleProvider).entries.single;
    expect((cue.startTime, cue.endTime), (s(1), s(3)));

    editor.undo();
    expect(container.read(editorProvider).timeline.duration, s(10));
    final restored = container.read(subtitleProvider).entries.single;
    expect((restored.startTime, restored.endTime), (s(2), s(4)));
  });
}
