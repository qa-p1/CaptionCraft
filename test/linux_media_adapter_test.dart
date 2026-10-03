import 'dart:async';
import 'dart:io';

import 'package:caption_craft/core/utils/ffmpeg_operation.dart';
import 'package:caption_craft/core/utils/ffmpeg_service.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Linux renders and probes audio/video paths with spaces and quotes',
    () async {
      final directory = await Directory.systemTemp.createTemp('linux_media_');
      addTearDown(() => directory.delete(recursive: true));
      final outputPath = "${directory.path}/creator's video.mp4";
      final progress = <double>[];
      final result = await FFmpegOperation().execute(
        [
          '-v',
          'error',
          '-y',
          '-f',
          'lavfi',
          '-i',
          'testsrc2=size=64x48:rate=12:duration=1',
          '-f',
          'lavfi',
          '-i',
          'sine=sample_rate=44100:duration=1',
          '-c:v',
          'libx264',
          '-threads',
          '1',
          '-c:a',
          'aac',
          '-shortest',
          outputPath,
        ],
        expectedDuration: const Duration(seconds: 1),
        onProgress: progress.add,
      );
      expect(
        ReturnCode.isSuccess(await result.getReturnCode()),
        isTrue,
        reason: await result.getAllLogsAsString(),
      );
      expect(progress, isNotEmpty);
      expect(progress.last, 1);
      expect(progress.every((value) => value >= 0 && value <= 1), isTrue);
      final info = await FFmpegService.getMediaInfo(outputPath);
      expect(info['width'], 64);
      expect(info['height'], 48);
      expect(info['durationMs'], closeTo(1000, 100));
      expect(info['frameRate'], 12);
      expect(info['hasAudio'], isTrue);
      expect(info['audioStreamCount'], 1);
      expect((info['audioStreams'] as List).single['sampleRate'], 44100);
      expect(info['fileSize'], greaterThan(0));
    },
    skip: !Platform.isLinux,
  );

  test(
    'Linux cancelling one render leaves the other process running',
    () async {
      final selected = FFmpegOperation();
      final unrelated = FFmpegOperation();
      final started = Completer<void>();
      final selectedResult = selected.execute(
        [
          '-v',
          'error',
          '-re',
          '-f',
          'lavfi',
          '-i',
          'sine=sample_rate=48000:duration=4',
          '-f',
          'null',
          '-',
        ],
        expectedDuration: const Duration(seconds: 4),
        onProgress: (_) {
          if (!started.isCompleted) started.complete();
        },
      );
      final unrelatedResult = unrelated.execute([
        '-v',
        'error',
        '-re',
        '-f',
        'lavfi',
        '-i',
        'sine=sample_rate=48000:duration=1',
        '-f',
        'null',
        '-',
      ]);
      await started.future.timeout(const Duration(seconds: 5));
      await selected.cancel();
      expect(
        ReturnCode.isCancel(await (await selectedResult).getReturnCode()),
        isTrue,
      );
      expect(
        ReturnCode.isSuccess(await (await unrelatedResult).getReturnCode()),
        isTrue,
      );
      expect(unrelated.isCancelled, isFalse);
    },
    skip: !Platform.isLinux,
  );

  test('Linux failed probe reports its real media error', () async {
    await expectLater(
      FFmpegService.getMediaInfo('/missing/captioncraft.mp4'),
      throwsA(
        predicate((error) => error.toString().contains('Could not read media')),
      ),
    );
  }, skip: !Platform.isLinux);

  test(
    'Linux renders filter graphs larger than the per-argument limit',
    () async {
      for (final complex in [true, false]) {
        final operation = FFmpegOperation();
        final result = await operation.execute([
          '-v',
          'error',
          '-f',
          'lavfi',
          '-i',
          'color=size=16x16:rate=1:duration=1',
          if (complex) ...[
            '-filter_complex',
            '[0:v]null${' ' * (160 * 1024)}[out]',
            '-map',
            '[out]',
          ] else ...[
            '-vf',
            'null${' ' * (160 * 1024)}',
          ],
          '-f',
          'null',
          '-',
        ]);
        expect(
          ReturnCode.isSuccess(await result.getReturnCode()),
          isTrue,
          reason: await result.getAllLogsAsString(),
        );
        expect(operation.activeFilterScriptPaths, isEmpty);
      }
    },
    skip: !Platform.isLinux,
  );

  test(
    'Linux retains filter scripts while running and removes them on cancel',
    () async {
      final operation = FFmpegOperation();
      final started = Completer<void>();
      final pending = operation.execute(
        [
          '-v',
          'error',
          '-re',
          '-f',
          'lavfi',
          '-i',
          'sine=sample_rate=48000:duration=4',
          '-af',
          'anull${' ' * (160 * 1024)}',
          '-f',
          'null',
          '-',
        ],
        expectedDuration: const Duration(seconds: 4),
        onProgress: (_) {
          if (!started.isCompleted) started.complete();
        },
      );
      await started.future.timeout(const Duration(seconds: 5));
      final scripts = operation.activeFilterScriptPaths;
      expect(scripts, hasLength(1));
      final script = File(scripts.single);
      expect(await script.exists(), isTrue);
      expect(await script.length(), greaterThan(128 * 1024));
      await operation.cancel();
      expect(
        ReturnCode.isCancel(await (await pending).getReturnCode()),
        isTrue,
      );
      expect(operation.activeFilterScriptPaths, isEmpty);
      expect(await script.exists(), isFalse);
      expect(await script.parent.exists(), isFalse);
    },
    skip: !Platform.isLinux,
  );
}
