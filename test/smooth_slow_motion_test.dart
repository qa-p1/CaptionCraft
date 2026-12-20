import 'dart:io';

import 'package:caption_craft/core/utils/timeline_export_service.dart';
import 'package:caption_craft/features/editor/models/export_settings.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _canvas = ExportCanvasSize(width: 160, height: 90, framesPerSecond: 24);
const _settings = ExportSettings(
  quality: ExportQuality.compact,
  includeAudio: false,
  saveToGallery: false,
);

TimelineClip _slowClip({required bool smooth, double rate = 0.5}) =>
    TimelineClip(
      id: 'slow',
      trackId: 'base',
      type: TimelineTrackType.video,
      label: 'Slow',
      assetId: 'pattern',
      startTime: Duration.zero,
      endTime: const Duration(seconds: 2),
      sourceDuration: Duration(milliseconds: (2000 * rate).round()),
      playbackRate: rate,
      smoothSlowMotion: smooth,
    );

void main() {
  group('model', () {
    test('defaults off and leaves existing project JSON unchanged', () {
      final clip = _slowClip(smooth: false);
      expect(clip.smoothSlowMotion, isFalse);
      expect(clip.toJson().containsKey('smoothSlowMotion'), isFalse);
      final legacy = TimelineClip.fromJson(clip.toJson());
      expect(legacy.smoothSlowMotion, isFalse);
    });

    test('round-trips through JSON and copyWith', () {
      final clip = _slowClip(smooth: true);
      expect(clip.toJson()['smoothSlowMotion'], isTrue);
      expect(TimelineClip.fromJson(clip.toJson()).smoothSlowMotion, isTrue);
      expect(clip.copyWith(label: 'x').smoothSlowMotion, isTrue);
      expect(clip.copyWith(smoothSlowMotion: false).smoothSlowMotion, isFalse);
    });
  });

  group('render plan', () {
    String graphFor(TimelineClip clip, {bool previewMode = false}) {
      final track = TimelineTrack(
        id: 'base',
        name: 'Video',
        type: TimelineTrackType.video,
        section: TimelineTrackSection.baseVideo,
        clips: [clip],
      );
      final asset = EditorAssetReference(
        id: 'pattern',
        type: EditorAssetType.video,
        label: 'Pattern',
        sourcePath: '/tmp/pattern.mp4',
      );
      final arguments = TimelineExportService.buildFfmpegArguments(
        timeline: EditorTimeline(assets: [asset], tracks: [track]),
        inputs: [
          TimelineRenderInput(
            index: 0,
            trackIndex: 0,
            track: track,
            clip: clip,
            asset: asset,
            sourcePath: asset.sourcePath!,
            hasAudio: false,
          ),
        ],
        settings: _settings,
        canvasSize: _canvas,
        timelineDuration: const Duration(seconds: 2),
        assPath: null,
        previewMode: previewMode,
        outputPath: '/tmp/out.mp4',
      );
      return arguments[arguments.indexOf('-filter_complex') + 1];
    }

    test('interpolates only slowed clips that ask for it', () {
      expect(
        graphFor(_slowClip(smooth: true)),
        contains(
          'setpts=(PTS-STARTPTS)/0.5,minterpolate=fps=24:mi_mode=mci:'
          'mc_mode=aobmc:me_mode=bidir:vsbmc=1,',
        ),
      );
      expect(
        graphFor(_slowClip(smooth: false)),
        isNot(contains('minterpolate')),
      );
      expect(
        graphFor(_slowClip(smooth: true, rate: 1)),
        isNot(contains('minterpolate')),
      );
      expect(
        graphFor(_slowClip(smooth: true, rate: 2)),
        isNot(contains('minterpolate')),
      );
    });

    test('the quick preview render skips interpolation', () {
      expect(
        graphFor(_slowClip(smooth: true), previewMode: true),
        isNot(contains('minterpolate')),
      );
    });
  });

  group('real FFmpeg', () {
    late Directory directory;
    late String source;
    late bool hasFfmpeg;

    setUpAll(() async {
      hasFfmpeg =
          await _commandExists('ffmpeg') && await _commandExists('ffprobe');
      directory = await Directory.systemTemp.createTemp('cc-smooth-slowmo-');
      source = p.join(directory.path, 'pattern.mp4');
      if (!hasFfmpeg) return;
      final result = await Process.run('ffmpeg', [
        '-y',
        '-f',
        'lavfi',
        '-i',
        'testsrc2=size=160x90:rate=24:duration=1.2',
        '-c:v',
        'libx264',
        '-preset',
        'ultrafast',
        '-pix_fmt',
        'yuv420p',
        source,
      ]);
      if (result.exitCode != 0) hasFfmpeg = false;
    });

    tearDownAll(() => directory.delete(recursive: true));

    Future<String> render(bool smooth) async {
      final clip = _slowClip(smooth: smooth);
      final track = TimelineTrack(
        id: 'base',
        name: 'Video',
        type: TimelineTrackType.video,
        section: TimelineTrackSection.baseVideo,
        clips: [clip],
      );
      final asset = EditorAssetReference(
        id: 'pattern',
        type: EditorAssetType.video,
        label: 'Pattern',
        sourcePath: source,
        metadata: const {'durationMs': 1200, 'frameRate': 24},
      );
      final output = p.join(
        directory.path,
        smooth ? 'smooth.mp4' : 'plain.mp4',
      );
      final arguments = TimelineExportService.buildFfmpegArguments(
        timeline: EditorTimeline(assets: [asset], tracks: [track]),
        inputs: [
          TimelineRenderInput(
            index: 0,
            trackIndex: 0,
            track: track,
            clip: clip,
            asset: asset,
            sourcePath: source,
            hasAudio: false,
            frameRate: 24,
          ),
        ],
        settings: _settings,
        canvasSize: _canvas,
        timelineDuration: const Duration(seconds: 2),
        assPath: null,
        outputPath: output,
      );
      final result = await Process.run('ffmpeg', arguments);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return output;
    }

    Future<int> frameCount(String path) async {
      final result = await Process.run('ffprobe', [
        '-v',
        'error',
        '-count_frames',
        '-select_streams',
        'v:0',
        '-show_entries',
        'stream=nb_read_frames',
        '-of',
        'csv=p=0',
        path,
      ]);
      return int.parse((result.stdout as String).trim());
    }

    Future<int> distinctFrames(String path) async {
      final result = await Process.run('ffmpeg', [
        '-hide_banner',
        '-i',
        path,
        '-vf',
        'mpdecimate,showinfo',
        '-fps_mode',
        'vfr',
        '-f',
        'null',
        '-',
      ]);
      return RegExp(r'\] n:\s*\d+').allMatches(result.stderr as String).length;
    }

    test(
      '0.5x with smoothing keeps the frame count and adds new frames',
      () async {
        if (!hasFfmpeg) {
          markTestSkipped('Desktop FFmpeg is unavailable.');
          return;
        }
        final plain = await render(false);
        final smooth = await render(true);
        // Same project-rate frame count with and without smoothing. (The
        // renderer emits 47 of 48 nominal frames for any 2 s timeline here;
        // that is existing overlay behaviour, not part of this feature.)
        final plainCount = await frameCount(plain);
        expect(plainCount, inInclusiveRange(47, 48));
        expect(await frameCount(smooth), plainCount);
        final plainDistinct = await distinctFrames(plain);
        final smoothDistinct = await distinctFrames(smooth);
        expect(plainDistinct, lessThanOrEqualTo(30));
        expect(smoothDistinct, greaterThan(plainDistinct + 10));
      },
    );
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
