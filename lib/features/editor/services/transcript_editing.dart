import '../models/subtitle_entry.dart';
import 'timeline_range_removal.dart';

/// One editable unit of the transcript: a timed word, or a whole caption cue
/// when that cue has no word timings. Times are on the timeline clock, the
/// same clock captions use.
class TranscriptWord {
  const TranscriptWord({
    required this.text,
    required this.start,
    required this.end,
    required this.cueId,
    required this.index,
    this.isWholeCue = false,
  });

  final String text;
  final Duration start;
  final Duration end;
  final String cueId;

  /// Position in the transcript, counted from 0.
  final int index;

  /// True when the cue had no word timings, so the item stands for the whole
  /// cue and cutting it removes the cue's full time.
  final bool isWholeCue;

  Duration get duration => end - start;

  @override
  String toString() =>
      'TranscriptWord($index "$text" '
      '${start.inMilliseconds}–${end.inMilliseconds}ms)';
}

/// Fillers that are safe to suggest for cutting. Ambiguous words such as
/// "like" or "so" are left out on purpose; "you know" only counts as the
/// exact two-word phrase.
const Set<String> defaultTranscriptFillers = {
  'um',
  'umm',
  'uh',
  'uhh',
  'uhm',
  'er',
  'erm',
  'ah',
  'hmm',
  'mm',
  'you know',
};

/// Gaps longer than this between two selected neighbouring words are kept
/// rather than cut, so a long pause or B-roll between cues is not removed
/// just because the words on both sides were.
const Duration defaultTranscriptMaxBridge = Duration(seconds: 2);

/// Builds the transcript from caption [entries], in timeline order.
List<TranscriptWord> buildTranscript(Iterable<SubtitleEntry> entries) {
  final sorted = [...entries]
    ..sort((a, b) {
      final byStart = a.startTime.compareTo(b.startTime);
      return byStart != 0 ? byStart : a.endTime.compareTo(b.endTime);
    });
  final words = <TranscriptWord>[];
  for (final entry in sorted) {
    if (entry.endTime <= entry.startTime) continue;
    final timed = entry.words ?? const [];
    var usedWordTimings = false;
    for (final timing in timed) {
      final text = timing.word.trim();
      if (text.isEmpty) continue;
      final start = timing.startTime < entry.startTime
          ? entry.startTime
          : timing.startTime;
      final end = timing.endTime > entry.endTime
          ? entry.endTime
          : timing.endTime;
      if (end <= start) continue;
      usedWordTimings = true;
      words.add(
        TranscriptWord(
          text: text,
          start: start,
          end: end,
          cueId: entry.id,
          index: words.length,
        ),
      );
    }
    if (usedWordTimings) continue;
    final text = entry.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) continue;
    words.add(
      TranscriptWord(
        text: text,
        start: entry.startTime,
        end: entry.endTime,
        cueId: entry.id,
        index: words.length,
        isWholeCue: true,
      ),
    );
  }
  return words;
}

/// Turns selected [words] into the fewest timeline spans to cut.
///
/// Words that follow each other in the transcript merge into one span
/// (including the gap between them, up to [maxBridge]); overlapping words
/// merge too. [padding] grows each span on both sides, but never past 0,
/// into a word that stays, or beyond the end of the transcript's last word.
/// Pass the full [transcript] so neighbours are known; without it padding
/// only grows into time before the selection and words merge by index.
List<TimelineSpan> spansForWords(
  Iterable<TranscriptWord> words, {
  Duration padding = Duration.zero,
  List<TranscriptWord>? transcript,
  Duration maxBridge = defaultTranscriptMaxBridge,
}) {
  final selected = {for (final word in words) word.index: word}.values.toList()
    ..sort((a, b) {
      final byIndex = a.index.compareTo(b.index);
      return byIndex != 0 ? byIndex : a.start.compareTo(b.start);
    });
  if (selected.isEmpty) return const [];

  // Group runs of consecutive transcript items.
  final runs = <List<TranscriptWord>>[];
  for (final word in selected) {
    if (runs.isNotEmpty) {
      final previous = runs.last.last;
      final gap = word.start - previous.end;
      if (word.index == previous.index + 1 && gap <= maxBridge) {
        runs.last.add(word);
        continue;
      }
    }
    runs.add([word]);
  }

  final ordered = transcript == null
      ? null
      : ([...transcript]..sort((a, b) => a.index.compareTo(b.index)));
  final byIndex = {
    for (final word in ordered ?? const <TranscriptWord>[]) word.index: word,
  };
  final lastEnd = ordered == null || ordered.isEmpty
      ? null
      : ordered.map((word) => word.end).reduce((a, b) => a > b ? a : b);

  final spans = <TimelineSpan>[];
  for (final run in runs) {
    var start = run.map((word) => word.start).reduce((a, b) => a < b ? a : b);
    var end = run.map((word) => word.end).reduce((a, b) => a > b ? a : b);
    if (padding > Duration.zero) {
      final before = byIndex[run.first.index - 1];
      final after = byIndex[run.last.index + 1];
      var paddedStart = start - padding;
      final floor = before == null || before.end > start
          ? Duration.zero
          : before.end;
      if (paddedStart < floor) paddedStart = floor;
      start = paddedStart;
      if (ordered != null) {
        var paddedEnd = end + padding;
        final ceiling = after == null
            ? (lastEnd! > end ? lastEnd : end)
            : (after.start < end ? end : after.start);
        if (paddedEnd > ceiling) paddedEnd = ceiling;
        end = paddedEnd;
      }
    }
    if (start < Duration.zero) start = Duration.zero;
    if (end > start) spans.add(TimelineSpan(start, end));
  }

  spans.sort((a, b) => a.start.compareTo(b.start));
  final merged = <TimelineSpan>[];
  for (final span in spans) {
    if (merged.isNotEmpty && span.start <= merged.last.end) {
      final last = merged.removeLast();
      merged.add(
        TimelineSpan(last.start, span.end > last.end ? span.end : last.end),
      );
    } else {
      merged.add(span);
    }
  }
  return merged;
}

/// Filler words in [words], matched case- and punctuation-insensitively.
/// Multi-word [phrases] match only as consecutive words. Whole-cue items
/// are never flagged.
List<TranscriptWord> findFillers(
  List<TranscriptWord> words, {
  Set<String> phrases = defaultTranscriptFillers,
}) {
  final patterns =
      phrases.map(_tokens).where((tokens) => tokens.isNotEmpty).toList()
        ..sort((a, b) => b.length.compareTo(a.length));
  final found = <TranscriptWord>[];
  var index = 0;
  while (index < words.length) {
    var matched = 0;
    for (final pattern in patterns) {
      if (_matchesAt(words, index, pattern, prefixLast: false)) {
        matched = pattern.length;
        break;
      }
    }
    if (matched > 0) {
      found.addAll(words.sublist(index, index + matched));
      index += matched;
    } else {
      index++;
    }
  }
  return found;
}

/// Words matching [query] for the search box. One-word queries match any
/// word containing them; longer queries match consecutive words (the last
/// one by prefix, so results follow typing). Whole-cue items match when
/// their text contains the query.
List<TranscriptWord> searchTranscript(
  List<TranscriptWord> words,
  String query,
) {
  final tokens = _tokens(query);
  if (tokens.isEmpty) return const [];
  final phrase = tokens.join(' ');
  final found = <TranscriptWord>[];
  final taken = <int>{};
  for (var index = 0; index < words.length; index++) {
    final word = words[index];
    if (word.isWholeCue) {
      if (_tokens(word.text).join(' ').contains(phrase)) found.add(word);
      continue;
    }
    if (tokens.length == 1) {
      if (_normalize(word.text).contains(tokens.single)) found.add(word);
      continue;
    }
    if (taken.contains(index)) continue;
    if (_matchesAt(words, index, tokens, prefixLast: true)) {
      for (var offset = 0; offset < tokens.length; offset++) {
        taken.add(index + offset);
        found.add(words[index + offset]);
      }
    }
  }
  return found;
}

bool _matchesAt(
  List<TranscriptWord> words,
  int index,
  List<String> pattern, {
  required bool prefixLast,
}) {
  if (index + pattern.length > words.length) return false;
  for (var offset = 0; offset < pattern.length; offset++) {
    final word = words[index + offset];
    if (word.isWholeCue) return false;
    final text = _normalize(word.text);
    final isLast = offset == pattern.length - 1;
    final ok = prefixLast && isLast
        ? text.startsWith(pattern[offset])
        : text == pattern[offset];
    if (!ok) return false;
  }
  return true;
}

String _normalize(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r"[^\p{L}\p{N}']+", unicode: true), '')
    .replaceAll(RegExp(r"^'+|'+$"), '');

List<String> _tokens(String text) => text
    .split(RegExp(r'\s+'))
    .map(_normalize)
    .where((token) => token.isNotEmpty)
    .toList();
