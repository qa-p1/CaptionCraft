import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:caption_craft/core/utils/audio_sync_service.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const int pcmRate = 8000;

/// Deterministic "recording": noise bursts and claps at uneven times over a
/// low noise floor, [seconds] long.
Float32List scene({required double seconds, int seed = 3}) {
  final random = math.Random(seed);
  final samples = Float32List((seconds * pcmRate).round());
  for (var i = 0; i < samples.length; i++) {
    samples[i] = (random.nextDouble() * 2 - 1) * 0.01;
  }
  var t = 0.3;
  while (t < seconds - 0.5) {
    final length = 0.05 + random.nextDouble() * 0.4;
    final level = 0.2 + random.nextDouble() * 0.8;
    final start = (t * pcmRate).round();
    final end = math.min(samples.length, ((t + length) * pcmRate).round());
    for (var i = start; i < end; i++) {
      final decay = math.exp(-(i - start) / (pcmRate * 0.08));
      samples[i] += (random.nextDouble() * 2 - 1) * level * decay;
    }
    t += length + 0.15 + random.nextDouble() * 0.9;
  }
  return samples;
}

/// [source] starting [delaySeconds] later (positive) or earlier (negative),
/// with its own noise floor, [seconds] long.
Float32List shifted(
  Float32List source,
  double delaySeconds, {
  required double seconds,
  int seed = 99,
}) {
  final random = math.Random(seed);
  final out = Float32List((seconds * pcmRate).round());
  final shift = (delaySeconds * pcmRate).round();
  for (var i = 0; i < out.length; i++) {
    final from = i - shift;
    final value = from >= 0 && from < source.length ? source[from] : 0.0;
    out[i] = value * 0.7 + (random.nextDouble() * 2 - 1) * 0.01;
  }
  return out;
}

Float32List env(Float32List pcm) =>
    AudioSync.envelope(pcm, sampleRate: pcmRate);

void main() {
  group('AudioSync.envelope', () {
    test('produces 200 frames per second, normalised', () {
      final pcm = scene(seconds: 10);
      final envelope = env(pcm);
      expect(envelope.length, closeTo(2000, 1));
      final mean = envelope.reduce((a, b) => a + b) / envelope.length;
      expect(mean.abs(), lessThan(1e-3));
    });

    test('silence gives a flat envelope instead of NaN', () {
      final envelope = env(Float32List(8000));
      expect(envelope.every((value) => value == 0), isTrue);
    });
  });

  group('AudioSync.align', () {
    final reference = scene(seconds: 30);
    final refEnv = env(reference);

    test('recovers a positive delay within one envelope frame', () {
      final other = shifted(reference, 2.345, seconds: 28);
      final result = AudioSync.align(refEnv, env(other));
      // The other recording hears each event 2.345 s later, so it has to
      // move 2.345 s earlier to line up.
      expect(result.offset.inMicroseconds / 1e6, closeTo(-2.345, 0.005));
      expect(result.confidence, greaterThan(AudioSync.minimumConfidence));
    });

    test('recovers a negative delay (other started recording later)', () {
      final other = shifted(reference, -4.2, seconds: 20);
      final result = AudioSync.align(refEnv, env(other));
      expect(result.offset.inMicroseconds / 1e6, closeTo(4.2, 0.005));
      expect(result.confidence, greaterThan(AudioSync.minimumConfidence));
    });

    test('unrelated audio is refused as low confidence', () {
      final unrelated = scene(seconds: 25, seed: 41);
      final result = AudioSync.align(refEnv, env(unrelated));
      expect(result.confidence, lessThan(AudioSync.minimumConfidence));
    });

    test('silence against audio is refused as low confidence', () {
      final result = AudioSync.align(refEnv, env(Float32List(8000 * 10)));
      expect(result.confidence, lessThan(AudioSync.minimumConfidence));
      expect(result.offset, Duration.zero);
    });

    test('offsets beyond maxLag are not reported', () {
      final other = shifted(reference, 6, seconds: 22);
      final result = AudioSync.align(
        refEnv,
        env(other),
        maxLag: const Duration(seconds: 3),
      );
      expect(result.offset.inMilliseconds.abs(), lessThanOrEqualTo(3000));
      expect(result.confidence, lessThan(AudioSync.minimumConfidence));
    });

    test('too-short inputs are refused without throwing', () {
      final result = AudioSync.align(Float32List(10), Float32List(10));
      expect(result.confidence, 0);
    });

    test('long inputs are decimated and still land on the frame', () {
      // 12 minutes of envelope at 200 Hz, built directly so the test is fast.
      final random = math.Random(5);
      final long = Float32List(200 * 60 * 12);
      for (var i = 0; i < long.length; i++) {
        long[i] = random.nextDouble() < 0.02 ? random.nextDouble() : 0;
      }
      const lag = 1234; // frames: other hears events 6.17 s later.
      final other = Float32List(long.length - 3000);
      for (var i = 0; i < other.length; i++) {
        final from = i - lag;
        other[i] = from >= 0 ? long[from] : 0;
      }
      final watch = Stopwatch()..start();
      final result = AudioSync.align(long, other);
      watch.stop();
      expect(result.offset.inMicroseconds / 1e6, closeTo(-6.17, 0.005));
      expect(result.confidence, greaterThan(AudioSync.minimumConfidence));
      expect(watch.elapsed, lessThan(const Duration(seconds: 20)));
    });
  });

  group('AudioSyncService', () {
    test('decodes the clip source range to mono 8 kHz float PCM', () {
      final args = AudioSyncService.buildArguments(
        sourcePath: '/media/a.mp4',
        sourceStart: const Duration(milliseconds: 1500),
        sourceDuration: const Duration(seconds: 20),
        outputPath: '/tmp/out.f32',
      );
      expect(args, containsAllInOrder(['-ss', '1.500', '-t', '20.000']));
      expect(args, containsAllInOrder(['-i', '/media/a.mp4']));
      expect(args, containsAllInOrder(['-ac', '1', '-ar', '8000']));
      expect(args, containsAllInOrder(['-f', 'f32le', '/tmp/out.f32']));
    });

    test('caps how much of a long clip is analysed', () {
      final args = AudioSyncService.buildArguments(
        sourcePath: 'a',
        sourceStart: Duration.zero,
        sourceDuration: const Duration(hours: 2),
        outputPath: 'o',
      );
      final seconds = double.parse(args[args.indexOf('-t') + 1]);
      expect(seconds, AudioSyncService.maximumAnalysis.inMilliseconds / 1000);
    });

    test('refuses reversed and frozen clips', () {
      TimelineClip clip({bool reversed = false, bool frozen = false}) =>
          TimelineClip(
            id: 'c',
            trackId: 't',
            type: TimelineTrackType.video,
            label: 'Cam',
            startTime: Duration.zero,
            endTime: const Duration(seconds: 5),
            isReversed: reversed,
            freezeFrame: frozen,
          );
      expect(AudioSyncService.unsupportedReason(clip()), isNull);
      expect(
        AudioSyncService.unsupportedReason(clip(reversed: true)),
        isNotNull,
      );
      expect(AudioSyncService.unsupportedReason(clip(frozen: true)), isNotNull);
    });

    test(
      'finds a real delay between two rendered files within 10 ms',
      () async {
        final directory = await Directory.systemTemp.createTemp('cc-sync-');
        addTearDown(() => directory.delete(recursive: true));
        final reference = p.join(directory.path, 'ref.wav');
        final delayed = p.join(directory.path, 'cam-b.mp4');
        // Bursty, decaying noise so the recording has clear onsets.
        const source =
            'anoisesrc=d=14:c=pink:r=48000:a=0.6:seed=11,'
            "volume='if(lt(mod(t*1.7+sin(t*3.1),1),0.35),1,0.05)':eval=frame";
        try {
          final first = await Process.run('ffmpeg', [
            '-y',
            '-f',
            'lavfi',
            '-i',
            source,
            reference,
          ]);
          if (first.exitCode != 0) {
            markTestSkipped('FFmpeg is unavailable: ${first.stderr}');
            return;
          }
          final second = await Process.run('ffmpeg', [
            '-y',
            '-f',
            'lavfi',
            '-i',
            'testsrc=size=160x120:rate=25:duration=15',
            '-i',
            reference,
            '-af',
            'adelay=1370:all=1',
            '-c:v',
            'mpeg4',
            '-c:a',
            'aac',
            '-shortest',
            delayed,
          ]);
          expect(second.exitCode, 0, reason: second.stderr.toString());
        } on ProcessException {
          markTestSkipped('FFmpeg is unavailable.');
          return;
        }

        Future<FfmpegRun> runner(List<String> arguments) async {
          final run = await Process.run('ffmpeg', arguments);
          return FfmpegRun(
            success: run.exitCode == 0,
            log: '${run.stdout}${run.stderr}',
          );
        }

        Set<String> syncTemps() => Directory.systemTemp
            .listSync()
            .map((entry) => entry.path)
            .where((path) => p.basename(path).startsWith('cc-audio-sync-'))
            .toSet();
        final tempsBefore = syncTemps();
        final refEnv = await AudioSyncService.extractEnvelope(
          sourcePath: reference,
          sourceStart: Duration.zero,
          sourceDuration: const Duration(seconds: 14),
          runner: runner,
        );
        final otherEnv = await AudioSyncService.extractEnvelope(
          sourcePath: delayed,
          sourceStart: Duration.zero,
          sourceDuration: const Duration(seconds: 15),
          runner: runner,
        );
        final result = AudioSync.align(refEnv, otherEnv);
        expect(result.offset.inMicroseconds / 1000, closeTo(-1370, 10));
        expect(result.confidence, greaterThan(AudioSync.minimumConfidence));
        // Temporary PCM files are cleaned up.
        expect(syncTemps().difference(tempsBefore), isEmpty);
      },
    );

    test('a file without audio gives a readable error', () async {
      final directory = await Directory.systemTemp.createTemp('cc-sync-');
      addTearDown(() => directory.delete(recursive: true));
      final silentVideo = p.join(directory.path, 'video-only.mp4');
      try {
        final run = await Process.run('ffmpeg', [
          '-y',
          '-f',
          'lavfi',
          '-i',
          'testsrc=size=160x120:rate=25:duration=2',
          '-c:v',
          'mpeg4',
          silentVideo,
        ]);
        if (run.exitCode != 0) {
          markTestSkipped('FFmpeg is unavailable.');
          return;
        }
      } on ProcessException {
        markTestSkipped('FFmpeg is unavailable.');
        return;
      }
      Future<FfmpegRun> runner(List<String> arguments) async {
        final run = await Process.run('ffmpeg', arguments);
        return FfmpegRun(
          success: run.exitCode == 0,
          log: '${run.stdout}${run.stderr}',
        );
      }

      await expectLater(
        AudioSyncService.extractEnvelope(
          sourcePath: silentVideo,
          sourceStart: Duration.zero,
          sourceDuration: const Duration(seconds: 2),
          runner: runner,
        ),
        throwsA(
          isA<AudioSyncException>().having(
            (error) => error.message,
            'message',
            contains('no audio'),
          ),
        ),
      );
    });
  });
}
