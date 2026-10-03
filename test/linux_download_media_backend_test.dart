import 'dart:io';

import 'package:caption_craft/core/utils/discover_media_import_service.dart';
import 'package:caption_craft/core/utils/timeline_preview_composite_service.dart';
import 'package:caption_craft/core/utils/youtube_download_service.dart';
import 'package:caption_craft/features/editor/models/editor_effect_models.dart';
import 'package:caption_craft/features/editor/models/subtitle_style_model.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Linux download backends probe, transcode, and mux real media',
    () async {
      if (!Platform.isLinux) {
        markTestSkipped('This regression exercises the Linux CLI adapter.');
        return;
      }
      final directory = await Directory.systemTemp.createTemp(
        'cc_download_media_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final source = '${directory.path}/source with apostrophe\'s.mp4';
      const pathsChannel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(pathsChannel, (_) async => directory.path);
      addTearDown(() => messenger.setMockMethodCallHandler(pathsChannel, null));
      Future<void> ffmpeg(List<String> arguments) async {
        final result = await Process.run('ffmpeg', [
          '-hide_banner',
          '-loglevel',
          'error',
          '-y',
          ...arguments,
        ]);
        expect(result.exitCode, 0, reason: result.stderr.toString());
      }

      await ffmpeg([
        '-f',
        'lavfi',
        '-i',
        'color=c=red:s=32x24:r=12:d=0.25',
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=440:sample_rate=44100:duration=0.25',
        '-c:v',
        'libx264',
        '-c:a',
        'aac',
        '-pix_fmt',
        'yuv420p',
        '-shortest',
        source,
      ]);
      final backend = FfmpegDiscoverMediaImportBackend();
      final information = await backend.probe(source);
      expect(information.hasVideo, isTrue);
      expect(information.hasAudio, isTrue);
      expect(information.videoCodec, 'h264');
      expect(information.audioCodec, 'aac');
      expect(information.container, contains('mp4'));
      expect(information.width, 32);
      expect(information.height, 24);
      final normalized = '${directory.path}/normalized.mp4';
      final progress = <double>[];
      await backend.transcode(
        jobId: 'normalize',
        kind: DiscoverTranscodeKind.videoToMp4,
        inputPath: source,
        outputPath: normalized,
        sourceDuration: information.duration,
        onProgress: progress.add,
      );
      expect(await File(normalized).length(), greaterThan(0));
      expect(progress.last, 1);
      final plan = TimelinePreviewCompositeService.buildPlan(
        timeline: EditorTimeline(
          assets: [
            EditorAssetReference(
              id: 'asset',
              type: EditorAssetType.video,
              label: 'Source',
              sourcePath: source,
            ),
          ],
          tracks: [
            TimelineTrack(
              id: 'video',
              name: 'Video',
              type: TimelineTrackType.video,
              section: TimelineTrackSection.baseVideo,
              clips: [
                TimelineClip(
                  id: 'clip',
                  trackId: 'video',
                  assetId: 'asset',
                  type: TimelineTrackType.video,
                  label: 'Source',
                  startTime: Duration.zero,
                  endTime: information.duration,
                ),
              ],
            ),
          ],
          projectEffectStack: EditorEffectStack(
            effects: [EditorEffect(type: EditorEffectType.pixelate)],
          ),
        ),
        subtitleEntries: const [],
        globalSubtitleStyle: const SubtitleStyleModel(),
      )!;
      final composite = await TimelinePreviewCompositeService.ensureRendered(
        plan,
      );
      final previewInfo = await backend.probe(composite.outputPath);
      expect(previewInfo.width, plan.canvasSize.width);
      expect(previewInfo.height, plan.canvasSize.height);
      expect(previewInfo.hasAudio, isFalse);
      final video = '${directory.path}/video.mp4';
      final audio = '${directory.path}/audio.m4a';
      await ffmpeg(['-i', source, '-map', '0:v:0', '-an', '-c', 'copy', video]);
      await ffmpeg(['-i', source, '-map', '0:a:0', '-vn', '-c', 'copy', audio]);
      final combined = '${directory.path}/combined.mp4';
      await FfmpegYoutubeMuxRunner().mux(
        jobId: 'mux',
        videoPath: video,
        audioPath: audio,
        outputPath: combined,
        container: 'mp4',
      );
      final combinedInfo = await backend.probe(combined);
      expect(combinedInfo.hasVideo, isTrue);
      expect(combinedInfo.hasAudio, isTrue);
    },
  );

  test(
    'cancelled mux and transcode jobs never start their media work',
    () async {
      final mux = FfmpegYoutubeMuxRunner();
      await mux.cancel('cancelled-mux');
      await expectLater(
        mux.mux(
          jobId: 'cancelled-mux',
          videoPath: 'missing.mp4',
          audioPath: 'missing.m4a',
          outputPath: 'unused.mp4',
          container: 'mp4',
        ),
        throwsA(isA<YoutubeDownloadCancelledException>()),
      );
      final backend = FfmpegDiscoverMediaImportBackend();
      await backend.cancel('cancelled-transcode');
      await expectLater(
        backend.transcode(
          jobId: 'cancelled-transcode',
          kind: DiscoverTranscodeKind.videoToMp4,
          inputPath: 'missing.webm',
          outputPath: 'unused.mp4',
          sourceDuration: const Duration(seconds: 1),
        ),
        throwsA(isA<DiscoverMediaImportCancelledException>()),
      );
    },
  );
}
