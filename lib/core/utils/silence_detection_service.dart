import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';

import '../../features/editor/models/timeline_models.dart';
import '../../features/editor/services/timeline_range_removal.dart';

/// How aggressively pauses are found and trimmed.
class SilenceDetectionSettings {
  const SilenceDetectionSettings({
    this.thresholdDb = -35,
    this.minimumSilence = const Duration(milliseconds: 600),
    this.padding = const Duration(milliseconds: 120),
  });

  /// Audio quieter than this counts as silence.
  final double thresholdDb;

  /// Pauses shorter than this are left alone; they are natural speech rhythm.
  final Duration minimumSilence;

  /// Breathing room kept on each side of speech so cuts do not clip words.
  final Duration padding;

  SilenceDetectionSettings copyWith({
    double? thresholdDb,
    Duration? minimumSilence,
    Duration? padding,
  }) => SilenceDetectionSettings(
    thresholdDb: thresholdDb ?? this.thresholdDb,
    minimumSilence: minimumSilence ?? this.minimumSilence,
    padding: padding ?? this.padding,
  );
}

/// Finds pauses in a clip's audio with FFmpeg's `silencedetect` and maps them
/// to timeline spans that [TimelineRangeRemoval] can cut.
class SilenceDetectionService {
  SilenceDetectionService._();

  static List<String> buildArguments({
    required String sourcePath,
    required Duration sourceStart,
    required Duration sourceDuration,
    required SilenceDetectionSettings settings,
  }) => [
    '-hide_banner',
    '-nostats',
    '-ss',
    _seconds(sourceStart),
    '-t',
    _seconds(sourceDuration),
    '-i',
    sourcePath,
    '-vn',
    '-af',
    'silencedetect=noise=${settings.thresholdDb.toStringAsFixed(1)}dB:'
        'd=${_seconds(settings.minimumSilence)}',
    '-f',
    'null',
    '-',
  ];

  /// Silent intervals relative to the analysed range, from FFmpeg's log.
  /// A trailing `silence_start` without an end runs to [analysedDuration].
  static List<TimelineSpan> parseLog(String log, Duration analysedDuration) {
    final starts = RegExp(r'silence_start:\s*(-?[\d.]+)');
    final ends = RegExp(r'silence_end:\s*(-?[\d.]+)');
    final spans = <TimelineSpan>[];
    Duration? open;
    for (final line in log.split('\n')) {
      final start = starts.firstMatch(line);
      if (start != null) {
        open = _parse(start.group(1)!);
        continue;
      }
      final end = ends.firstMatch(line);
      if (end != null) {
        final from = open ?? Duration.zero;
        spans.add(TimelineSpan(from, _parse(end.group(1)!)));
        open = null;
      }
    }
    if (open != null) spans.add(TimelineSpan(open, analysedDuration));
    return spans
        .map(
          (span) => TimelineSpan(
            span.start.isNegative ? Duration.zero : span.start,
            span.end > analysedDuration ? analysedDuration : span.end,
          ),
        )
        .where((span) => span.end > span.start)
        .toList();
  }

  /// Converts source-relative silences of [clip] into timeline spans,
  /// shrinking each by the padding so speech keeps a natural lead-in and
  /// tail. Pauses that become too short to matter are dropped.
  static List<TimelineSpan> toTimelineSpans({
    required TimelineClip clip,
    required List<TimelineSpan> silences,
    required SilenceDetectionSettings settings,
  }) {
    final rate = clip.playbackRate <= 0 ? 1.0 : clip.playbackRate;
    Duration toTimeline(Duration source) =>
        Duration(microseconds: (source.inMicroseconds / rate).round());
    final result = <TimelineSpan>[];
    for (final silence in silences) {
      final atClipStart = silence.start <= Duration.zero;
      final atClipEnd = toTimeline(silence.end) >= clip.duration;
      // Leading and trailing silence is trimmed fully on the open side.
      final start =
          clip.startTime +
          toTimeline(silence.start) +
          (atClipStart ? Duration.zero : settings.padding);
      final end =
          clip.startTime +
          toTimeline(silence.end) -
          (atClipEnd ? Duration.zero : settings.padding);
      final clampedEnd = end > clip.endTime ? clip.endTime : end;
      if (clampedEnd - start >= const Duration(milliseconds: 150)) {
        result.add(TimelineSpan(start, clampedEnd));
      }
    }
    return result;
  }

  static Future<List<TimelineSpan>> detect({
    required TimelineClip clip,
    required String sourcePath,
    required SilenceDetectionSettings settings,
  }) async {
    if (clip.isReversed || clip.freezeFrame) {
      throw UnsupportedError(
        'Silence removal works on clips playing forward at their own audio.',
      );
    }
    final session = await FFmpegKit.executeWithArguments(
      buildArguments(
        sourcePath: sourcePath,
        sourceStart: clip.sourceStartTime,
        sourceDuration: clip.sourceDuration,
        settings: settings,
      ),
    );
    final code = await session.getReturnCode();
    final log = await session.getAllLogsAsString() ?? '';
    if (!ReturnCode.isSuccess(code)) {
      throw Exception('Could not analyse this clip\'s audio.');
    }
    return toTimelineSpans(
      clip: clip,
      silences: parseLog(log, clip.sourceDuration),
      settings: settings,
    );
  }

  static Duration _parse(String seconds) =>
      Duration(microseconds: (double.parse(seconds) * 1000000).round());

  static String _seconds(Duration value) =>
      (value.inMicroseconds / 1000000).toStringAsFixed(3);
}
