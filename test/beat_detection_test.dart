import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:caption_craft/core/utils/audio_sync_service.dart';
import 'package:caption_craft/core/utils/beat_detection_service.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const int rate = BeatDetectionService.sampleRate;

Duration s(num seconds) => Duration(microseconds: (seconds * 1e6).round());

/// A click track: a short decaying 1.2 kHz burst on every beat (accented
/// every 4th), softer off-beat ticks, over a noise floor.
Float32List clickTrack({
  required double bpm,
  double seconds = 24,
  double firstBeat = 0.37,
  double noise = 0.03,
  bool offbeats = true,
  int seed = 7,
}) {
  final random = math.Random(seed);
  final samples = Float32List((seconds * rate).round());
  for (var i = 0; i < samples.length; i++) {
    samples[i] = (random.nextDouble() * 2 - 1) * noise;
  }
  void burst(double at, double level, double hz) {
    final start = (at * rate).round();
    final length = (0.06 * rate).round();
    for (var i = 0; i < length && start + i < samples.length; i++) {
      final t = i / rate;
      samples[start + i] +=
          level * math.exp(-t / 0.012) * math.sin(2 * math.pi * hz * t);
    }
  }

  final period = 60 / bpm;
  var index = 0;
  for (var t = firstBeat; t < seconds - 0.1; t += period, index++) {
    burst(t, index % 4 == 0 ? 0.9 : 0.6, 1200);
    if (offbeats) burst(t + period / 2, 0.15, 5000);
  }
  return samples;
}

List<double> expectedBeats(double bpm, double seconds, double firstBeat) => [
  for (var t = firstBeat; t < seconds - 0.1; t += 60 / bpm) t,
];

/// Share of [truth] that has a detected beat within [tolerance] seconds.
double recall(List<Duration> detected, List<double> truth, double tolerance) {
  final times = detected.map((d) => d.inMicroseconds / 1e6).toList();
  var hits = 0;
  for (final t in truth) {
    if (times.any((d) => (d - t).abs() <= tolerance)) hits++;
  }
  return hits / truth.length;
}

double precision(List<Duration> detected, List<double> truth, double tol) {
  if (detected.isEmpty) return 0;
  var hits = 0;
  for (final d in detected) {
    final t = d.inMicroseconds / 1e6;
    if (truth.any((value) => (value - t).abs() <= tol)) hits++;
  }
  return hits / detected.length;
}

TimelineClip musicClip({
  Duration start = Duration.zero,
  Duration end = const Duration(seconds: 10),
  Duration sourceStart = Duration.zero,
  double playbackRate = 1,
  bool reversed = false,
  bool frozen = false,
}) => TimelineClip(
  id: 'music',
  trackId: 'audio',
  type: TimelineTrackType.audio,
  label: 'Song',
  startTime: start,
  endTime: end,
  sourceStartTime: sourceStart,
  sourceDuration: Duration(
    microseconds: ((end - start).inMicroseconds * playbackRate).round(),
  ),
  playbackRate: playbackRate,
  isReversed: reversed,
  freezeFrame: frozen,
);

void main() {
  group('BeatDetector.analyse', () {
    for (final bpm in [90.0, 120.0, 140.0]) {
      test('finds the tempo and beats of a $bpm BPM click track', () {
        const seconds = 24.0;
        const first = 0.37;
        final analysis = BeatDetector.analyse(
          clickTrack(bpm: bpm, seconds: seconds, firstBeat: first),
          rate,
        );
        expect(analysis.bpm, closeTo(bpm, 2));
        final truth = expectedBeats(bpm, seconds, first);
        expect(recall(analysis.beats, truth, 0.035), greaterThanOrEqualTo(0.9));
        expect(
          precision(analysis.beats, truth, 0.035),
          greaterThanOrEqualTo(0.9),
        );
        expect(
          analysis.confidence,
          greaterThan(BeatDetector.minimumConfidence),
        );
      });
    }

    test('works without off-beat ticks and with heavier noise', () {
      final analysis = BeatDetector.analyse(
        clickTrack(bpm: 104, noise: 0.08, offbeats: false, seed: 3),
        rate,
      );
      expect(analysis.bpm, closeTo(104, 2));
      final truth = expectedBeats(104, 24, 0.37);
      expect(recall(analysis.beats, truth, 0.035), greaterThanOrEqualTo(0.9));
    });

    test('downbeats fall on the accented beats', () {
      final analysis = BeatDetector.analyse(clickTrack(bpm: 120), rate);
      final accented = [
        for (var i = 0; i < 48; i += 4) 0.37 + i * 0.5,
      ].where((t) => t < 23.9).toList();
      expect(analysis.downbeats, isNotEmpty);
      expect(
        precision(analysis.downbeats, accented, 0.035),
        greaterThanOrEqualTo(0.9),
      );
    });

    test('silence gives no beats and no confidence', () {
      final analysis = BeatDetector.analyse(Float32List(rate * 10), rate);
      expect(analysis.beats, isEmpty);
      expect(analysis.bpm, 0);
      expect(analysis.confidence, lessThan(BeatDetector.minimumConfidence));
    });

    test('steady noise has no confident tempo', () {
      final random = math.Random(5);
      final noise = Float32List(rate * 12);
      for (var i = 0; i < noise.length; i++) {
        noise[i] = (random.nextDouble() * 2 - 1) * 0.3;
      }
      final analysis = BeatDetector.analyse(noise, rate);
      expect(analysis.confidence, lessThan(BeatDetector.minimumConfidence));
    });

    test('very short input does not throw', () {
      final analysis = BeatDetector.analyse(Float32List(100), rate);
      expect(analysis.beats, isEmpty);
    });
  });

  group('BeatDetectionService mapping', () {
    final beats = [s(0.5), s(1), s(2), s(5), s(9.5), s(12)];

    test('places source beats after the clip start at normal speed', () {
      final clip = musicClip(start: s(3), end: s(13));
      expect(BeatDetectionService.toTimeline(clip: clip, beats: beats), [
        s(3.5),
        s(4),
        s(5),
        s(8),
        s(12.5),
      ]);
    });

    test('2x speed halves the gaps; beats past the clip end are dropped', () {
      final clip = musicClip(start: s(1), end: s(4), playbackRate: 2);
      // Visible source range is 6 s long: 0.5, 1, 2, 5 fit.
      expect(BeatDetectionService.toTimeline(clip: clip, beats: beats), [
        s(1.25),
        s(1.5),
        s(2),
        s(3.5),
      ]);
    });

    test('an offset nudges every beat and keeps them inside the clip', () {
      final clip = musicClip(start: s(3), end: s(8));
      expect(
        BeatDetectionService.toTimeline(
          clip: clip,
          beats: [s(0), s(1), s(4.95)],
          offset: const Duration(milliseconds: 100),
        ),
        [s(3.1), s(4.1)],
      );
      expect(
        BeatDetectionService.toTimeline(
          clip: clip,
          beats: [s(0.05), s(1)],
          offset: const Duration(milliseconds: -100),
        ),
        [s(3.9)],
      );
    });

    test('thins beats to every 2nd or 4th starting on the downbeat', () {
      final all = [for (var i = 0; i < 10; i++) s(i)];
      expect(
        BeatDetectionService.thin(all, BeatSpacing.every, downbeatPhase: 1),
        all,
      );
      expect(
        BeatDetectionService.thin(
          all,
          BeatSpacing.everySecond,
          downbeatPhase: 1,
        ),
        [s(1), s(3), s(5), s(7), s(9)],
      );
      expect(
        BeatDetectionService.thin(all, BeatSpacing.bars, downbeatPhase: 2),
        [s(2), s(6)],
      );
    });

    test('refuses reversed, frozen and too-short clips readably', () {
      expect(BeatDetectionService.unsupportedReason(musicClip()), isNull);
      expect(
        BeatDetectionService.unsupportedReason(musicClip(reversed: true)),
        contains('reversed'),
      );
      expect(
        BeatDetectionService.unsupportedReason(musicClip(frozen: true)),
        contains('freeze'),
      );
      expect(
        BeatDetectionService.unsupportedReason(musicClip(end: s(2.5))),
        contains('3 seconds'),
      );
    });

    test('caps the decoded range at 15 minutes', () {
      final arguments = BeatDetectionService.buildArguments(
        sourcePath: 'song.mp3',
        sourceStart: s(2),
        sourceDuration: const Duration(minutes: 40),
        outputPath: 'out.f32',
      );
      expect(arguments[arguments.indexOf('-t') + 1], '900.000');
      expect(arguments[arguments.indexOf('-ss') + 1], '2.000');
      expect(arguments[arguments.indexOf('-ar') + 1], '$rate');
    });
  });

  group('BeatDetectionService with real FFmpeg', () {
    Future<FfmpegRun> runner(List<String> arguments) async {
      final run = await Process.run('ffmpeg', arguments);
      return FfmpegRun(
        success: run.exitCode == 0,
        log: '${run.stdout}${run.stderr}',
      );
    }

    Set<String> beatTemps() => Directory.systemTemp
        .listSync()
        .map((entry) => entry.path)
        .where((path) => p.basename(path).startsWith('cc-beats-'))
        .toSet();

    test('detects 120 BPM in a rendered click track', () async {
      final directory = await Directory.systemTemp.createTemp('cc-beat-test-');
      addTearDown(() => directory.delete(recursive: true));
      final wav = p.join(directory.path, 'clicks.wav');
      try {
        // A 2 ms 1 kHz blip every 0.5 s starting at 0.25 s, over pink noise.
        final run = await Process.run('ffmpeg', [
          '-y',
          '-f',
          'lavfi',
          '-i',
          "aevalsrc='0.8*sin(2*PI*1000*t)*lt(mod(t-0.25+1,0.5),0.03)"
              "*exp(-mod(t-0.25+1,0.5)*120)':s=44100:d=20",
          '-f',
          'lavfi',
          '-i',
          'anoisesrc=d=20:c=pink:r=44100:a=0.02:seed=4',
          '-filter_complex',
          'amix=inputs=2:normalize=0',
          wav,
        ]);
        if (run.exitCode != 0) {
          markTestSkipped('FFmpeg is unavailable: ${run.stderr}');
          return;
        }
      } on ProcessException {
        markTestSkipped('FFmpeg is unavailable.');
        return;
      }
      final before = beatTemps();
      // Analyse from 3 s into the file: beats then sit at 0.25 + k/2 s.
      final analysis = await BeatDetectionService.analyseSource(
        sourcePath: wav,
        sourceStart: s(3),
        sourceDuration: s(15),
        runner: runner,
      );
      expect(analysis.bpm, closeTo(120, 2));
      final truth = [for (var t = 0.25; t < 14.9; t += 0.5) t];
      expect(recall(analysis.beats, truth, 0.035), greaterThanOrEqualTo(0.9));
      expect(beatTemps().difference(before), isEmpty);
    });

    test('a file without audio gives a readable error', () async {
      final directory = await Directory.systemTemp.createTemp('cc-beat-test-');
      addTearDown(() => directory.delete(recursive: true));
      final video = p.join(directory.path, 'video-only.mp4');
      try {
        final run = await Process.run('ffmpeg', [
          '-y',
          '-f',
          'lavfi',
          '-i',
          'testsrc=size=160x120:rate=25:duration=4',
          '-c:v',
          'mpeg4',
          video,
        ]);
        if (run.exitCode != 0) {
          markTestSkipped('FFmpeg is unavailable.');
          return;
        }
      } on ProcessException {
        markTestSkipped('FFmpeg is unavailable.');
        return;
      }
      final before = beatTemps();
      await expectLater(
        BeatDetectionService.analyseSource(
          sourcePath: video,
          sourceStart: Duration.zero,
          sourceDuration: s(4),
          runner: runner,
        ),
        throwsA(
          isA<BeatDetectionException>().having(
            (error) => error.message,
            'message',
            contains('no audio'),
          ),
        ),
      );
      expect(beatTemps().difference(before), isEmpty);
    });
  });
}
