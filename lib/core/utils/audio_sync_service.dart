import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:path/path.dart' as p;

import '../../features/editor/models/timeline_models.dart';

/// Outcome of one FFmpeg invocation.
class FfmpegRun {
  const FfmpegRun({required this.success, required this.log});

  final bool success;
  final String log;
}

typedef FfmpegRunner = Future<FfmpegRun> Function(List<String> arguments);

/// A readable reason audio sync cannot analyse a clip.
class AudioSyncException implements Exception {
  const AudioSyncException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Audio alignment maths: onset envelopes and normalised cross-correlation.
final class AudioSync {
  const AudioSync._();

  /// Envelope frames per second (one RMS value per 5 ms).
  static const int envelopeRate = 200;

  /// Matches below this are too ambiguous to apply.
  static const double minimumConfidence = 0.3;

  /// Inputs longer than this are matched coarse-to-fine to bound the work.
  static const Duration decimateAbove = Duration(minutes: 10);

  /// Onset envelope of mono [pcm]: RMS per 1/[envRate] s, then the
  /// half-wave-rectified first difference (how much louder each frame got),
  /// normalised to zero mean and unit variance. Silence gives zeros.
  static Float32List envelope(
    Float32List pcm, {
    required int sampleRate,
    int envRate = envelopeRate,
  }) {
    final hop = math.max(1, (sampleRate / envRate).round());
    final frames = pcm.length ~/ hop;
    if (frames < 2) return Float32List(0);
    final rms = Float64List(frames);
    for (var frame = 0; frame < frames; frame++) {
      var sum = 0.0;
      final start = frame * hop;
      for (var i = start; i < start + hop; i++) {
        final value = pcm[i];
        sum += value * value;
      }
      rms[frame] = math.sqrt(sum / hop);
    }
    final onset = Float64List(frames);
    for (var frame = 1; frame < frames; frame++) {
      final rise = rms[frame] - rms[frame - 1];
      onset[frame] = rise > 0 ? rise : 0;
    }
    return _standardise(onset);
  }

  /// Finds how [otherEnv] lines up with [refEnv]: an event at time t in the
  /// other recording happens at t + offset in the reference. Moving the other
  /// clip by offset (relative to the reference start) lines them up.
  ///
  /// Confidence is 0–1: how far the best match stands above the best match
  /// at a clearly different offset (more than 0.25 s away), scaled down when
  /// the correlation itself is weak (a peak at or below 0.2 scores 0).
  static ({Duration offset, double confidence}) align(
    Float32List refEnv,
    Float32List otherEnv, {
    int envRate = envelopeRate,
    Duration maxLag = const Duration(seconds: 60),
  }) {
    const none = (offset: Duration.zero, confidence: 0.0);
    final minimumFrames = envRate; // One second.
    if (refEnv.length < minimumFrames || otherEnv.length < minimumFrames) {
      return none;
    }
    final ref = _standardise(Float64List.fromList(refEnv));
    final other = _standardise(Float64List.fromList(otherEnv));
    if (_isFlat(ref) || _isFlat(other)) return none;

    final maxLagFrames = (maxLag.inMicroseconds * envRate / 1e6).round();
    final limitFrames = (decimateAbove.inMicroseconds * envRate / 1e6).round();
    final factor = math.max(
      1,
      (math.max(ref.length, other.length) / limitFrames).ceil(),
    );

    // Coarse pass (or the only pass when no decimation is needed).
    final coarseRef = factor == 1 ? ref : _decimate(ref, factor);
    final coarseOther = factor == 1 ? other : _decimate(other, factor);
    final coarse = _nccAllLags(
      coarseRef,
      coarseOther,
      maxLag: (maxLagFrames / factor).ceil(),
    );
    if (coarse == null) return none;
    final exclusion = math.max(2, (0.25 * envRate / factor).round());
    final best = coarse.best;
    var second = 0.0;
    for (var i = 0; i < coarse.values.length; i++) {
      final lag = coarse.firstLag + i;
      if ((lag - best).abs() <= exclusion) continue;
      final value = coarse.values[i];
      if (value.isFinite && value > second) second = value;
    }
    var peakLag = best * factor;
    var peak = coarse.valueAt(best)!;
    var fraction = 0.0;
    if (factor > 1) {
      // Refine at full resolution around the coarse peak.
      var refined = double.negativeInfinity;
      final values = <int, double>{};
      for (var lag = peakLag - 2 * factor; lag <= peakLag + 2 * factor; lag++) {
        if (lag.abs() > maxLagFrames) continue;
        final value = _nccAt(ref, other, lag);
        if (value == null) continue;
        values[lag] = value;
        if (value > refined) {
          refined = value;
          peakLag = lag;
        }
      }
      if (refined.isFinite) peak = refined;
      fraction = _parabola(values[peakLag - 1], peak, values[peakLag + 1]);
    } else {
      fraction = _parabola(
        coarse.valueAt(best - 1),
        peak,
        coarse.valueAt(best + 1),
      );
    }
    if (!(peak > 0)) return none;
    final distinct = (1 - math.max(0.0, second) / peak).clamp(0.0, 1.0);
    // Unrelated audio peaks around 0.15–0.3; a real match well above.
    final strength = ((peak - 0.2) / 0.2).clamp(0.0, 1.0);
    final confidence = distinct * strength;

    final frames = peakLag + fraction;
    return (
      offset: Duration(microseconds: (frames * 1e6 / envRate).round()),
      confidence: confidence.toDouble(),
    );
  }

  static double _parabola(double? left, double centre, double? right) {
    if (left == null || right == null || !left.isFinite || !right.isFinite) {
      return 0;
    }
    final denominator = left - 2 * centre + right;
    if (denominator.abs() < 1e-12) return 0;
    final shift = 0.5 * (left - right) / denominator;
    return shift.clamp(-0.5, 0.5).toDouble();
  }

  static Float32List _standardise(Float64List values) {
    if (values.isEmpty) return Float32List(0);
    var mean = 0.0;
    for (final value in values) {
      mean += value;
    }
    mean /= values.length;
    var variance = 0.0;
    for (final value in values) {
      variance += (value - mean) * (value - mean);
    }
    variance /= values.length;
    final out = Float32List(values.length);
    if (variance < 1e-18) return out;
    final scale = 1 / math.sqrt(variance);
    for (var i = 0; i < values.length; i++) {
      out[i] = (values[i] - mean) * scale;
    }
    return out;
  }

  static bool _isFlat(Float32List values) => values.every((v) => v == 0);

  static Float32List _decimate(Float32List values, int factor) {
    final out = Float32List(values.length ~/ factor);
    for (var i = 0; i < out.length; i++) {
      var sum = 0.0;
      for (var j = 0; j < factor; j++) {
        sum += values[i * factor + j];
      }
      out[i] = sum / factor;
    }
    return out;
  }

  /// Lags where `other[i]` lines up with `ref[i + lag]` must overlap by at
  /// least this many frames to count.
  static int _minimumOverlap(int refLength, int otherLength) {
    final shorter = math.min(refLength, otherLength);
    return math.max(math.min(shorter, 8), (shorter * 0.4).round());
  }

  static double? _nccAt(Float32List ref, Float32List other, int lag) {
    final start = math.max(0, -lag);
    final end = math.min(other.length, ref.length - lag);
    if (end - start < _minimumOverlap(ref.length, other.length)) return null;
    var dot = 0.0, refEnergy = 0.0, otherEnergy = 0.0;
    for (var i = start; i < end; i++) {
      final a = ref[i + lag];
      final b = other[i];
      dot += a * b;
      refEnergy += a * a;
      otherEnergy += b * b;
    }
    final norm = math.sqrt(refEnergy * otherEnergy);
    return norm < 1e-12 ? null : dot / norm;
  }

  /// Normalised cross-correlation for every lag within ±[maxLag] frames,
  /// computed with an FFT and running energy sums.
  static _Correlation? _nccAllLags(
    Float32List ref,
    Float32List other, {
    required int maxLag,
  }) {
    final minimumOverlap = _minimumOverlap(ref.length, other.length);
    final firstLag = math.max(-maxLag, minimumOverlap - other.length);
    final lastLag = math.min(maxLag, ref.length - minimumOverlap);
    if (lastLag < firstLag) return null;

    var size = 1;
    while (size < ref.length + other.length) {
      size <<= 1;
    }
    final aRe = Float64List(size), aIm = Float64List(size);
    final bRe = Float64List(size), bIm = Float64List(size);
    for (var i = 0; i < ref.length; i++) {
      aRe[i] = ref[i];
    }
    for (var i = 0; i < other.length; i++) {
      bRe[i] = other[i];
    }
    _fft(aRe, aIm, inverse: false);
    _fft(bRe, bIm, inverse: false);
    // A · conj(B) gives sum_i ref[i + lag] * other[i] at index lag mod size.
    for (var i = 0; i < size; i++) {
      final re = aRe[i] * bRe[i] + aIm[i] * bIm[i];
      final im = aIm[i] * bRe[i] - aRe[i] * bIm[i];
      aRe[i] = re;
      aIm[i] = im;
    }
    _fft(aRe, aIm, inverse: true);

    final refSquares = Float64List(ref.length + 1);
    for (var i = 0; i < ref.length; i++) {
      refSquares[i + 1] = refSquares[i] + ref[i] * ref[i];
    }
    final otherSquares = Float64List(other.length + 1);
    for (var i = 0; i < other.length; i++) {
      otherSquares[i + 1] = otherSquares[i] + other[i] * other[i];
    }

    final values = Float64List(lastLag - firstLag + 1);
    var best = firstLag;
    var bestValue = double.negativeInfinity;
    for (var lag = firstLag; lag <= lastLag; lag++) {
      final start = math.max(0, -lag);
      final end = math.min(other.length, ref.length - lag);
      final refEnergy = refSquares[end + lag] - refSquares[start + lag];
      final otherEnergy = otherSquares[end] - otherSquares[start];
      final norm = math.sqrt(refEnergy * otherEnergy);
      final dot = aRe[lag >= 0 ? lag : size + lag] / size;
      final value = norm < 1e-9 ? double.nan : dot / norm;
      values[lag - firstLag] = value;
      if (value.isFinite && value > bestValue) {
        bestValue = value;
        best = lag;
      }
    }
    if (!bestValue.isFinite) return null;
    return _Correlation(firstLag: firstLag, values: values, best: best);
  }

  /// In-place iterative radix-2 FFT; [re] and [im] lengths are a power of 2.
  /// Shared with beat detection.
  static void fft(Float64List re, Float64List im, {bool inverse = false}) =>
      _fft(re, im, inverse: inverse);

  static void _fft(Float64List re, Float64List im, {required bool inverse}) {
    final n = re.length;
    for (var i = 1, j = 0; i < n; i++) {
      var bit = n >> 1;
      for (; j & bit != 0; bit >>= 1) {
        j ^= bit;
      }
      j ^= bit;
      if (i < j) {
        final tr = re[i];
        re[i] = re[j];
        re[j] = tr;
        final ti = im[i];
        im[i] = im[j];
        im[j] = ti;
      }
    }
    for (var length = 2; length <= n; length <<= 1) {
      final angle = 2 * math.pi / length * (inverse ? 1 : -1);
      final wRe = math.cos(angle), wIm = math.sin(angle);
      final half = length >> 1;
      for (var start = 0; start < n; start += length) {
        var curRe = 1.0, curIm = 0.0;
        for (var k = 0; k < half; k++) {
          final a = start + k;
          final b = a + half;
          final tRe = re[b] * curRe - im[b] * curIm;
          final tIm = re[b] * curIm + im[b] * curRe;
          re[b] = re[a] - tRe;
          im[b] = im[a] - tIm;
          re[a] += tRe;
          im[a] += tIm;
          final nextRe = curRe * wRe - curIm * wIm;
          curIm = curRe * wIm + curIm * wRe;
          curRe = nextRe;
        }
      }
    }
  }
}

class _Correlation {
  _Correlation({
    required this.firstLag,
    required this.values,
    required this.best,
  });

  final int firstLag;
  final Float64List values;
  final int best;

  double? valueAt(int lag) {
    final index = lag - firstLag;
    if (index < 0 || index >= values.length) return null;
    final value = values[index];
    return value.isFinite ? value : null;
  }
}

/// Decodes clip audio with FFmpeg and turns it into onset envelopes.
final class AudioSyncService {
  const AudioSyncService._();

  static const int sampleRate = 8000;

  /// Only the first part of a long clip is analysed; matching needs a shared
  /// stretch, not the whole recording.
  static const Duration maximumAnalysis = Duration(minutes: 12);

  static List<String> buildArguments({
    required String sourcePath,
    required Duration sourceStart,
    required Duration sourceDuration,
    required String outputPath,
  }) {
    final duration = sourceDuration > maximumAnalysis
        ? maximumAnalysis
        : sourceDuration;
    return [
      '-hide_banner',
      '-nostats',
      '-y',
      '-ss',
      _seconds(sourceStart),
      '-t',
      _seconds(duration),
      '-i',
      sourcePath,
      '-vn',
      '-sn',
      '-dn',
      '-ac',
      '1',
      '-ar',
      '$sampleRate',
      '-f',
      'f32le',
      outputPath,
    ];
  }

  /// Why [clip] cannot be synced by its audio, or null when it can.
  static String? unsupportedReason(TimelineClip clip) {
    if (clip.isReversed) {
      return '"${clip.label}" plays reversed; audio sync needs forward audio.';
    }
    if (clip.freezeFrame) {
      return '"${clip.label}" is a freeze frame and has no moving audio.';
    }
    if (clip.playbackRate <= 0) {
      return '"${clip.label}" has no usable playback speed.';
    }
    return null;
  }

  static Future<FfmpegRun> _ffmpegKitRunner(List<String> arguments) async {
    final session = await FFmpegKit.executeWithArguments(arguments);
    final code = await session.getReturnCode();
    final log = await session.getAllLogsAsString() ?? '';
    return FfmpegRun(success: ReturnCode.isSuccess(code), log: log);
  }

  /// Onset envelope (200 Hz) of the source range of a clip's audio.
  static Future<Float32List> extractEnvelope({
    required String sourcePath,
    required Duration sourceStart,
    required Duration sourceDuration,
    FfmpegRunner? runner,
  }) async {
    final directory = await Directory.systemTemp.createTemp('cc-audio-sync-');
    try {
      final output = p.join(directory.path, 'audio.f32');
      final run = await (runner ?? _ffmpegKitRunner)(
        buildArguments(
          sourcePath: sourcePath,
          sourceStart: sourceStart,
          sourceDuration: sourceDuration,
          outputPath: output,
        ),
      );
      final file = File(output);
      final exists = await file.exists();
      if (!run.success || !exists || await file.length() == 0) {
        if (_mentionsNoAudio(run.log) ||
            (run.success && !exists) ||
            (exists && await file.length() == 0)) {
          throw const AudioSyncException('This clip has no audio to sync.');
        }
        throw const AudioSyncException("Could not read this clip's audio.");
      }
      // Decode off the UI isolate. The task closes over the path alone so
      // nothing unsendable (FFmpeg sessions, runners) crosses isolates.
      return await Isolate.run(_envelopeTask(output));
    } finally {
      try {
        await directory.delete(recursive: true);
      } catch (_) {
        // A leftover temp file must not fail the sync.
      }
    }
  }

  static Future<Float32List> Function() _envelopeTask(String path) => () async {
    final bytes = await File(path).readAsBytes();
    final data = ByteData.sublistView(bytes);
    final samples = Float32List(bytes.length ~/ 4);
    for (var i = 0; i < samples.length; i++) {
      samples[i] = data.getFloat32(i * 4, Endian.little);
    }
    return AudioSync.envelope(samples, sampleRate: sampleRate);
  };

  static bool _mentionsNoAudio(String log) {
    final lower = log.toLowerCase();
    return lower.contains('does not contain any stream') ||
        lower.contains('matches no streams') ||
        lower.contains('output file is empty') ||
        lower.contains('no audio');
  }

  static String _seconds(Duration value) =>
      (value.inMicroseconds / 1000000).toStringAsFixed(3);
}
