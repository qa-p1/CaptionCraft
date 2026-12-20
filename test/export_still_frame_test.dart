import 'dart:io';

import 'package:caption_craft/core/theme/app_theme.dart';
import 'package:caption_craft/core/utils/audio_export_encoders.dart';
import 'package:caption_craft/core/utils/export_output_transaction.dart';
import 'package:caption_craft/core/utils/subtitle_export_service.dart';
import 'package:caption_craft/features/editor/models/subtitle_entry.dart';
import 'package:caption_craft/features/editor/models/subtitle_style_model.dart';
import 'package:caption_craft/core/utils/timeline_export_service.dart';
import 'package:caption_craft/features/editor/models/export_settings.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/widgets/export_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _canvas = ExportCanvasSize(width: 160, height: 90, framesPerSecond: 10);

void main() {
  group('still frame settings', () {
    test('a frame export is a silent PNG at the chosen time', () {
      const settings = ExportSettings(
        format: ExportFormat.framePng,
        stillFramePosition: Duration(milliseconds: 1250),
      );
      expect(settings.isStillFrame, isTrue);
      expect(settings.isVideo, isFalse);
      expect(settings.isAudioOnly, isFalse);
      expect(settings.includesAudio, isFalse);
      expect(settings.fileExtension, 'png');
      expect(settings.matchingPreset, isNull);
      expect(
        settings.copyWith(quality: ExportQuality.compact).stillFramePosition,
        const Duration(milliseconds: 1250),
      );
    });

    test('the frame time snaps to the frame shown at the playhead', () {
      expect(
        TimelineExportService.stillFrameTime(
          const Duration(milliseconds: 1290),
          framesPerSecond: 10,
          timelineDuration: const Duration(seconds: 3),
        ),
        const Duration(milliseconds: 1200),
      );
      // A playhead stored in whole microseconds still lands on its frame.
      expect(
        TimelineExportService.stillFrameTime(
          const Duration(microseconds: 33333),
          framesPerSecond: 30,
          timelineDuration: const Duration(seconds: 3),
        ),
        const Duration(microseconds: 33333),
      );
      // Past the end it holds the last frame; before zero the first one.
      expect(
        TimelineExportService.stillFrameTime(
          const Duration(seconds: 9),
          framesPerSecond: 10,
          timelineDuration: const Duration(seconds: 3),
        ),
        const Duration(milliseconds: 2900),
      );
      expect(
        TimelineExportService.stillFrameTime(
          -const Duration(seconds: 1),
          framesPerSecond: 10,
          timelineDuration: const Duration(seconds: 3),
        ),
        Duration.zero,
      );
    });

    test('output transactions accept PNG destinations', () async {
      final directory = await Directory.systemTemp.createTemp('cc-png-tx-');
      addTearDown(() => directory.delete(recursive: true));
      final transaction = await ExportOutputTransaction.create(
        p.join(directory.path, 'frame.png'),
        sourcePaths: const [],
      );
      expect(p.extension(transaction.renderPath), '.png');
      await transaction.dispose();
    });
  });

  group('real FFmpeg frame render', () {
    late Directory directory;
    late bool hasFfmpeg;
    late String red;
    late String blue;

    setUpAll(() async {
      hasFfmpeg =
          await _commandExists('ffmpeg') && await _commandExists('ffprobe');
      directory = await Directory.systemTemp.createTemp('cc-still-frame-');
      red = p.join(directory.path, 'red.mp4');
      blue = p.join(directory.path, 'blue.mp4');
      if (!hasFfmpeg) return;
      for (final (path, color) in [(red, 'red'), (blue, 'blue')]) {
        final result = await Process.run('ffmpeg', [
          '-y',
          '-f',
          'lavfi',
          '-i',
          'color=c=$color:size=160x90:rate=10:duration=2',
          '-c:v',
          'libx264',
          '-pix_fmt',
          'yuv420p',
          path,
        ]);
        if (result.exitCode != 0) hasFfmpeg = false;
      }
    });

    tearDownAll(() => directory.delete(recursive: true));

    (EditorTimeline, List<TimelineRenderInput>) twoClipTimeline() {
      TimelineClip clip(String id, int startMs) => TimelineClip(
        id: id,
        trackId: 'base',
        type: TimelineTrackType.video,
        label: id,
        assetId: id,
        startTime: Duration(milliseconds: startMs),
        endTime: Duration(milliseconds: startMs + 2000),
        sourceDuration: const Duration(seconds: 2),
      );
      final first = clip('red', 0);
      final second = clip('blue', 2000);
      final track = TimelineTrack(
        id: 'base',
        name: 'Video',
        type: TimelineTrackType.video,
        section: TimelineTrackSection.baseVideo,
        clips: [first, second],
      );
      EditorAssetReference asset(String id, String path) =>
          EditorAssetReference(
            id: id,
            type: EditorAssetType.video,
            label: id,
            sourcePath: path,
            metadata: const {'durationMs': 2000, 'hasAudio': false},
          );
      final timeline = EditorTimeline(
        assets: [asset('red', red), asset('blue', blue)],
        tracks: [track],
      );
      return (
        timeline,
        [
          TimelineRenderInput(
            index: 0,
            trackIndex: 0,
            track: track,
            clip: first,
            asset: timeline.assets.first,
            sourcePath: red,
            hasAudio: false,
          ),
          TimelineRenderInput(
            index: 1,
            trackIndex: 0,
            track: track,
            clip: second,
            asset: timeline.assets.last,
            sourcePath: blue,
            hasAudio: false,
          ),
        ],
      );
    }

    Future<List<int>> renderFrame(Duration at) async {
      final (timeline, inputs) = twoClipTimeline();
      final output = p.join(directory.path, 'frame_${at.inMilliseconds}.png');
      final arguments = TimelineExportService.buildFfmpegArguments(
        timeline: timeline,
        inputs: inputs,
        settings: ExportSettings(
          format: ExportFormat.framePng,
          stillFramePosition: at,
        ),
        canvasSize: _canvas,
        timelineDuration: const Duration(seconds: 4),
        assPath: null,
        outputPath: output,
      );
      expect(arguments, containsAllInOrder(['-frames:v', '1']));
      expect(arguments, contains('-an'));
      final render = await Process.run('ffmpeg', arguments);
      expect(render.exitCode, 0, reason: '${render.stderr}');
      final probe = await Process.run('ffprobe', [
        '-v',
        'error',
        '-select_streams',
        'v:0',
        '-show_entries',
        'stream=codec_name,width,height',
        '-of',
        'csv=p=0',
        output,
      ]);
      expect((probe.stdout as String).trim(), 'png,160,90');
      final pixels = await Process.run('ffmpeg', [
        '-hide_banner',
        '-loglevel',
        'error',
        '-i',
        output,
        '-vf',
        'crop=20:20:70:35',
        '-pix_fmt',
        'rgb24',
        '-f',
        'rawvideo',
        'pipe:1',
      ], stdoutEncoding: null);
      return pixels.stdout as List<int>;
    }

    (double, double, double) meanRgb(List<int> rgb) {
      var r = 0.0, g = 0.0, b = 0.0;
      final count = rgb.length ~/ 3;
      for (var i = 0; i + 2 < rgb.length; i += 3) {
        r += rgb[i];
        g += rgb[i + 1];
        b += rgb[i + 2];
      }
      return (r / count, g / count, b / count);
    }

    test('the PNG shows the clip under the playhead', () async {
      if (!hasFfmpeg) {
        markTestSkipped('Desktop FFmpeg is unavailable.');
        return;
      }
      final early = meanRgb(
        await renderFrame(const Duration(milliseconds: 700)),
      );
      expect(early.$1, greaterThan(180));
      expect(early.$3, lessThan(80));
      final late = meanRgb(
        await renderFrame(const Duration(milliseconds: 3100)),
      );
      expect(late.$3, greaterThan(180));
      expect(late.$1, lessThan(80));
    });

    test('the first frame of a later clip is exact at its cut', () async {
      if (!hasFfmpeg) {
        markTestSkipped('Desktop FFmpeg is unavailable.');
        return;
      }
      final atCut = meanRgb(await renderFrame(const Duration(seconds: 2)));
      expect(atCut.$3, greaterThan(180));
      final justBefore = meanRgb(
        await renderFrame(const Duration(milliseconds: 1999)),
      );
      expect(justBefore.$1, greaterThan(180));
    });

    test('burned-in captions are part of the saved frame', () async {
      if (!hasFfmpeg) {
        markTestSkipped('Desktop FFmpeg is unavailable.');
        return;
      }
      final captions = p.join(directory.path, 'captions.ass');
      await File(captions).writeAsString(
        SubtitleExportService.buildAssDocument(
          [
            SubtitleEntry(
              startTime: Duration.zero,
              endTime: const Duration(seconds: 2),
              text: 'WWWWWW',
            ),
          ],
          const SubtitleStyleModel(fontFamily: 'Inter', fontSize: 40),
          playResX: 160,
          playResY: 90,
        ),
      );
      Future<List<int>> frame(String? assPath, String name) async {
        final (timeline, inputs) = twoClipTimeline();
        final output = p.join(directory.path, name);
        final arguments = TimelineExportService.buildFfmpegArguments(
          timeline: timeline,
          inputs: inputs,
          settings: const ExportSettings(
            format: ExportFormat.framePng,
            stillFramePosition: Duration(milliseconds: 500),
          ),
          canvasSize: _canvas,
          timelineDuration: const Duration(seconds: 4),
          assPath: assPath,
          captionFontDirectory: Directory('assets/fonts').absolute.path,
          outputPath: output,
        );
        final render = await Process.run('ffmpeg', arguments);
        expect(render.exitCode, 0, reason: '${render.stderr}');
        final pixels = await Process.run('ffmpeg', [
          '-hide_banner',
          '-loglevel',
          'error',
          '-i',
          output,
          '-pix_fmt',
          'rgb24',
          '-f',
          'rawvideo',
          'pipe:1',
        ], stdoutEncoding: null);
        return pixels.stdout as List<int>;
      }

      final plain = await frame(null, 'plain.png');
      final captioned = await frame(captions, 'captioned.png');
      var changed = 0;
      for (var i = 0; i < plain.length; i++) {
        if ((plain[i] - captioned[i]).abs() > 40) changed++;
      }
      expect(changed, greaterThan(200));
    });

    test('a frame with no clip under it renders the background', () async {
      if (!hasFfmpeg) {
        markTestSkipped('Desktop FFmpeg is unavailable.');
        return;
      }
      final (timeline, inputs) = twoClipTimeline();
      final output = p.join(directory.path, 'empty.png');
      final arguments = TimelineExportService.buildFfmpegArguments(
        timeline: timeline,
        inputs: inputs,
        settings: const ExportSettings(
          format: ExportFormat.framePng,
          stillFramePosition: Duration(milliseconds: 4500),
        ),
        canvasSize: _canvas,
        timelineDuration: const Duration(seconds: 5),
        assPath: null,
        outputPath: output,
      );
      final render = await Process.run('ffmpeg', arguments);
      expect(render.exitCode, 0, reason: '${render.stderr}');
      expect(File(output).lengthSync(), greaterThan(0));
    });
  });

  testWidgets('the dialog saves the frame at the playhead', (tester) async {
    ExportSettings? submitted;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: ExportDialog(
            onExport: (settings) => submitted = settings,
            stillFramePosition: const Duration(minutes: 1, seconds: 2),
            audioEncoders: AudioExportEncoders(runner: (_) async => true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('export_kind_frame')));
    await tester.pumpAndSettle();
    expect(find.textContaining('01:02'), findsWidgets);
    expect(
      find.byKey(const ValueKey('export_captions_toggle')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('export_start')));
    await tester.pump();
    expect(submitted?.format, ExportFormat.framePng);
    expect(
      submitted?.stillFramePosition,
      const Duration(minutes: 1, seconds: 2),
    );
  });

  testWidgets('without a playhead the frame option is hidden', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: ExportDialog(
            onExport: (_) {},
            audioEncoders: AudioExportEncoders(runner: (_) async => true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('export_kind_frame')), findsNothing);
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
