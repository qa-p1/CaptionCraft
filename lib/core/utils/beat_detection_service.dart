import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:path/path.dart' as p;

import '../../features/editor/models/timeline_models.dart';
import 'audio_sync_service.dart';

/// A readable reason beats could not be found in a clip.
class BeatDetectionException implements Exception {
  const BeatDetectionException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Tempo and beat positions of a piece of audio. Times are relative to the
/// start of the analysed audio.
class BeatAnalysis {
  const BeatAnalysis({
    required this.bpm,
    required this.beats,
    required this.confidence,
    this.downbeats = const [],
    this.downbeatPhase = 0,
  });

  static const BeatAnalysis none = BeatAnalysis(
    bpm: 0,
    beats: [],
    confidence: 0,
  );

  /// Beats per minute; 0 when no tempo was found.
  final double bpm;

  final List<Duration> beats;

  /// Every 4th beat, starting on the strongest of the four phases.
  final List<Duration> downbeats;

  /// Index (0–3) of the first downbeat in [beats].
  final int downbeatPhase;

  /// 0–1: how clearly the audio repeats at [bpm].
  final double confidence;

  bool get isConfident => confidence >= BeatDetector.minimumConfidence;
}

/// Which beats to use.
enum BeatSpacing {
  every('Every beat'),
  everySecond('Every 2nd'),
  bars('Every 4th (bars)');

  const BeatSpacing(this.label);

  final String label;
}

/// Beat tracking: spectral-flux onsets, autocorrelation tempo and dynamic
/// programming beat placement (Ellis 2007, as in librosa).
final class BeatDetector {
  const BeatDetector._();

  static const int frameSize = 1024;
  static const int hop = 256;
  static const double minimumBpm = 60;
  static const double maximumBpm = 200;

  /// Tempos below this are too unclear to cut to.
  static const double minimumConfidence = 0.3;

  /// Spectral flux peaks slightly before the audible attack, because a
  /// centred window "hears" a transient as soon as it enters the frame.
  /// Measured on rendered click tracks.
  static const double _latencySeconds = 0.012;

  /// Number of log-spaced frequency bands the spectrum is pooled into.
  static const int _bands = 40;

  static BeatAnalysis analyse(Float32List mono, int sampleRate) {
    if (sampleRate <= 0 || mono.length < frameSize * 4) {
      return BeatAnalysis.none;
    }
    var energy = 0.0;
    for (final sample in mono) {
      energy += sample * sample;
    }
    if (math.sqrt(energy / mono.length) < 1e-4) return BeatAnalysis.none;

    final fps = sampleRate / hop;
    final envelope = onsetEnvelope(mono, sampleRate);
    if (envelope.length < fps * 2) return BeatAnalysis.none;

    final tempo = _estimateTempo(envelope, fps);
    if (tempo == null) return BeatAnalysis.none;
    final period = fps * 60 / tempo.bpm;
    final frames = _trackBeats(envelope, period);
    if (frames.isEmpty) {
      return BeatAnalysis(bpm: tempo.bpm, beats: const [], confidence: 0);
    }

    Duration toTime(double frame) => Duration(
      microseconds: math
          .max(0, ((frame * hop / sampleRate) + _latencySeconds) * 1e6)
          .round(),
    );
    final beats = [for (final frame in frames) toTime(frame)];

    // Downbeats: the phase (of four) whose beats carry the strongest onsets.
    var phase = 0;
    var bestStrength = double.negativeInfinity;
    for (var candidate = 0; candidate < 4; candidate++) {
      var sum = 0.0;
      var count = 0;
      for (var i = candidate; i < frames.length; i += 4) {
        sum += envelope[frames[i].round().clamp(0, envelope.length - 1)];
        count++;
      }
      final strength = count == 0 ? double.negativeInfinity : sum / count;
      if (strength > bestStrength) {
        bestStrength = strength;
        phase = candidate;
      }
    }
    return BeatAnalysis(
      bpm: tempo.bpm,
      beats: beats,
      downbeats: [for (var i = phase; i < beats.length; i += 4) beats[i]],
      downbeatPhase: phase,
      confidence: tempo.confidence,
    );
  }

  /// Onset strength per hop: half-wave-rectified rise of the log-magnitude
  /// spectrum (pooled into log-spaced bands), high-passed and normalised to
  /// unit variance. Frame `t` is centred on sample `t * hop`.
  static Float64List onsetEnvelope(Float32List mono, int sampleRate) {
    final frames = 1 + mono.length ~/ hop;
    final window = Float64List(frameSize);
    for (var i = 0; i < frameSize; i++) {
      window[i] = 0.5 - 0.5 * math.cos(2 * math.pi * i / frameSize);
    }
    // Band edges in FFT bins, log-spaced from ~40 Hz to Nyquist.
    final binHz = sampleRate / frameSize;
    final lowBin = math.max(1, (40 / binHz).floor());
    final highBin = frameSize ~/ 2;
    final edges = <int>[];
    for (var band = 0; band <= _bands; band++) {
      final edge = (lowBin * math.pow(highBin / lowBin, band / _bands))
          .round()
          .clamp(lowBin, highBin);
      edges.add(edge);
    }

    final re = Float64List(frameSize);
    final im = Float64List(frameSize);
    final previous = Float64List(_bands);
    final current = Float64List(_bands);
    final flux = Float64List(frames);
    for (var frame = 0; frame < frames; frame++) {
      final centre = frame * hop;
      final start = centre - frameSize ~/ 2;
      for (var i = 0; i < frameSize; i++) {
        final index = start + i;
        re[i] = index >= 0 && index < mono.length
            ? mono[index] * window[i]
            : 0.0;
        im[i] = 0;
      }
      AudioSync.fft(re, im);
      for (var band = 0; band < _bands; band++) {
        final from = edges[band];
        final to = math.max(from + 1, edges[band + 1]);
        var power = 0.0;
        for (var bin = from; bin < to && bin <= highBin; bin++) {
          power += re[bin] * re[bin] + im[bin] * im[bin];
        }
        final magnitude = math.sqrt(power / (to - from));
        current[band] = math.log(1 + 10 * magnitude);
      }
      if (frame > 0) {
        var rise = 0.0;
        for (var band = 0; band < _bands; band++) {
          final delta = current[band] - previous[band];
          if (delta > 0) rise += delta;
        }
        flux[frame] = rise;
      }
      previous.setAll(0, current);
    }

    // Remove the slowly varying part (local mean over ~0.5 s), keep rises.
    final radius = math.max(1, (0.25 * sampleRate / hop).round());
    final prefix = Float64List(frames + 1);
    for (var i = 0; i < frames; i++) {
      prefix[i + 1] = prefix[i] + flux[i];
    }
    final out = Float64List(frames);
    for (var i = 0; i < frames; i++) {
      final from = math.max(0, i - radius);
      final to = math.min(frames, i + radius + 1);
      final mean = (prefix[to] - prefix[from]) / (to - from);
      final value = flux[i] - mean;
      out[i] = value > 0 ? value : 0;
    }
    var sum = 0.0;
    for (final value in out) {
      sum += value * value;
    }
    final rms = math.sqrt(sum / frames);
    if (rms < 1e-12) return Float64List(frames);
    for (var i = 0; i < frames; i++) {
      out[i] /= rms;
    }
    return out;
  }

  /// Tempo by autocorrelation of [envelope], scored as a comb over the first
  /// four multiples of the beat period and weighted toward 120 BPM (one
  /// octave standard deviation) to settle octave ambiguity.
  static ({double bpm, double confidence})? _estimateTempo(
    Float64List envelope,
    double fps,
  ) {
    const harmonics = 4;
    final maxLag = (fps * 60 / minimumBpm * harmonics).ceil() + 2;
    if (envelope.length <= maxLag) {
      // Too short for the full comb; still try with what there is.
      if (envelope.length < fps * 60 / minimumBpm + 2) return null;
    }
    var mean = 0.0;
    for (final value in envelope) {
      mean += value;
    }
    mean /= envelope.length;
    final centred = Float64List(envelope.length);
    for (var i = 0; i < envelope.length; i++) {
      centred[i] = envelope[i] - mean;
    }
    final lags = math.min(maxLag, envelope.length - 1);
    final ac = Float64List(lags + 1);
    for (var lag = 0; lag <= lags; lag++) {
      var sum = 0.0;
      for (var i = lag; i < centred.length; i++) {
        sum += centred[i] * centred[i - lag];
      }
      ac[lag] = sum;
    }
    if (ac[0] <= 1e-12) return null;
    for (var lag = lags; lag >= 0; lag--) {
      ac[lag] /= ac[0];
    }

    double? at(double lag) {
      if (lag < 0 || lag > lags) return null;
      final low = lag.floor();
      final high = math.min(lags, low + 1);
      final fraction = lag - low;
      return ac[low] * (1 - fraction) + ac[high] * fraction;
    }

    var bestBpm = 0.0;
    var bestScore = double.negativeInfinity;
    var bestStrength = 0.0;
    for (var bpm = minimumBpm; bpm <= maximumBpm + 1e-9; bpm += 0.05) {
      final period = fps * 60 / bpm;
      var sum = 0.0;
      var count = 0;
      for (var k = 1; k <= harmonics; k++) {
        final value = at(period * k);
        if (value == null) break;
        sum += value;
        count++;
      }
      if (count == 0) continue;
      final strength = sum / count;
      final octaves = math.log(bpm / 120) / math.ln2;
      final score = strength * math.exp(-0.5 * octaves * octaves);
      if (score > bestScore) {
        bestScore = score;
        bestBpm = bpm;
        bestStrength = strength;
      }
    }
    if (bestBpm == 0) return null;
    final confidence = ((bestStrength - 0.05) / 0.25).clamp(0.0, 1.0);
    return (
      bpm: (bestBpm * 100).round() / 100,
      confidence: confidence.toDouble(),
    );
  }

  /// Dynamic-programming beat tracker: beats sit on strong onsets while the
  /// gap between them stays close to [period] frames. Returns fractional
  /// frame positions.
  static List<double> _trackBeats(Float64List envelope, double period) {
    const tightness = 100.0;
    final length = envelope.length;
    // Light smoothing so the tracker prefers the centre of an onset.
    final local = Float64List(length);
    final sigma = math.max(0.5, period / 32);
    final radius = (sigma * 3).ceil();
    final kernel = [
      for (var i = -radius; i <= radius; i++)
        math.exp(-0.5 * (i / sigma) * (i / sigma)),
    ];
    for (var i = 0; i < length; i++) {
      var sum = 0.0;
      for (var k = -radius; k <= radius; k++) {
        final index = i + k;
        if (index < 0 || index >= length) continue;
        sum += envelope[index] * kernel[k + radius];
      }
      local[i] = sum;
    }

    final cumulative = Float64List(length);
    final backlink = Int32List(length);
    var maxLocal = 0.0;
    for (final value in local) {
      if (value > maxLocal) maxLocal = value;
    }
    var started = false;
    final minGap = math.max(1, (period / 2).round());
    final maxGap = math.max(minGap + 1, (period * 2).round());
    for (var t = 0; t < length; t++) {
      var best = double.negativeInfinity;
      var link = -1;
      for (var gap = minGap; gap <= maxGap; gap++) {
        final previous = t - gap;
        if (previous < 0) break;
        final logRatio = math.log(gap / period);
        final score = cumulative[previous] - tightness * logRatio * logRatio;
        if (score > best) {
          best = score;
          link = previous;
        }
      }
      // Do not link across the silence before the music starts.
      if (!started && local[t] < 0.01 * maxLocal) link = -1;
      if (local[t] >= 0.01 * maxLocal) started = true;
      cumulative[t] = local[t] + (link >= 0 ? best : 0);
      backlink[t] = link;
    }

    // Last beat: the latest local maximum of the cumulative score that is
    // at least half the median of all such maxima.
    final maxima = <int>[];
    for (var t = 1; t < length - 1; t++) {
      if (cumulative[t] > cumulative[t - 1] &&
          cumulative[t] >= cumulative[t + 1]) {
        maxima.add(t);
      }
    }
    if (maxima.isEmpty) return const [];
    final values = [for (final t in maxima) cumulative[t]]..sort();
    final median = values[values.length ~/ 2];
    var last = maxima.last;
    for (var i = maxima.length - 1; i >= 0; i--) {
      if (cumulative[maxima[i]] >= 0.5 * median) {
        last = maxima[i];
        break;
      }
    }
    final beats = <int>[];
    for (var t = last; t >= 0; t = backlink[t]) {
      beats.add(t);
      if (backlink[t] >= t) break;
    }
    final ordered = beats.reversed.toList();

    // Trim weak beats at either end (fade-ins, tails).
    var sum = 0.0;
    for (final value in local) {
      sum += value * value;
    }
    final threshold = 0.5 * math.sqrt(sum / length);
    var first = 0;
    while (first < ordered.length && local[ordered[first]] < threshold) {
      first++;
    }
    var end = ordered.length;
    while (end > first && local[ordered[end - 1]] < threshold) {
      end--;
    }
    final kept = ordered.sublist(first, end);

    // Refine each beat onto the onset peak nearby, with sub-frame precision.
    final refined = <double>[];
    for (final frame in kept) {
      var peak = frame;
      final reach = math.max(1, (period / 8).round());
      for (
        var i = math.max(0, frame - reach);
        i <= math.min(length - 1, frame + reach);
        i++
      ) {
        if (envelope[i] > envelope[peak]) peak = i;
      }
      if (envelope[peak] < 1) {
        refined.add(frame.toDouble());
        continue;
      }
      var offset = 0.0;
      if (peak > 0 && peak < length - 1) {
        final left = envelope[peak - 1];
        final centre = envelope[peak];
        final right = envelope[peak + 1];
        final denominator = left - 2 * centre + right;
        if (denominator.abs() > 1e-12) {
          offset = (0.5 * (left - right) / denominator).clamp(-0.5, 0.5);
        }
      }
      final position = peak + offset;
      if (refined.isNotEmpty && position - refined.last < period / 2) {
        continue;
      }
      refined.add(position);
    }
    return refined;
  }
}

/// Decodes a clip's audio with FFmpeg and finds its beats off the UI isolate.
final class BeatDetectionService {
  const BeatDetectionService._();

  static const int sampleRate = 11025;

  /// Only the first 15 minutes of a long clip are analysed.
  static const Duration maximumAnalysis = Duration(minutes: 15);

  /// Shorter audio does not hold enough beats to measure a tempo.
  static const Duration minimumLength = Duration(seconds: 3);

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

  /// Why the beats of [clip] cannot be detected, or null when they can.
  static String? unsupportedReason(TimelineClip clip) {
    if (!clip.type.canCarryAudio) {
      return '"${clip.label}" has no audio to find beats in.';
    }
    if (clip.isReversed) {
      return '"${clip.label}" plays reversed; beat detection needs forward '
          'audio.';
    }
    if (clip.freezeFrame) {
      return '"${clip.label}" is a freeze frame and has no moving audio.';
    }
    if (clip.playbackRate <= 0) {
      return '"${clip.label}" has no usable playback speed.';
    }
    if (clip.duration < minimumLength) {
      return '"${clip.label}" is too short. Beat detection needs at least '
          '3 seconds of music.';
    }
    return null;
  }

  static Future<FfmpegRun> _ffmpegKitRunner(List<String> arguments) async {
    final session = await FFmpegKit.executeWithArguments(arguments);
    final code = await session.getReturnCode();
    final log = await session.getAllLogsAsString() ?? '';
    return FfmpegRun(success: ReturnCode.isSuccess(code), log: log);
  }

  /// Beats of the source range [sourceStart, sourceStart + sourceDuration),
  /// relative to [sourceStart] in source time.
  static Future<BeatAnalysis> analyseSource({
    required String sourcePath,
    required Duration sourceStart,
    required Duration sourceDuration,
    FfmpegRunner? runner,
  }) async {
    final directory = await Directory.systemTemp.createTemp('cc-beats-');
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
      final length = exists ? await file.length() : 0;
      if (!run.success || length == 0) {
        if (_mentionsNoAudio(run.log) || (run.success && length == 0)) {
          throw const BeatDetectionException(
            'This clip has no audio to find beats in.',
          );
        }
        throw const BeatDetectionException("Could not read this clip's audio.");
      }
      if (length ~/ 4 < sampleRate * minimumLength.inSeconds) {
        throw const BeatDetectionException(
          'This audio is too short. Beat detection needs at least 3 seconds '
          'of music.',
        );
      }
      // The task closes over the path alone so nothing unsendable crosses
      // isolates.
      return await Isolate.run(_analysisTask(output));
    } finally {
      try {
        await directory.delete(recursive: true);
      } catch (_) {
        // A leftover temp file must not fail the analysis.
      }
    }
  }

  static Future<BeatAnalysis> Function() _analysisTask(String path) =>
      () async {
        final bytes = await File(path).readAsBytes();
        final data = ByteData.sublistView(bytes);
        final samples = Float32List(bytes.length ~/ 4);
        for (var i = 0; i < samples.length; i++) {
          final value = data.getFloat32(i * 4, Endian.little);
          samples[i] = value.isFinite ? value : 0;
        }
        return BeatDetector.analyse(samples, sampleRate);
      };

  /// Maps source-relative [beats] of [clip] onto the timeline through its
  /// playback rate, nudged by [offset]; only beats inside the clip remain.
  static List<Duration> toTimeline({
    required TimelineClip clip,
    required List<Duration> beats,
    Duration offset = Duration.zero,
  }) {
    final rate = clip.playbackRate <= 0 ? 1.0 : clip.playbackRate;
    final result = <Duration>[];
    for (final beat in beats) {
      final at =
          clip.startTime +
          Duration(microseconds: (beat.inMicroseconds / rate).round()) +
          offset;
      if (at < clip.startTime || at >= clip.endTime) continue;
      result.add(at);
    }
    return result;
  }

  /// Keeps every beat, every 2nd or every 4th, starting on the downbeat.
  static List<Duration> thin(
    List<Duration> beats,
    BeatSpacing spacing, {
    int downbeatPhase = 0,
  }) {
    final step = switch (spacing) {
      BeatSpacing.every => 1,
      BeatSpacing.everySecond => 2,
      BeatSpacing.bars => 4,
    };
    if (step == 1) return List.of(beats);
    final phase = downbeatPhase % step;
    return [for (var i = phase; i < beats.length; i += step) beats[i]];
  }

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
