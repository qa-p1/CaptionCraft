import 'dart:io';

import 'package:caption_craft/core/utils/audio_sync_service.dart';
import 'package:caption_craft/core/utils/scene_detection_service.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Duration s(num seconds) => Duration(microseconds: (seconds * 1e6).round());

TimelineClip clip({
  num start = 0,
  num end = 10,
  num sourceStart = 0,
  double rate = 1,
  bool reversed = false,
  bool frozen = false,
  TimelineTrackType type = TimelineTrackType.video,
}) => TimelineClip(
  id: 'clip',
  trackId: 'base',
  type: type,
  label: 'Holiday',
  startTime: s(start),
  endTime: s(end),
  sourceStartTime: s(sourceStart),
  sourceDuration: s((end - start) * rate),
  playbackRate: rate,
  isReversed: reversed,
  freezeFrame: frozen,
);

// Recorded from `ffmpeg ... -vf "select='gt(scene,0.35)',showinfo"`.
const recordedLog = '''
Input #0, lavfi, from 'color=c=red:s=160x120:d=2':
  Duration: N/A, start: 0.000000, bitrate: N/A
[Parsed_showinfo_1 @ 0x5581b0f0a2c0] config in time_base: 1/25, frame_rate: 25/1
[Parsed_showinfo_1 @ 0x5581b0f0a2c0] config out time_base: 0/0, frame_rate: 0/0
[Parsed_showinfo_1 @ 0x5581b0f0a2c0] n:   0 pts:     50 pts_time:2       duration:      1 duration_time:0.04    fmt:yuv420p cl:left sar:1/1 s:160x120 i:P iskey:1 type:I checksum:F1D8A0A5 plane_checksum:[6E30E5AA 0E8C59C5 2BE65FE7] mean:[150 44 109] stdev:[0.0 0.0 0.0]
[Parsed_showinfo_1 @ 0x5581b0f0a2c0] color_range:tv color_space:bt470bg color_primaries:unknown color_trc:unknown
[Parsed_showinfo_1 @ 0x5581b0f0a2c0] n:   1 pts:    100 pts_time:4.04    duration:      1 duration_time:0.04    fmt:yuv420p cl:left sar:1/1 s:160x120 i:P iskey:0 type:P checksum:80F4C9D5 plane_checksum:[BD1C7E61 4C1A2BEC 0F3A1F88] mean:[41 240 110] stdev:[0.0 0.0 0.0]
[out#0/null @ 0x5581b0f0b140] video:0KiB audio:0KiB subtitle:0KiB other streams:0KiB
frame=    2 fps=0.0 q=-0.0 Lsize=N/A time=00:00:05.96 bitrate=N/A speed= 300x
''';

void main() {
  group('SceneDetectionService.parseLog', () {
    test('reads the pts_time of every selected frame', () {
      expect(SceneDetectionService.parseLog(recordedLog), [s(2), s(4.04)]);
    });

    test('ignores other lines and handles exponent notation', () {
      expect(SceneDetectionService.parseLog('frame=10 time=00:00:01\n'), []);
      expect(
        SceneDetectionService.parseLog(
          '[Parsed_showinfo_2 @ 0x1] n:   0 pts:  9 pts_time:1.5e-01 x\n'
          '[Parsed_showinfo_2 @ 0x1] n:   1 pts:  9 pts_time:nan x\n'
          '[Parsed_showinfo_2 @ 0x1] n:   0 pts:  9 pts_time:0.15 x\n',
        ),
        [s(0.15)],
      );
    });
  });

  group('SceneDetectionService.toTimeline', () {
    test('maps through the clip start and keeps cuts away from the edges', () {
      final cuts = SceneDetectionService.toTimeline(
        clip: clip(start: 5, end: 15),
        sourceCuts: [s(0.1), s(0.3), s(4), s(9.8), s(9.9)],
      );
      expect(cuts, [s(5.3), s(9)]);
    });

    test('2x speed halves the source times', () {
      final cuts = SceneDetectionService.toTimeline(
        clip: clip(start: 1, end: 6, rate: 2),
        sourceCuts: [s(2), s(6), s(9)],
      );
      expect(cuts, [s(2), s(4), s(5.5)]);
    });

    test('drops cuts closer than half a second to the one before', () {
      final cuts = SceneDetectionService.toTimeline(
        clip: clip(end: 20),
        sourceCuts: [s(2), s(2.2), s(2.49), s(2.6), s(5), s(5.5)],
      );
      expect(cuts, [s(2), s(2.6), s(5), s(5.5)]);
    });

    test('drops cuts outside the clip and sorts', () {
      final cuts = SceneDetectionService.toTimeline(
        clip: clip(end: 10),
        sourceCuts: [s(7), s(3), s(12), s(-1)],
      );
      expect(cuts, [s(3), s(7)]);
    });
  });

  group('SceneDetectionService rules', () {
    test('presets map to thresholds', () {
      expect(SceneSensitivity.sensitive.threshold, 0.25);
      expect(SceneSensitivity.normal.threshold, 0.35);
      expect(SceneSensitivity.strict.threshold, 0.5);
    });

    test('builds the select/showinfo command on the source range', () {
      final arguments = SceneDetectionService.buildArguments(
        sourcePath: 'in.mp4',
        sourceStart: s(1.5),
        sourceDuration: s(8),
        threshold: 0.35,
      );
      expect(arguments[arguments.indexOf('-ss') + 1], '1.500');
      expect(arguments[arguments.indexOf('-t') + 1], '8.000');
      expect(arguments, contains('-an'));
      expect(
        arguments[arguments.indexOf('-vf') + 1],
        contains("select='gt(scene,0.350)',showinfo"),
      );
      expect(arguments.sublist(arguments.length - 3), ['-f', 'null', '-']);
    });

    test('refuses images, reversed and frozen clips readably', () {
      expect(SceneDetectionService.unsupportedReason(clip()), isNull);
      expect(
        SceneDetectionService.unsupportedReason(
          clip(type: TimelineTrackType.image),
        ),
        contains('video'),
      );
      expect(
        SceneDetectionService.unsupportedReason(clip(reversed: true)),
        contains('reversed'),
      );
      expect(
        SceneDetectionService.unsupportedReason(clip(frozen: true)),
        contains('freeze'),
      );
      expect(
        SceneDetectionService.unsupportedReason(clip(end: 0.6)),
        contains('short'),
      );
    });
  });

  group('SceneDetectionService with real FFmpeg', () {
    Future<FfmpegRun> runner(List<String> arguments) async {
      final run = await Process.run('ffmpeg', arguments);
      return FfmpegRun(
        success: run.exitCode == 0,
        log: '${run.stdout}${run.stderr}',
      );
    }

    late Directory directory;
    late String video;
    var available = true;

    setUpAll(() async {
      directory = await Directory.systemTemp.createTemp('cc-scene-test-');
      video = p.join(directory.path, 'three-scenes.mp4');
      try {
        // Black 0–2 s, white 2–4.4 s, navy 4.4–7 s at 25 fps. FFmpeg scores
        // scene changes on brightness, so the colours differ in luma.
        final run = await Process.run('ffmpeg', [
          '-y',
          '-f',
          'lavfi',
          '-i',
          'color=c=black:s=160x120:r=25:d=2',
          '-f',
          'lavfi',
          '-i',
          'color=c=white:s=160x120:r=25:d=2.4',
          '-f',
          'lavfi',
          '-i',
          'color=c=navy:s=160x120:r=25:d=2.6',
          '-filter_complex',
          '[0:v][1:v][2:v]concat=n=3:v=1:a=0[v]',
          '-map',
          '[v]',
          '-c:v',
          'mpeg4',
          '-q:v',
          '2',
          video,
        ]);
        available = run.exitCode == 0;
      } on ProcessException {
        available = false;
      }
    });

    tearDownAll(() async {
      await directory.delete(recursive: true);
    });

    test('finds both colour changes within one frame', () async {
      if (!available) {
        markTestSkipped('FFmpeg is unavailable.');
        return;
      }
      final cuts = await SceneDetectionService.detect(
        clip: clip(start: 10, end: 17),
        sourcePath: video,
        sensitivity: SceneSensitivity.normal,
        runner: runner,
      );
      expect(cuts, hasLength(2));
      expect(cuts[0].inMicroseconds / 1e6, closeTo(12, 0.04));
      expect(cuts[1].inMicroseconds / 1e6, closeTo(14.4, 0.04));
    });

    test('a trimmed source start shifts the cuts with it', () async {
      if (!available) {
        markTestSkipped('FFmpeg is unavailable.');
        return;
      }
      // The clip shows source 1–7 s from timeline 0.
      final cuts = await SceneDetectionService.detect(
        clip: clip(start: 0, end: 6, sourceStart: 1),
        sourcePath: video,
        sensitivity: SceneSensitivity.strict,
        runner: runner,
      );
      expect(cuts, hasLength(2));
      expect(cuts[0].inMicroseconds / 1e6, closeTo(1, 0.04));
      expect(cuts[1].inMicroseconds / 1e6, closeTo(3.4, 0.04));
    });

    test('a file without video says so', () async {
      if (!available) {
        markTestSkipped('FFmpeg is unavailable.');
        return;
      }
      final audio = p.join(directory.path, 'tone.wav');
      final made = await Process.run('ffmpeg', [
        '-y',
        '-f',
        'lavfi',
        '-i',
        'sine=d=3',
        audio,
      ]);
      expect(made.exitCode, 0);
      await expectLater(
        SceneDetectionService.detect(
          clip: clip(end: 3),
          sourcePath: audio,
          sensitivity: SceneSensitivity.normal,
          runner: runner,
        ),
        throwsA(
          isA<SceneDetectionException>().having(
            (error) => error.message,
            'message',
            contains('no video'),
          ),
        ),
      );
    });

    test('an unreadable file gives a readable error', () async {
      await expectLater(
        SceneDetectionService.detect(
          clip: clip(),
          sourcePath: p.join(directory.path, 'missing.mp4'),
          sensitivity: SceneSensitivity.normal,
          runner: runner,
        ),
        throwsA(isA<SceneDetectionException>()),
      );
    });
  });
}
