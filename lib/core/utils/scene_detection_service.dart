import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';

import '../../features/editor/models/timeline_models.dart';
import 'audio_sync_service.dart';

/// A readable reason scene changes could not be found.
class SceneDetectionException implements Exception {
  const SceneDetectionException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// How big a picture change has to be to count as a new scene. The value is
/// FFmpeg's `scene` score (0–1).
enum SceneSensitivity {
  sensitive('Sensitive', 0.25),
  normal('Normal', 0.35),
  strict('Strict', 0.5);

  const SceneSensitivity(this.label, this.threshold);

  final String label;
  final double threshold;
}

/// Finds hard cuts in a video clip with FFmpeg's scene score and maps them
/// onto the timeline.
final class SceneDetectionService {
  const SceneDetectionService._();

  /// Cuts closer together than this are one flash or a fast fade, not two
  /// scenes; the first one is kept.
  static const Duration minimumGap = Duration(milliseconds: 500);

  /// Cuts this close to a clip edge would leave a sliver.
  static const Duration edgeMargin = Duration(milliseconds: 250);

  /// Clips shorter than this cannot hold a scene change worth splitting.
  static const Duration minimumLength = Duration(seconds: 1);

  static List<String> buildArguments({
    required String sourcePath,
    required Duration sourceStart,
    required Duration sourceDuration,
    required double threshold,
  }) => [
    '-hide_banner',
    '-nostats',
    '-ss',
    _seconds(sourceStart),
    '-t',
    _seconds(sourceDuration),
    '-i',
    sourcePath,
    '-an',
    '-sn',
    '-dn',
    '-vf',
    // Scoring a small copy is much faster on 4K footage and finds the same
    // hard cuts.
    'scale=320:-2,'
        "select='gt(scene,${threshold.toStringAsFixed(3)})',showinfo",
    '-f',
    'null',
    '-',
  ];

  /// Times (relative to the analysed range) of the frames FFmpeg's showinfo
  /// printed, ascending.
  static List<Duration> parseLog(String log) {
    final pattern = RegExp(r'pts_time:\s*(-?[0-9.]+(?:[eE][-+]?[0-9]+)?)');
    final times = <Duration>{};
    for (final line in log.split('\n')) {
      if (!line.contains('showinfo')) continue;
      final match = pattern.firstMatch(line);
      if (match == null) continue;
      final seconds = double.tryParse(match.group(1)!);
      if (seconds == null || !seconds.isFinite) continue;
      times.add(Duration(microseconds: (seconds * 1e6).round()));
    }
    return times.toList()..sort();
  }

  /// Why [clip] cannot be split by scene, or null when it can.
  static String? unsupportedReason(TimelineClip clip) {
    if (clip.type != TimelineTrackType.video) {
      return 'Scene detection needs a video clip.';
    }
    if (clip.isReversed) {
      return '"${clip.label}" plays reversed. Play it forward to find its '
          'scenes.';
    }
    if (clip.freezeFrame) {
      return '"${clip.label}" is a freeze frame, so it has one scene.';
    }
    if (clip.playbackRate <= 0) {
      return '"${clip.label}" has no usable playback speed.';
    }
    if (clip.duration < minimumLength) {
      return '"${clip.label}" is too short to hold another scene.';
    }
    return null;
  }

  /// Maps source-relative [sourceCuts] onto the timeline through the clip's
  /// start and playback rate, then drops cuts near the clip edges or too
  /// close to the previous cut.
  static List<Duration> toTimeline({
    required TimelineClip clip,
    required List<Duration> sourceCuts,
  }) {
    final rate = clip.playbackRate <= 0 ? 1.0 : clip.playbackRate;
    final mapped = [
      for (final cut in sourceCuts)
        clip.startTime +
            Duration(microseconds: (cut.inMicroseconds / rate).round()),
    ]..sort();
    final result = <Duration>[];
    for (final at in mapped) {
      if (at - clip.startTime < edgeMargin) continue;
      if (clip.endTime - at < edgeMargin) continue;
      if (result.isNotEmpty && at - result.last < minimumGap) continue;
      result.add(at);
    }
    return result;
  }

  static Future<FfmpegRun> _ffmpegKitRunner(List<String> arguments) async {
    final session = await FFmpegKit.executeWithArguments(arguments);
    final code = await session.getReturnCode();
    final log = await session.getAllLogsAsString() ?? '';
    return FfmpegRun(success: ReturnCode.isSuccess(code), log: log);
  }

  /// Timeline positions of the scene changes inside [clip].
  static Future<List<Duration>> detect({
    required TimelineClip clip,
    required String sourcePath,
    required SceneSensitivity sensitivity,
    FfmpegRunner? runner,
  }) async {
    final reason = unsupportedReason(clip);
    if (reason != null) throw SceneDetectionException(reason);
    final rate = clip.playbackRate <= 0 ? 1.0 : clip.playbackRate;
    final sourceDuration = Duration(
      microseconds: (clip.duration.inMicroseconds * rate).round(),
    );
    final run = await (runner ?? _ffmpegKitRunner)(
      buildArguments(
        sourcePath: sourcePath,
        sourceStart: clip.sourceStartTime,
        sourceDuration: sourceDuration,
        threshold: sensitivity.threshold,
      ),
    );
    if (!run.success) {
      final lower = run.log.toLowerCase();
      if (lower.contains('matches no streams') ||
          lower.contains('does not contain any stream')) {
        throw const SceneDetectionException('This clip has no video to read.');
      }
      throw const SceneDetectionException("Could not read this clip's video.");
    }
    return toTimeline(clip: clip, sourceCuts: parseLog(run.log));
  }

  static String _seconds(Duration value) =>
      (value.inMicroseconds / 1000000).toStringAsFixed(3);
}
