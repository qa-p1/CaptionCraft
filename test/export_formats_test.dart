import 'dart:convert';
import 'dart:io';

import 'package:caption_craft/core/utils/export_output_transaction.dart';
import 'package:caption_craft/core/utils/timeline_export_service.dart';
import 'package:caption_craft/features/editor/models/export_settings.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('export presets', () {
    test('each preset is recognised after it is applied', () {
      for (final preset in ExportPreset.values) {
        expect(
          const ExportSettings().applyPreset(preset).matchingPreset,
          preset,
        );
      }
      expect(
        const ExportSettings()
            .applyPreset(ExportPreset.social)
            .copyWith(quality: ExportQuality.compact)
            .matchingPreset,
        isNull,
      );
    });

    test('GIF caps size and frame rate and never carries audio', () {
      const gif = ExportSettings(format: ExportFormat.gif);
      expect(gif.includesAudio, isFalse);
      expect(gif.fileExtension, 'gif');
      expect(gif.targetHeight, ExportSettings.gifDefaultHeight);
      expect(gif.targetFps, ExportSettings.gifDefaultFps);
      expect(
        gif.copyWith(resolution: ExportResolution.p1080).targetHeight,
        ExportSettings.gifMaximumHeight,
      );
      expect(
        gif.copyWith(frameRate: ExportFrameRate.fps60).targetFps,
        ExportSettings.gifMaximumFps,
      );
      expect(const ExportSettings().includesAudio, isTrue);
    });

    test('output transactions render to the destination format', () async {
      final directory = await Directory.systemTemp.createTemp('cc-gif-tx-');
      addTearDown(() => directory.delete(recursive: true));
      final gif = await ExportOutputTransaction.create(
        p.join(directory.path, 'clip.gif'),
        sourcePaths: const [],
      );
      expect(p.extension(gif.renderPath), '.gif');
      await gif.dispose();
      expect(
        () => ExportOutputTransaction.create(
          p.join(directory.path, 'clip.mov'),
          sourcePaths: const [],
        ),
        throwsArgumentError,
      );
    });
  });

  group('real renders', () {
    late Directory directory;
    late String source;

    setUpAll(() async {
      directory = await Directory.systemTemp.createTemp('cc-formats-');
      source = p.join(directory.path, 'source.mp4');
      try {
        final fixture = await Process.run('ffmpeg', [
          '-y',
          '-f',
          'lavfi',
          '-i',
          'testsrc2=size=320x180:rate=30:duration=2',
          '-f',
          'lavfi',
          '-i',
          'sine=frequency=440:duration=2',
          '-c:v',
          'libx264',
          '-c:a',
          'aac',
          '-shortest',
          source,
        ]);
        if (fixture.exitCode != 0) source = '';
      } on ProcessException {
        source = '';
      }
    });

    tearDownAll(() => directory.delete(recursive: true));

    Future<Map<String, dynamic>?> render(
      ExportSettings settings,
      String name,
    ) async {
      if (source.isEmpty) {
        markTestSkipped('FFmpeg is unavailable.');
        return null;
      }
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
      final timeline = EditorTimeline(tracks: [track]);
      final output = p.join(directory.path, name);
      final args = TimelineExportService.buildFfmpegArguments(
        timeline: timeline,
        inputs: [
          TimelineRenderInput(
            index: 0,
            trackIndex: 0,
            track: track,
            clip: clip,
            asset: EditorAssetReference(
              id: 'asset',
              type: EditorAssetType.video,
              label: 'Video',
              sourcePath: source,
            ),
            sourcePath: source,
            hasAudio: true,
          ),
        ],
        settings: settings,
        canvasSize: ExportCanvasSize(
          width: 320,
          height: 180,
          framesPerSecond: settings.targetFps ?? 30,
        ),
        timelineDuration: timeline.duration,
        assPath: null,
        outputPath: output,
      );
      final result = await Process.run('ffmpeg', args);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      final probe = await Process.run('ffprobe', [
        '-v',
        'error',
        '-show_format',
        '-show_streams',
        '-of',
        'json',
        output,
      ]);
      expect(probe.exitCode, 0);
      return jsonDecode(probe.stdout as String) as Map<String, dynamic>;
    }

    test('HEVC renders an hvc1-tagged MP4 with audio', () async {
      final info = await render(
        const ExportSettings(
          format: ExportFormat.mp4Hevc,
          burnSubtitles: false,
        ),
        'out.mp4',
      );
      if (info == null) return;
      final streams = (info['streams'] as List).cast<Map<String, dynamic>>();
      final video = streams.firstWhere((s) => s['codec_type'] == 'video');
      expect(video['codec_name'], 'hevc');
      expect(video['codec_tag_string'], 'hvc1');
      expect(streams.any((s) => s['codec_type'] == 'audio'), isTrue);
      expect(
        double.parse(info['format']['duration'] as String),
        closeTo(2, 0.15),
      );
    });

    test('GIF renders a looping, silent animation', () async {
      final info = await render(
        const ExportSettings(format: ExportFormat.gif, burnSubtitles: false),
        'out.gif',
      );
      if (info == null) return;
      final streams = (info['streams'] as List).cast<Map<String, dynamic>>();
      expect(streams, hasLength(1));
      expect(streams.single['codec_name'], 'gif');
      expect(info['format']['format_name'], 'gif');
      expect(
        double.parse(info['format']['duration'] as String),
        closeTo(2, 0.2),
      );
    });
  });
}
