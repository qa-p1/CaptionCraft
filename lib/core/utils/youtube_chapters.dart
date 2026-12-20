import '../../features/editor/models/timeline_models.dart';

/// YouTube description chapters built from chapter markers.
class YouTubeChapterResult {
  /// One `00:00 Title` line per chapter, ready to paste. Empty when the
  /// project has no chapter markers.
  final String text;

  /// Why YouTube would not show these as chapters. Empty when it would.
  final List<String> problems;

  const YouTubeChapterResult({required this.text, required this.problems});

  bool get isValid => problems.isEmpty && text.isNotEmpty;
}

class YouTubeChapters {
  YouTubeChapters._();

  /// YouTube's own rules: the first chapter starts at 0:00, there are at least
  /// three, and each lasts at least ten seconds.
  static const int minimumChapters = 3;
  static const Duration minimumLength = Duration(seconds: 10);

  static YouTubeChapterResult build(
    List<TimelineMarker> markers, {
    required Duration timelineDuration,
  }) {
    final chapters =
        markers
            .where((marker) => marker.type == TimelineMarkerType.chapter)
            .toList()
          ..sort((a, b) => a.position.compareTo(b.position));
    if (chapters.isEmpty) {
      return const YouTubeChapterResult(
        text: '',
        problems: [
          'Add chapter markers to the timeline first: one at the start and '
              'one wherever a new section begins.',
        ],
      );
    }

    // YouTube reads whole seconds.
    final seconds = [
      for (final chapter in chapters)
        chapter.position.isNegative ? 0 : chapter.position.inSeconds,
    ];
    final endSeconds = timelineDuration.inSeconds;
    final useHours = endSeconds >= 3600 || seconds.last >= 3600;
    final names = [
      for (final (index, chapter) in chapters.indexed)
        _clean(chapter.label).isEmpty
            ? 'Chapter ${index + 1}'
            : _clean(chapter.label),
    ];

    final text = StringBuffer();
    for (var index = 0; index < chapters.length; index++) {
      text.writeln('${_stamp(seconds[index], useHours)} ${names[index]}');
    }

    final problems = <String>[];
    if (seconds.first != 0) {
      problems.add(
        'The first chapter must start at ${_stamp(0, useHours)}; '
        '"${names.first}" starts at ${_stamp(seconds.first, useHours)}. Move '
        'it to the start or add a chapter there.',
      );
    }
    if (chapters.length < minimumChapters) {
      problems.add(
        'YouTube needs at least $minimumChapters chapters; this project has '
        '${chapters.length}.',
      );
    }
    for (var index = 0; index < chapters.length; index++) {
      final next = index + 1 < chapters.length
          ? seconds[index + 1]
          : endSeconds;
      final length = next - seconds[index];
      if (length < minimumLength.inSeconds) {
        problems.add(
          '"${names[index]}" is only $length s long; YouTube needs each '
          'chapter to last at least ${minimumLength.inSeconds} s.',
        );
      }
    }
    return YouTubeChapterResult(
      text: text.toString(),
      problems: List.unmodifiable(problems),
    );
  }

  static String _clean(String label) =>
      label.replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _stamp(int totalSeconds, bool useHours) {
    String two(int value) => value.toString().padLeft(2, '0');
    final minutes = totalSeconds ~/ 60;
    if (!useHours) return '${two(minutes)}:${two(totalSeconds % 60)}';
    return '${totalSeconds ~/ 3600}:${two(minutes % 60)}:'
        '${two(totalSeconds % 60)}';
  }
}
