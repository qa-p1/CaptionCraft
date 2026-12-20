import 'package:caption_craft/features/auth/providers/auth_provider.dart';
import 'package:caption_craft/features/editor/models/subtitle_entry.dart';
import 'package:caption_craft/features/editor/models/subtitle_style_model.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/models/word_timing.dart';
import 'package:caption_craft/features/editor/providers/editor_provider.dart';
import 'package:caption_craft/features/editor/providers/subtitle_provider.dart';
import 'package:caption_craft/features/editor/services/timeline_editor_controller.dart';
import 'package:caption_craft/features/editor/services/timeline_range_removal.dart';
import 'package:caption_craft/features/editor/services/transcript_editing.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

WordTiming w(String word, num start, num end) =>
    WordTiming(word: word, startTime: s(start), endTime: s(end));

void main() {
  final first = SubtitleEntry(
    id: 'first',
    startTime: s(1),
    endTime: s(4),
    text: 'So, um, this works.',
    words: [
      w('So,', 1, 1.4),
      w('um,', 1.6, 2),
      w('this', 2.2, 2.6),
      w('works.', 2.7, 3.4),
    ],
  );
  final later = SubtitleEntry(
    id: 'later',
    startTime: s(6),
    endTime: s(8),
    text: 'Later line',
    words: [w('Later', 6, 6.8), w('line', 7, 7.8)],
  );

  EditorTimeline fixture() =>
      EditorTimeline(
        tracks: [
          TimelineTrack(
            id: 'base',
            name: 'Video',
            type: TimelineTrackType.video,
            section: TimelineTrackSection.baseVideo,
            clips: [
              TimelineClip(
                id: 'video',
                trackId: 'base',
                type: TimelineTrackType.video,
                label: 'Talk',
                startTime: Duration.zero,
                endTime: s(10),
                sourceDuration: s(10),
              ),
            ],
          ),
        ],
      ).mergeSubtitleEntries(
        subtitles: [first, later],
        globalStyle: const SubtitleStyleModel(),
      );

  test('cutting a filler removes its time, rewrites the cue and shifts '
      'later captions', () {
    final transcript = buildTranscript([first, later]);
    final spans = spansForWords(
      findFillers(transcript),
      transcript: transcript,
    );
    expect(spans, [TimelineSpan(s(1.6), s(2))]);
    final result = TimelineRangeRemoval.remove(
      timeline: fixture(),
      entries: [first, later],
      spans: spans,
    );
    expect(result.succeeded, isTrue, reason: result.error);
    expect(result.removed, s(0.4));
    expect(result.timeline!.duration, s(9.6));

    final cues = result.entries!;
    expect(cues.map((cue) => cue.text), ['So,', 'this works.', 'Later line']);
    expect(cues.last.startTime, s(5.6));
    expect(cues.last.words!.first.startTime, s(5.6));
    // The timeline's own caption clips carry the same text.
    expect(result.timeline!.subtitleEntries.map((cue) => cue.text), [
      'So,',
      'this works.',
      'Later line',
    ]);
  });

  test('a caption piece left with no words is dropped, not duplicated', () {
    final transcript = buildTranscript([first, later]);
    // Cut "works." at the end of the cue; the cue tail (3.4–4 s) holds no
    // words and must not keep the old sentence on screen.
    final spans = spansForWords([transcript[3]], transcript: transcript);
    final result = TimelineRangeRemoval.remove(
      timeline: fixture(),
      entries: [first, later],
      spans: spans,
    );
    expect(result.succeeded, isTrue, reason: result.error);
    expect(result.entries!.map((cue) => cue.text), [
      'So, um, this',
      'Later line',
    ]);
    expect(result.timeline!.subtitleEntries, hasLength(2));
  });

  test('a cut elsewhere keeps an untouched cue whose word timings are '
      'zero-length or outside the cue', () {
    // Transcribers sometimes emit zero-length words, and a cue trimmed by
    // hand can leave a word's timing past its end. Neither is a cut word.
    final odd = SubtitleEntry(
      id: 'odd',
      startTime: s(6),
      endTime: s(8),
      text: 'Hey there friend',
      words: [w('Hey', 6, 6), w('there', 6.2, 7), w('friend', 8.2, 8.6)],
    );
    final allZero = SubtitleEntry(
      id: 'zero',
      startTime: s(8.5),
      endTime: s(9.5),
      text: 'Zero words',
      words: [w('Zero', 8.5, 8.5), w('words', 9, 9)],
    );
    final result = TimelineRangeRemoval.remove(
      timeline: fixture().mergeSubtitleEntries(
        subtitles: [first, odd, allZero],
        globalStyle: const SubtitleStyleModel(),
      ),
      entries: [first, odd, allZero],
      spans: [TimelineSpan(s(1.6), s(2))],
    );
    expect(result.succeeded, isTrue, reason: result.error);
    expect(result.entries!.map((cue) => cue.text), [
      'So,',
      'this works.',
      'Hey there friend',
      'Zero words',
    ]);
    expect(result.timeline!.subtitleEntries.map((cue) => cue.text), [
      'So,',
      'this works.',
      'Hey there friend',
      'Zero words',
    ]);
  });

  test('a cue without word timings is cut whole', () {
    final whole = SubtitleEntry(
      id: 'whole',
      startTime: s(4.5),
      endTime: s(5.5),
      text: 'No timings here',
    );
    final transcript = buildTranscript([first, whole, later]);
    final result = TimelineRangeRemoval.remove(
      timeline: fixture().mergeSubtitleEntries(
        subtitles: [first, whole, later],
        globalStyle: const SubtitleStyleModel(),
      ),
      entries: [first, whole, later],
      spans: spansForWords(
        transcript.where((word) => word.isWholeCue),
        transcript: transcript,
      ),
    );
    expect(result.succeeded, isTrue, reason: result.error);
    expect(result.entries!.map((cue) => cue.id), isNot(contains('whole')));
    expect(result.entries!.last.startTime, s(5));
  });

  test('the controller applies a transcript cut as one undo step', () {
    final container = ProviderContainer(
      overrides: [currentUserProvider.overrideWithValue(null)],
    );
    addTearDown(container.dispose);
    final editor = container.read(editorProvider.notifier);
    final subtitles = container.read(subtitleProvider.notifier);
    subtitles.loadSubtitles([first, later]);
    editor.loadProject(
      videoPath: 'missing.mp4',
      projectId: 'transcript',
      projectName: 'Transcript',
      timeline: fixture(),
    );
    final controller = TimelineEditorController(
      editor: editor,
      subtitles: subtitles,
      playheadPosition: () => Duration.zero,
    );
    addTearDown(controller.dispose);

    final transcript = buildTranscript(
      container.read(subtitleProvider).entries,
    );
    final result = controller.removeTimeRanges(
      spansForWords(findFillers(transcript), transcript: transcript),
    );
    expect(result.succeeded, isTrue, reason: result.error);
    expect(container.read(subtitleProvider).entries.map((cue) => cue.text), [
      'So,',
      'this works.',
      'Later line',
    ]);
    editor.undo();
    expect(container.read(editorProvider).timeline.duration, s(10));
    expect(container.read(subtitleProvider).entries.map((cue) => cue.text), [
      'So, um, this works.',
      'Later line',
    ]);
  });
}
