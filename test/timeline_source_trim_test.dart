import 'package:caption_craft/features/editor/models/subtitle_entry.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/models/word_timing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('source trim excludes discarded cues and clips retained word times', () {
    final clip = _clip();
    final next = clip.copyWith(
      sourceStartTime: const Duration(seconds: 2),
      sourceDuration: const Duration(seconds: 3),
      endTime: const Duration(seconds: 13),
    );
    final result = clip.remapSubtitlesForSourceRange(
      updatedClip: next,
      entries: [
        _cue('before', 10000, 11000),
        _cue('after', 18000, 19000),
        _cue(
          'retained',
          12000,
          14000,
          words: [
            const WordTiming(
              word: 'one',
              startTime: Duration(seconds: 12),
              endTime: Duration(milliseconds: 12500),
            ),
            const WordTiming(
              word: 'two',
              startTime: Duration(seconds: 13),
              endTime: Duration(seconds: 14),
            ),
          ],
        ),
        _cue(
          'boundary',
          14500,
          15500,
          words: [
            const WordTiming(
              word: 'edge',
              startTime: Duration(milliseconds: 14500),
              endTime: Duration(milliseconds: 15500),
            ),
            const WordTiming(
              word: 'discarded',
              startTime: Duration(milliseconds: 15500),
              endTime: Duration(seconds: 16),
            ),
          ],
        ),
      ],
    );
    expect(result.map((cue) => cue.id), ['retained', 'boundary']);
    expect(result.first.startTime, const Duration(seconds: 10));
    expect(result.first.endTime, const Duration(seconds: 12));
    expect(
      result.first.words!.first.endTime,
      const Duration(milliseconds: 10500),
    );
    expect(result.first.words!.last.startTime, const Duration(seconds: 11));
    expect(result.first.confidenceScore, 0.4);
    expect(result.last.endTime, const Duration(seconds: 13));
    expect(result.last.words!.single.word, 'edge');
    expect(result.last.words!.single.endTime, const Duration(seconds: 13));
  });

  test('source trim respects an existing source origin and playback rate', () {
    final clip = _clip().copyWith(
      sourceStartTime: const Duration(seconds: 4),
      playbackRate: 2,
      sourceDuration: const Duration(seconds: 10),
      endTime: const Duration(seconds: 15),
    );
    final next = clip.copyWith(
      sourceStartTime: const Duration(seconds: 6),
      sourceDuration: const Duration(seconds: 4),
      endTime: const Duration(seconds: 12),
    );
    final result = clip.remapSubtitlesForSourceRange(
      updatedClip: next,
      entries: [
        _cue('retained', 11000, 12000),
        _cue('discarded', 14000, 15000),
      ],
    );
    expect(result.single.startTime, const Duration(seconds: 10));
    expect(result.single.endTime, const Duration(seconds: 11));
  });

  test('reverse source trim keeps source and word alignment', () {
    final clip = _clip().copyWith(isReversed: true);
    final next = clip.copyWith(
      sourceStartTime: const Duration(seconds: 5),
      sourceDuration: const Duration(seconds: 5),
      endTime: const Duration(seconds: 15),
    );
    final result = clip.remapSubtitlesForSourceRange(
      updatedClip: next,
      entries: [
        _cue(
          'retained',
          11000,
          12000,
          words: [
            const WordTiming(
              word: 'kept',
              startTime: Duration(seconds: 11),
              endTime: Duration(milliseconds: 11500),
            ),
          ],
        ),
        _cue('discarded', 18000, 19000),
      ],
    );
    expect(result.single.startTime, const Duration(seconds: 11));
    expect(result.single.endTime, const Duration(seconds: 12));
    expect(result.single.words!.single.startTime, const Duration(seconds: 11));
    expect(
      result.single.words!.single.endTime,
      const Duration(milliseconds: 11500),
    );
  });
}

TimelineClip _clip() => TimelineClip(
  id: 'video',
  trackId: 'base',
  type: TimelineTrackType.video,
  label: 'Video',
  startTime: const Duration(seconds: 10),
  endTime: const Duration(seconds: 20),
  sourceDuration: const Duration(seconds: 10),
);

SubtitleEntry _cue(
  String id,
  int startMs,
  int endMs, {
  List<WordTiming>? words,
}) => SubtitleEntry(
  id: id,
  startTime: Duration(milliseconds: startMs),
  endTime: Duration(milliseconds: endMs),
  text: id,
  confidenceScore: 0.4,
  words: words,
);
