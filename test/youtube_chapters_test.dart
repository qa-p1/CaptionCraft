import 'package:caption_craft/core/utils/youtube_chapters.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:flutter_test/flutter_test.dart';

TimelineMarker _chapter(int seconds, String label) => TimelineMarker(
  position: Duration(seconds: seconds),
  label: label,
  type: TimelineMarkerType.chapter,
);

void main() {
  test('valid chapters become YouTube lines in time order', () {
    final result = YouTubeChapters.build([
      _chapter(75, 'Setup'),
      _chapter(0, 'Intro'),
      TimelineMarker(position: const Duration(seconds: 30), label: 'Not me'),
      _chapter(130, 'Wrap-up'),
    ], timelineDuration: const Duration(minutes: 3));
    expect(result.problems, isEmpty);
    expect(result.isValid, isTrue);
    expect(result.text, '00:00 Intro\n01:15 Setup\n02:10 Wrap-up\n');
  });

  test('long videos use hours on every line', () {
    final result = YouTubeChapters.build([
      _chapter(0, 'Start'),
      _chapter(1800, 'Middle'),
      _chapter(3725, 'Late'),
    ], timelineDuration: const Duration(hours: 2));
    expect(result.text, '0:00:00 Start\n0:30:00 Middle\n1:02:05 Late\n');
  });

  test('the first chapter has to be at the start', () {
    final result = YouTubeChapters.build([
      _chapter(5, 'Intro'),
      _chapter(40, 'Two'),
      _chapter(80, 'Three'),
    ], timelineDuration: const Duration(minutes: 2));
    expect(result.isValid, isFalse);
    expect(result.problems.single, contains('00:00'));
    expect(result.problems.single, contains('00:05'));
    // The lines are still offered so they can be fixed by hand.
    expect(result.text, startsWith('00:05 Intro\n'));
  });

  test('fewer than three chapters is explained', () {
    final result = YouTubeChapters.build([
      _chapter(0, 'Intro'),
      _chapter(40, 'Two'),
    ], timelineDuration: const Duration(minutes: 2));
    expect(result.problems.single, contains('at least 3'));
  });

  test('chapters shorter than ten seconds are named', () {
    final result = YouTubeChapters.build([
      _chapter(0, 'Intro'),
      _chapter(12, 'Blink'),
      _chapter(18, 'Main'),
    ], timelineDuration: const Duration(seconds: 25));
    expect(result.problems, hasLength(2));
    expect(result.problems.first, contains('Blink'));
    expect(result.problems.first, contains('6 s'));
    expect(result.problems.last, contains('Main'));
    expect(result.problems.last, contains('7 s'));
  });

  test('no chapter markers asks for some', () {
    final result = YouTubeChapters.build([
      TimelineMarker(position: Duration.zero, label: 'plain'),
    ], timelineDuration: const Duration(minutes: 1));
    expect(result.text, isEmpty);
    expect(result.problems.single, contains('chapter marker'));
  });

  test('blank and multi-line names are cleaned', () {
    final result = YouTubeChapters.build([
      _chapter(0, '  '),
      _chapter(20, 'Two\nlines'),
      _chapter(40, 'Three'),
    ], timelineDuration: const Duration(minutes: 1));
    expect(result.text, '00:00 Chapter 1\n00:20 Two lines\n00:40 Three\n');
  });
}
