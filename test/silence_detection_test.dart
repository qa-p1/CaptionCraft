import 'dart:io';

import 'package:caption_craft/core/utils/silence_detection_service.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/services/timeline_range_removal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

void main() {
  const settings = SilenceDetectionSettings(
    padding: Duration(milliseconds: 100),
  );

  test('parses closed and trailing silences from the FFmpeg log', () {
    const log = '''
[silencedetect @ 0x1] silence_start: 0
[silencedetect @ 0x1] silence_end: 0.42 | silence_duration: 0.42
size=N/A time=00:00:03.00
[silencedetect @ 0x1] silence_start: 1.5
[silencedetect @ 0x1] silence_end: 2.75 | silence_duration: 1.25
[silencedetect @ 0x1] silence_start: 5.1
''';
    expect(SilenceDetectionService.parseLog(log, s(6)), [
      TimelineSpan(s(0), s(0.42)),
      TimelineSpan(s(1.5), s(2.75)),
      TimelineSpan(s(5.1), s(6)),
    ]);
  });

  test('maps to timeline time, pads speech and trims open ends fully', () {
    final clip = TimelineClip(
      id: 'c',
      trackId: 't',
      type: TimelineTrackType.video,
      label: 'c',
      startTime: s(10),
      endTime: s(13),
      sourceDuration: s(6),
      playbackRate: 2,
    );
    final spans = SilenceDetectionService.toTimelineSpans(
      clip: clip,
      silences: [
        TimelineSpan(s(0), s(0.4)),
        TimelineSpan(s(1.5), s(2.75)),
        TimelineSpan(s(3), s(3.2)),
        TimelineSpan(s(5.2), s(6)),
      ],
      settings: settings,
    );
    expect(
      spans,
      [
        // Leading silence: no padding on the clip edge.
        TimelineSpan(s(10), s(10.1)),
        // 1.5s–2.75s of source at 2x is 0.75s–1.375s of clip time.
        TimelineSpan(s(10.85), s(11.275)),
        // Trailing silence runs to the clip end.
        TimelineSpan(s(12.7), s(13)),
      ].where((span) => span.duration >= s(0.15)).toList(),
    );
  });

  test('finds a real pause in rendered audio', () async {
    final directory = await Directory.systemTemp.createTemp('cc-silence-');
    addTearDown(() => directory.delete(recursive: true));
    final source = p.join(directory.path, 'speech.m4a');
    try {
      final fixture = await Process.run('ffmpeg', [
        '-y',
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=440:duration=4',
        '-af',
        "volume=enable='between(t,1,2.5)':volume=0",
        '-c:a',
        'aac',
        source,
      ]);
      if (fixture.exitCode != 0) {
        markTestSkipped('FFmpeg is unavailable.');
        return;
      }
    } on ProcessException {
      markTestSkipped('FFmpeg is unavailable.');
      return;
    }
    final run = await Process.run(
      'ffmpeg',
      SilenceDetectionService.buildArguments(
        sourcePath: source,
        sourceStart: Duration.zero,
        sourceDuration: s(4),
        settings: settings,
      ),
    );
    expect(run.exitCode, 0, reason: run.stderr.toString());
    final silences = SilenceDetectionService.parseLog(
      run.stderr.toString(),
      s(4),
    );
    expect(silences, hasLength(1));
    expect(silences.single.start.inMilliseconds, closeTo(1000, 60));
    expect(silences.single.end.inMilliseconds, closeTo(2500, 60));
  });
}
