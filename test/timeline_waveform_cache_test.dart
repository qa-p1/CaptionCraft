import 'dart:io';

import 'package:caption_craft/core/utils/timeline_waveform_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('native waveform maps the selected audio stream into a PNG', () async {
    try {
      final available = await Process.run('ffmpeg', ['-version']);
      if (available.exitCode != 0) {
        markTestSkipped('FFmpeg is unavailable.');
        return;
      }
    } on ProcessException {
      markTestSkipped('FFmpeg is unavailable.');
      return;
    }
    final directory = await Directory.systemTemp.createTemp('waveform_native_');
    addTearDown(() => directory.delete(recursive: true));
    final source = '${directory.path}/streams.mka';
    final created = await Process.run('ffmpeg', [
      '-v',
      'error',
      '-y',
      '-f',
      'lavfi',
      '-i',
      'anullsrc=r=44100:cl=mono:d=1',
      '-f',
      'lavfi',
      '-i',
      'sine=frequency=440:sample_rate=44100:duration=1',
      '-map',
      '0:a',
      '-map',
      '1:a',
      '-c:a',
      'pcm_s16le',
      source,
    ]);
    expect(created.exitCode, 0, reason: '${created.stderr}');
    final images = <List<int>>[];
    for (final stream in [0, 1]) {
      final output = '${directory.path}/wave$stream.png';
      final rendered = await Process.run('ffmpeg', [
        '-v',
        'error',
        ...TimelineWaveformCache.ffmpegArguments(
          sourcePath: source,
          outputPath: output,
          sourceStart: Duration.zero,
          sourceDuration: const Duration(seconds: 1),
          audioStreamIndex: stream,
          width: 320,
          height: 80,
        ),
      ]);
      expect(rendered.exitCode, 0, reason: '${rendered.stderr}');
      final decoded = await Process.run('ffmpeg', [
        '-v',
        'error',
        '-i',
        output,
        '-f',
        'rawvideo',
        '-pix_fmt',
        'rgba',
        '-',
      ], stdoutEncoding: null);
      expect(decoded.exitCode, 0, reason: '${decoded.stderr}');
      final pixels = decoded.stdout as List<int>;
      expect(pixels, hasLength(320 * 80 * 4));
      images.add(pixels);
    }
    // Silent and audible source streams must produce different amplitudes.
    expect(images[0], isNot(images[1]));
  });

  test(
    'cache identity includes source version, window, stream and density',
    () {
      String identity({
        String fingerprint = '100:1',
        int startMs = 0,
        int durationMs = 1000,
        int stream = 0,
        int width = 512,
      }) {
        return TimelineWaveformCache.cacheIdentity(
          sourcePath: '/media/audio.m4a',
          sourceFingerprint: fingerprint,
          sourceStart: Duration(milliseconds: startMs),
          sourceDuration: Duration(milliseconds: durationMs),
          audioStreamIndex: stream,
          width: width,
          height: 72,
        );
      }

      final baseline = identity();
      expect(identity(), baseline);
      expect(identity(fingerprint: '100:2'), isNot(baseline));
      expect(identity(startMs: 1), isNot(baseline));
      expect(identity(durationMs: 999), isNot(baseline));
      expect(identity(stream: 1), isNot(baseline));
      expect(identity(width: 1024), isNot(baseline));
    },
  );

  test('identical concurrent waveform requests render only once', () async {
    final directory = await Directory.systemTemp.createTemp(
      'caption_craft_waveform_test_',
    );
    addTearDown(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
    });
    var generations = 0;
    final cache = TimelineWaveformCache(
      directoryProvider: () async => directory,
      fingerprintResolver: (_) async => 'fixture-v1',
      generator:
          ({
            required sourcePath,
            required outputPath,
            required sourceStart,
            required sourceDuration,
            required audioStreamIndex,
            required width,
            required height,
          }) async {
            generations++;
            await File(outputPath).writeAsBytes([1, 2, 3, 4]);
            return true;
          },
    );

    final requests = [
      for (var index = 0; index < 12; index++)
        cache.waveformFor(
          sourcePath: '/fixtures/audio.m4a',
          sourceStart: const Duration(milliseconds: 250),
          sourceDuration: const Duration(seconds: 2),
          width: 800,
        ),
    ];
    final results = await Future.wait(requests);

    expect(generations, 1);
    expect(results.toSet(), hasLength(1));
    expect(await File(results.first).readAsBytes(), [1, 2, 3, 4]);

    final cached = await cache.waveformFor(
      sourcePath: '/fixtures/audio.m4a',
      sourceStart: const Duration(milliseconds: 250),
      sourceDuration: const Duration(seconds: 2),
      width: 800,
    );
    expect(cached, results.first);
    expect(generations, 1);
  });

  test('source invalidation and bounded cleanup are deterministic', () async {
    final directory = await Directory.systemTemp.createTemp(
      'caption_craft_waveform_bound_test_',
    );
    addTearDown(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
    });
    var version = 1;
    var generations = 0;
    final cache = TimelineWaveformCache(
      directoryProvider: () async => directory,
      fingerprintResolver: (_) async => 'fixture-v$version',
      maximumEntries: 2,
      maximumBytes: 1024,
      generator:
          ({
            required sourcePath,
            required outputPath,
            required sourceStart,
            required sourceDuration,
            required audioStreamIndex,
            required width,
            required height,
          }) async {
            generations++;
            await File(outputPath).writeAsBytes(List.filled(16, generations));
            return true;
          },
    );

    final first = await cache.waveformFor(
      sourcePath: '/fixtures/audio.m4a',
      sourceStart: Duration.zero,
      sourceDuration: const Duration(seconds: 1),
    );
    version = 2;
    final invalidated = await cache.waveformFor(
      sourcePath: '/fixtures/audio.m4a',
      sourceStart: Duration.zero,
      sourceDuration: const Duration(seconds: 1),
    );
    await cache.waveformFor(
      sourcePath: '/fixtures/audio.m4a',
      sourceStart: const Duration(seconds: 1),
      sourceDuration: const Duration(seconds: 1),
    );

    expect(first, isNot(invalidated));
    expect(generations, 3);
    final cachedFiles = directory
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.png'))
        .toList();
    expect(cachedFiles.length, lessThanOrEqualTo(2));
  });

  test(
    'cancelled source generation never commits its partial output',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'caption_craft_waveform_cancel_test_',
      );
      addTearDown(() async {
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      late TimelineWaveformCache cache;
      cache = TimelineWaveformCache(
        directoryProvider: () async => directory,
        fingerprintResolver: (_) async => 'fixture-v1',
        generator:
            ({
              required sourcePath,
              required outputPath,
              required sourceStart,
              required sourceDuration,
              required audioStreamIndex,
              required width,
              required height,
            }) async {
              await File(outputPath).writeAsBytes([1]);
              cache.cancelSource(sourcePath);
              return true;
            },
      );

      final result = await cache.waveformFor(
        sourcePath: '/fixtures/cancel.m4a',
        sourceStart: Duration.zero,
        sourceDuration: const Duration(seconds: 1),
      );

      expect(result, isEmpty);
      expect(directory.listSync().whereType<File>(), isEmpty);
    },
  );

  test('missing sources do not enqueue native waveform work', () async {
    var generations = 0;
    final cache = TimelineWaveformCache(
      fingerprintResolver: (_) async => 'missing',
      generator:
          ({
            required sourcePath,
            required outputPath,
            required sourceStart,
            required sourceDuration,
            required audioStreamIndex,
            required width,
            required height,
          }) async {
            generations++;
            return true;
          },
    );

    expect(
      await cache.waveformFor(
        sourcePath: '/missing/audio.m4a',
        sourceStart: Duration.zero,
        sourceDuration: const Duration(seconds: 1),
      ),
      isEmpty,
    );
    expect(generations, 0);
  });

  test('the FFmpeg command renders a real waveform PNG', () async {
    final directory = await Directory.systemTemp.createTemp('cc-wave-');
    addTearDown(() => directory.delete(recursive: true));
    final source = '${directory.path}/av.mp4';
    final ProcessResult made;
    try {
      // A clip with both picture and sound, like a phone recording.
      made = await Process.run('ffmpeg', [
        '-v',
        'error',
        '-y',
        '-f',
        'lavfi',
        '-i',
        'testsrc=size=160x90:rate=10:duration=2',
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=440:duration=2',
        '-shortest',
        source,
      ]);
    } on ProcessException {
      markTestSkipped('FFmpeg is unavailable.');
      return;
    }
    expect(made.exitCode, 0, reason: made.stderr.toString());
    final output = '${directory.path}/wave.png';
    final result = await Process.run('ffmpeg', [
      '-v',
      'error',
      ...TimelineWaveformCache.ffmpegArguments(
        sourcePath: source,
        outputPath: output,
        sourceStart: const Duration(milliseconds: 250),
        sourceDuration: const Duration(seconds: 1),
        audioStreamIndex: 0,
        width: 320,
        height: 48,
      ),
    ]);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    expect(File(output).lengthSync(), greaterThan(0));
  });
}
