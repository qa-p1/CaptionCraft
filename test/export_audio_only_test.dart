import 'dart:convert';
import 'dart:io';

import 'package:caption_craft/core/utils/audio_export_encoders.dart';
import 'package:caption_craft/core/utils/export_output_transaction.dart';
import 'package:caption_craft/core/utils/timeline_export_service.dart';
import 'package:caption_craft/features/editor/models/export_settings.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('audio-only export settings', () {
    test('every audio format is audio-only with its own extension', () {
      const expected = {
        ExportFormat.audioAac: 'm4a',
        ExportFormat.audioMp3: 'mp3',
        ExportFormat.audioWav: 'wav',
        ExportFormat.audioFlac: 'flac',
      };
      for (final entry in expected.entries) {
        final settings = ExportSettings(format: entry.key);
        expect(settings.isAudioOnly, isTrue, reason: '${entry.key}');
        expect(settings.isVideo, isFalse);
        expect(settings.isGif, isFalse);
        expect(settings.fileExtension, entry.value);
        expect(ExportSettings.audioFormats, contains(entry.key));
      }
      expect(const ExportSettings().isAudioOnly, isFalse);
      expect(const ExportSettings().isVideo, isTrue);
    });

    test(
      'an audio export always carries audio, even with the video toggle off',
      () {
        const settings = ExportSettings(
          format: ExportFormat.audioWav,
          includeAudio: false,
        );
        expect(settings.includesAudio, isTrue);
        expect(
          const ExportSettings(includeAudio: false).includesAudio,
          isFalse,
        );
      },
    );

    test('lossy audio bitrate follows quality and lossless has none', () {
      expect(
        const ExportSettings(
          format: ExportFormat.audioAac,
          quality: ExportQuality.compact,
        ).audioBitrate,
        '128k',
      );
      expect(
        const ExportSettings(
          format: ExportFormat.audioMp3,
          quality: ExportQuality.maximum,
        ).audioBitrate,
        '320k',
      );
      expect(
        const ExportSettings(format: ExportFormat.audioFlac).audioBitrate,
        isNull,
      );
      expect(
        const ExportSettings(format: ExportFormat.audioWav).audioBitrate,
        isNull,
      );
    });

    test('audio formats never match a video preset', () {
      for (final format in ExportSettings.audioFormats) {
        expect(ExportSettings(format: format).matchingPreset, isNull);
      }
    });

    test('output transactions accept audio destinations', () async {
      final directory = await Directory.systemTemp.createTemp('cc-audio-tx-');
      addTearDown(() => directory.delete(recursive: true));
      for (final extension in ['.m4a', '.mp3', '.wav', '.flac']) {
        final transaction = await ExportOutputTransaction.create(
          p.join(directory.path, 'mix$extension'),
          sourcePaths: const [],
        );
        expect(p.extension(transaction.renderPath), extension);
        await transaction.dispose();
      }
    });
  });

  group('audio encoder availability', () {
    test('MP3 is offered only when its encoder works', () async {
      final noLame = AudioExportEncoders(
        runner: (arguments) async => !arguments.contains('libmp3lame'),
      );
      expect(
        await noLame.availableFormats(),
        isNot(contains(ExportFormat.audioMp3)),
      );
      expect(
        await noLame.availableFormats(),
        containsAll([
          ExportFormat.audioAac,
          ExportFormat.audioWav,
          ExportFormat.audioFlac,
        ]),
      );
      final everything = AudioExportEncoders(runner: (_) async => true);
      expect(
        await everything.availableFormats(),
        containsAll(ExportSettings.audioFormats),
      );
    });

    test('a probe that throws counts as unavailable', () async {
      final broken = AudioExportEncoders(
        runner: (arguments) async {
          if (arguments.contains('libmp3lame')) throw StateError('no codec');
          return true;
        },
      );
      expect(
        await broken.availableFormats(),
        isNot(contains(ExportFormat.audioMp3)),
      );
    });

    test('probes run once and are cached', () async {
      var calls = 0;
      final encoders = AudioExportEncoders(
        runner: (_) async {
          calls++;
          return true;
        },
      );
      await encoders.availableFormats();
      final first = calls;
      await encoders.availableFormats();
      expect(calls, first);
    });

    test('the probe command encodes a short tone with the encoder', () {
      final arguments = AudioExportEncoders.probeArguments(
        ExportFormat.audioMp3,
      );
      expect(arguments, containsAllInOrder(['-c:a', 'libmp3lame']));
      expect(arguments, containsAllInOrder(['-f', 'null', '-']));
    });

    test('desktop FFmpeg passes the real probe for every format', () async {
      if (!await _commandExists('ffmpeg')) {
        markTestSkipped('Desktop FFmpeg is unavailable.');
        return;
      }
      final encoders = AudioExportEncoders(
        runner: (arguments) async {
          final result = await Process.run('ffmpeg', arguments);
          return result.exitCode == 0;
        },
      );
      expect(
        await encoders.availableFormats(),
        containsAll(ExportSettings.audioFormats),
      );
    });

    test('encoder failures are explained in plain language', () {
      expect(
        AudioExportEncoders.describeFailure(
          ExportFormat.audioMp3,
          'Unknown encoder \'libmp3lame\'',
        ),
        contains('MP3'),
      );
      expect(
        AudioExportEncoders.describeFailure(
          ExportFormat.audioAac,
          'Something odd',
        ),
        isNull,
      );
    });
  });

  group('audio-only render plan', () {
    late Directory directory;
    late String source;
    late bool hasFfmpeg;

    setUpAll(() async {
      hasFfmpeg =
          await _commandExists('ffmpeg') && await _commandExists('ffprobe');
      directory = await Directory.systemTemp.createTemp('cc-audio-only-');
      source = p.join(directory.path, 'source.mp4');
      if (!hasFfmpeg) return;
      final fixture = await Process.run('ffmpeg', [
        '-y',
        '-f',
        'lavfi',
        '-i',
        'testsrc2=size=320x180:rate=30:duration=2',
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=440:sample_rate=48000:duration=2',
        '-c:v',
        'libx264',
        '-c:a',
        'aac',
        '-shortest',
        source,
      ]);
      if (fixture.exitCode != 0) hasFfmpeg = false;
    });

    tearDownAll(() => directory.delete(recursive: true));

    (EditorTimeline, List<TimelineRenderInput>) timelineWithAudio() {
      final clip = TimelineClip(
        id: 'video',
        trackId: 'base',
        type: TimelineTrackType.video,
        label: 'Video',
        startTime: Duration.zero,
        endTime: const Duration(seconds: 2),
        assetId: 'asset',
      );
      final track = TimelineTrack(
        id: 'base',
        name: 'Video',
        type: TimelineTrackType.video,
        section: TimelineTrackSection.baseVideo,
        clips: [clip],
      );
      final overlayClip = TimelineClip(
        id: 'still',
        trackId: 'overlay',
        type: TimelineTrackType.image,
        label: 'Still',
        startTime: Duration.zero,
        endTime: const Duration(seconds: 1),
        assetId: 'still_asset',
      );
      final overlay = TimelineTrack(
        id: 'overlay',
        name: 'Overlay',
        type: TimelineTrackType.image,
        section: TimelineTrackSection.overlay,
        clips: [overlayClip],
      );
      final asset = EditorAssetReference(
        id: 'asset',
        type: EditorAssetType.video,
        label: 'Source',
        sourcePath: source,
        metadata: const {'durationMs': 2000, 'hasAudio': true},
      );
      final timeline = EditorTimeline(
        assets: [asset],
        tracks: [overlay, track],
      );
      return (
        timeline,
        [
          TimelineRenderInput(
            index: 0,
            trackIndex: 0,
            track: overlay,
            clip: overlayClip,
            asset: null,
            sourcePath: p.join(directory.path, 'missing_still.png'),
            hasAudio: false,
          ),
          TimelineRenderInput(
            index: 1,
            trackIndex: 1,
            track: track,
            clip: clip,
            asset: asset,
            sourcePath: source,
            hasAudio: true,
          ),
        ],
      );
    }

    List<String> plan(ExportSettings settings, String output) {
      final (timeline, inputs) = timelineWithAudio();
      return TimelineExportService.buildFfmpegArguments(
        timeline: timeline,
        inputs: inputs,
        settings: settings,
        canvasSize: const ExportCanvasSize(
          width: 320,
          height: 180,
          framesPerSecond: 30,
        ),
        timelineDuration: const Duration(seconds: 2),
        assPath: null,
        outputPath: output,
      );
    }

    test('the plan maps only the mixed audio and skips silent inputs', () {
      final arguments = plan(
        const ExportSettings(format: ExportFormat.audioAac),
        'mix.m4a',
      );
      expect(arguments, isNot(contains('[vout]')));
      expect(arguments, containsAllInOrder(['-map', '[aout]']));
      expect(arguments, contains('-vn'));
      // Visual-only inputs are never opened for an audio master.
      expect(arguments.where((value) => value == '-i'), hasLength(1));
      expect(
        arguments,
        isNot(contains(p.join(directory.path, 'missing_still.png'))),
      );
      final graph = arguments[arguments.indexOf('-filter_complex') + 1];
      expect(graph, contains('[0:a:0]'));
      expect(graph, isNot(contains('overlay=')));
    });

    test('a silent timeline cannot be exported as audio', () {
      final (timeline, inputs) = timelineWithAudio();
      expect(
        () => TimelineExportService.buildFfmpegArguments(
          timeline: timeline,
          inputs: [inputs.first],
          settings: const ExportSettings(format: ExportFormat.audioWav),
          canvasSize: const ExportCanvasSize(
            width: 320,
            height: 180,
            framesPerSecond: 30,
          ),
          timelineDuration: const Duration(seconds: 2),
          assPath: null,
          outputPath: 'mix.wav',
        ),
        throwsA(isA<StateError>()),
      );
    });

    for (final (format, codec) in [
      (ExportFormat.audioAac, 'aac'),
      (ExportFormat.audioMp3, 'mp3'),
      (ExportFormat.audioWav, 'pcm_s16le'),
      (ExportFormat.audioFlac, 'flac'),
    ]) {
      test('real FFmpeg renders the mix as ${format.name}', () async {
        if (!hasFfmpeg) {
          markTestSkipped('Desktop FFmpeg is unavailable.');
          return;
        }
        final settings = ExportSettings(format: format);
        final output = p.join(
          directory.path,
          'mix_${format.name}.${settings.fileExtension}',
        );
        final arguments = plan(settings, output);
        final render = await Process.run('ffmpeg', arguments);
        expect(render.exitCode, 0, reason: '${render.stderr}');
        final probe = await Process.run('ffprobe', [
          '-v',
          'error',
          '-show_streams',
          '-show_format',
          '-of',
          'json',
          output,
        ]);
        final info = jsonDecode(probe.stdout as String) as Map<String, dynamic>;
        final streams = (info['streams'] as List).cast<Map<String, dynamic>>();
        expect(streams, hasLength(1));
        expect(streams.single['codec_type'], 'audio');
        expect(streams.single['codec_name'], codec);
        expect(streams.single['channels'], 2);
        final duration = double.parse(info['format']['duration'] as String);
        expect(duration, closeTo(2.0, 0.15));
        final volume = await Process.run('ffmpeg', [
          '-hide_banner',
          '-i',
          output,
          '-af',
          'volumedetect',
          '-f',
          'null',
          '-',
        ]);
        final mean = RegExp(
          r'mean_volume: (-?[\d.]+) dB',
        ).firstMatch(volume.stderr as String);
        expect(mean, isNotNull);
        expect(double.parse(mean!.group(1)!), greaterThan(-40));
      });
    }
  });
}

Future<bool> _commandExists(String executable) async {
  try {
    final result = await Process.run(executable, ['-version']);
    return result.exitCode == 0;
  } catch (_) {
    return false;
  }
}
