import 'package:caption_craft/features/editor/models/subtitle_entry.dart';
import 'package:caption_craft/features/editor/models/word_timing.dart';
import 'package:caption_craft/features/editor/services/timeline_range_removal.dart';
import 'package:caption_craft/features/editor/services/transcript_editing.dart';
import 'package:flutter_test/flutter_test.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

TimelineSpan span(num start, num end) => TimelineSpan(s(start), s(end));

WordTiming w(String word, num start, num end) =>
    WordTiming(word: word, startTime: s(start), endTime: s(end));

void main() {
  final cueA = SubtitleEntry(
    id: 'a',
    startTime: s(1),
    endTime: s(3),
    text: 'Um, hello there',
    words: [w('Um,', 1, 1.3), w('hello', 1.5, 2), w('there', 2.1, 2.8)],
  );
  final cueB = SubtitleEntry(
    id: 'b',
    startTime: s(4),
    endTime: s(6),
    text: 'A whole cue without words',
  );
  final cueC = SubtitleEntry(
    id: 'c',
    startTime: s(6.5),
    endTime: s(8),
    text: 'you know UH like it',
    words: [
      w('you', 6.5, 6.7),
      w('know', 6.7, 6.9),
      w('UH', 7, 7.2),
      w('like', 7.3, 7.5),
      w('it', 7.6, 7.9),
    ],
  );

  group('buildTranscript', () {
    test('uses word timings on the timeline clock, in order', () {
      final words = buildTranscript([cueC, cueA]);
      expect(words.take(3).map((word) => word.text), ['Um,', 'hello', 'there']);
      expect(words.first.start, s(1));
      expect(words.first.end, s(1.3));
      expect(words.first.cueId, 'a');
      expect(
        words.map((word) => word.index),
        List.generate(words.length, (i) => i),
      );
    });

    test('a cue without word timings becomes one whole-cue item', () {
      final words = buildTranscript([cueA, cueB]);
      final whole = words.last;
      expect(whole.text, 'A whole cue without words');
      expect((whole.start, whole.end), (s(4), s(6)));
      expect(whole.cueId, 'b');
      expect(whole.isWholeCue, isTrue);
      expect(words.first.isWholeCue, isFalse);
    });

    test('skips blank words and clamps words to their cue', () {
      final cue = SubtitleEntry(
        id: 'x',
        startTime: s(2),
        endTime: s(3),
        text: 'hi',
        words: [w('  ', 2, 2.1), w('hi', 1.8, 3.4)],
      );
      final words = buildTranscript([cue]);
      expect(words, hasLength(1));
      expect((words.single.start, words.single.end), (s(2), s(3)));
    });

    test('blank cues produce nothing', () {
      expect(
        buildTranscript([
          SubtitleEntry(startTime: s(0), endTime: s(1), text: '   '),
        ]),
        isEmpty,
      );
    });
  });

  group('spansForWords', () {
    final transcript = buildTranscript([cueA, cueB, cueC]);
    TranscriptWord word(String text) =>
        transcript.firstWhere((candidate) => candidate.text == text);

    test('merges consecutive words into one span, including the gap', () {
      expect(
        spansForWords([word('hello'), word('there')], transcript: transcript),
        [span(1.5, 2.8)],
      );
    });

    test('keeps non-consecutive selections apart and sorts them', () {
      expect(
        spansForWords([word('there'), word('Um,')], transcript: transcript),
        [span(1, 1.3), span(2.1, 2.8)],
      );
    });

    test('does not bridge a long gap between consecutive words', () {
      // "there" ends at 2.8 and the whole cue B starts at 4: 1.2 s apart.
      expect(
        spansForWords(
          [word('there'), transcript[3]],
          transcript: transcript,
          maxBridge: s(1),
        ),
        [span(2.1, 2.8), span(4, 6)],
      );
      expect(
        spansForWords([word('there'), transcript[3]], transcript: transcript),
        [span(2.1, 6)],
      );
    });

    test('padding grows spans but never into a kept neighbour', () {
      expect(
        spansForWords([word('hello')], transcript: transcript, padding: s(0.5)),
        // Previous word ends at 1.3, next starts at 2.1.
        [span(1.3, 2.1)],
      );
    });

    test('padding clamps at zero and never runs past the last word', () {
      final words = buildTranscript([
        SubtitleEntry(
          id: 'only',
          startTime: s(0.1),
          endTime: s(1),
          text: 'one two',
          words: [w('one', 0.1, 0.4), w('two', 0.5, 0.9)],
        ),
      ]);
      expect(spansForWords(words, transcript: words, padding: s(0.3)), [
        span(0, 0.9),
      ]);
      expect(spansForWords([words.last], transcript: words, padding: s(5)), [
        span(0.4, 0.9),
      ]);
    });

    test('overlapping word timings merge', () {
      final a = TranscriptWord(
        text: 'a',
        start: s(1),
        end: s(2),
        cueId: 'x',
        index: 0,
      );
      final b = TranscriptWord(
        text: 'b',
        start: s(1.5),
        end: s(2.5),
        cueId: 'x',
        index: 5,
      );
      expect(spansForWords([a, b]), [span(1, 2.5)]);
    });

    test('an empty selection yields no spans', () {
      expect(spansForWords(const [], transcript: transcript), isEmpty);
    });
  });

  group('findFillers', () {
    final transcript = buildTranscript([cueA, cueB, cueC]);

    test('matches fillers ignoring case and punctuation', () {
      expect(findFillers(transcript).map((word) => word.text), [
        'Um,',
        'you',
        'know',
        'UH',
      ]);
    });

    test('leaves ambiguous single words such as "like" alone', () {
      expect(
        findFillers(transcript).map((word) => word.text),
        isNot(contains('like')),
      );
    });

    test('"you know" only matches as the exact two-word phrase', () {
      final words = buildTranscript([
        SubtitleEntry(
          id: 'k',
          startTime: s(0),
          endTime: s(2),
          text: 'I know you did',
          words: [
            w('I', 0, 0.2),
            w('know', 0.3, 0.5),
            w('you', 0.6, 0.8),
            w('did', 0.9, 1.1),
          ],
        ),
      ]);
      expect(findFillers(words), isEmpty);
    });

    test('accepts a custom phrase set', () {
      expect(
        findFillers(transcript, phrases: {'like'}).map((word) => word.text),
        ['like'],
      );
    });

    test('never flags a whole cue', () {
      final words = buildTranscript([
        SubtitleEntry(startTime: s(0), endTime: s(1), text: 'Um'),
      ]);
      expect(findFillers(words), isEmpty);
    });
  });

  group('searchTranscript', () {
    final transcript = buildTranscript([cueA, cueB, cueC]);

    test('finds single and multi-word matches case-insensitively', () {
      expect(searchTranscript(transcript, 'HELLO').map((word) => word.text), [
        'hello',
      ]);
      expect(
        searchTranscript(transcript, 'you know').map((word) => word.text),
        ['you', 'know'],
      );
      expect(searchTranscript(transcript, '  '), isEmpty);
    });

    test('matches inside whole cues', () {
      expect(searchTranscript(transcript, 'without').single.isWholeCue, isTrue);
    });
  });
}
