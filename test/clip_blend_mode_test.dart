import 'dart:io';

import 'package:caption_craft/core/utils/timeline_export_service.dart';
import 'package:caption_craft/core/utils/timeline_preview_composite_service.dart';
import 'package:caption_craft/features/editor/models/export_settings.dart';
import 'package:caption_craft/features/editor/models/subtitle_style_model.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _canvas = ExportCanvasSize(width: 160, height: 90, framesPerSecond: 10);
const _settings = ExportSettings(
  quality: ExportQuality.maximum,
  includeAudio: false,
  saveToGallery: false,
);

TimelineClip _overlayClip(ClipBlendMode mode, {double opacity = 1}) =>
    TimelineClip(
      id: 'top',
      trackId: 'overlay',
      type: TimelineTrackType.image,
      label: 'Top',
      assetId: 'top',
      startTime: Duration.zero,
      endTime: const Duration(seconds: 1),
      fitMode: ClipFitMode.stretch,
      transform: TimelineTransform(opacity: opacity),
      blendMode: mode,
    );

({EditorTimeline timeline, List<TimelineRenderInput> inputs}) _plan(
  TimelineClip top, {
  String basePath = '/tmp/base.mp4',
  String topPath = '/tmp/top.png',
}) {
  final base = TimelineClip(
    id: 'base',
    trackId: 'base',
    type: TimelineTrackType.video,
    label: 'Base',
    assetId: 'base',
    startTime: Duration.zero,
    endTime: const Duration(seconds: 1),
  );
  final baseTrack = TimelineTrack(
    id: 'base',
    name: 'Base',
    type: TimelineTrackType.video,
    section: TimelineTrackSection.baseVideo,
    clips: [base],
  );
  final overlayTrack = TimelineTrack(
    id: 'overlay',
    name: 'Overlay',
    type: TimelineTrackType.image,
    section: TimelineTrackSection.overlay,
    clips: [top],
  );
  final baseAsset = EditorAssetReference(
    id: 'base',
    type: EditorAssetType.video,
    label: 'Base',
    sourcePath: basePath,
    metadata: const {'durationMs': 1000},
  );
  final topAsset = EditorAssetReference(
    id: 'top',
    type: EditorAssetType.image,
    label: 'Top',
    sourcePath: topPath,
  );
  final timeline = EditorTimeline(
    assets: [baseAsset, topAsset],
    tracks: [overlayTrack, baseTrack],
  );
  return (
    timeline: timeline,
    inputs: [
      TimelineRenderInput(
        index: 0,
        trackIndex: 0,
        track: overlayTrack,
        clip: top,
        asset: topAsset,
        sourcePath: topPath,
        hasAudio: false,
      ),
      TimelineRenderInput(
        index: 1,
        trackIndex: 1,
        track: baseTrack,
        clip: base,
        asset: baseAsset,
        sourcePath: basePath,
        hasAudio: false,
      ),
    ],
  );
}

List<String> _arguments(
  TimelineClip top,
  String output, {
  String? base,
  String? image,
}) {
  final plan = _plan(
    top,
    basePath: base ?? '/tmp/base.mp4',
    topPath: image ?? '/tmp/top.png',
  );
  return TimelineExportService.buildFfmpegArguments(
    timeline: plan.timeline,
    inputs: plan.inputs,
    settings: _settings,
    canvasSize: _canvas,
    timelineDuration: const Duration(seconds: 1),
    assPath: null,
    outputPath: output,
  );
}

String _graph(List<String> arguments) =>
    arguments[arguments.indexOf('-filter_complex') + 1];

void main() {
  group('model', () {
    test('defaults to Normal and leaves existing project JSON unchanged', () {
      final clip = _overlayClip(ClipBlendMode.normal);
      expect(clip.blendMode, ClipBlendMode.normal);
      expect(clip.toJson().containsKey('blendMode'), isFalse);
      expect(
        TimelineClip.fromJson(clip.toJson()).blendMode,
        ClipBlendMode.normal,
      );
    });

    test('every mode round-trips, unknown names fall back to Normal', () {
      for (final mode in ClipBlendMode.values) {
        final clip = _overlayClip(mode);
        expect(TimelineClip.fromJson(clip.toJson()).blendMode, mode);
        expect(clip.copyWith(label: 'x').blendMode, mode);
      }
      final json = _overlayClip(ClipBlendMode.screen).toJson()
        ..['blendMode'] = 'sparkle';
      expect(TimelineClip.fromJson(json).blendMode, ClipBlendMode.normal);
    });

    test('every mode has a label', () {
      expect(ClipBlendMode.colorDodge.label, 'Color dodge');
      expect(ClipBlendMode.add.label, 'Add');
      expect(
        ClipBlendMode.values.map((mode) => mode.label).toSet(),
        hasLength(ClipBlendMode.values.length),
      );
    });
  });

  group('render plan', () {
    test('Normal keeps the plain overlay graph', () {
      final graph = _graph(
        _arguments(_overlayClip(ClipBlendMode.normal), 'o.mp4'),
      );
      expect(graph, isNot(contains('blend=')));
      expect(graph, contains('[canvas1][visual1]overlay='));
    });

    test('other modes blend against the layers below', () {
      final graph = _graph(
        _arguments(_overlayClip(ClipBlendMode.colorDodge), 'o.mp4'),
      );
      expect(graph, contains('blend=all_mode=dodge'));
      expect(graph, contains('alphamerge'));
    });

    test('the cached preview composite reflects blend modes', () {
      final plan = _plan(_overlayClip(ClipBlendMode.multiply));
      expect(
        TimelinePreviewCompositeService.requiresRenderedEffectPreview(
          plan.timeline,
        ),
        isTrue,
      );
      final normal = _plan(_overlayClip(ClipBlendMode.normal));
      expect(
        TimelinePreviewCompositeService.requiresRenderedEffectPreview(
          normal.timeline,
        ),
        isFalse,
      );
      String? fingerprint(EditorTimeline timeline) =>
          TimelinePreviewCompositeService.buildPlan(
            timeline: timeline,
            subtitleEntries: const [],
            globalSubtitleStyle: const SubtitleStyleModel(),
            fileExists: (_) => true,
            sourceVersion: (_) => '1',
          )?.fingerprint;
      final multiply = fingerprint(plan.timeline);
      final screen = fingerprint(
        _plan(_overlayClip(ClipBlendMode.screen)).timeline,
      );
      expect(multiply, isNotNull);
      expect(screen, isNotNull);
      expect(multiply, isNot(screen));
    });
  });

  group('real FFmpeg pixels', () {
    late Directory directory;
    late bool hasFfmpeg;
    late String base;
    late String image;

    setUpAll(() async {
      hasFfmpeg =
          await _commandExists('ffmpeg') && await _commandExists('ffprobe');
      directory = await Directory.systemTemp.createTemp('cc-blend-');
      base = p.join(directory.path, 'base.mp4');
      image = p.join(directory.path, 'top.png');
      if (!hasFfmpeg) return;
      final baseResult = await Process.run('ffmpeg', [
        '-y',
        '-f',
        'lavfi',
        '-i',
        'color=c=0x3366CC:size=160x90:rate=10:duration=1',
        '-c:v',
        'libx264',
        '-crf',
        '10',
        '-pix_fmt',
        'yuv444p',
        base,
      ]);
      final imageResult = await Process.run('ffmpeg', [
        '-y',
        '-f',
        'lavfi',
        '-i',
        'color=c=0xF2F2F2:size=64x48',
        '-frames:v',
        '1',
        image,
      ]);
      if (baseResult.exitCode != 0 || imageResult.exitCode != 0) {
        hasFfmpeg = false;
      }
    });

    tearDownAll(() => directory.delete(recursive: true));

    Future<(List<double>, List<double>)> render(
      ClipBlendMode mode, {
      double opacity = 1,
    }) async {
      final output = p.join(directory.path, '${mode.name}_$opacity.mp4');
      final arguments = _arguments(
        _overlayClip(mode, opacity: opacity),
        output,
        base: base,
        image: image,
      );
      final result = await Process.run('ffmpeg', arguments);
      expect(
        result.exitCode,
        0,
        reason: '${result.stderr}\n${_graph(arguments)}',
      );
      Future<List<double>> roi(String crop) async {
        final pixels = await Process.run('ffmpeg', [
          '-hide_banner',
          '-loglevel',
          'error',
          '-ss',
          '0.5',
          '-i',
          output,
          '-frames:v',
          '1',
          '-vf',
          'crop=$crop',
          '-pix_fmt',
          'rgb24',
          '-f',
          'rawvideo',
          'pipe:1',
        ], stdoutEncoding: null);
        final bytes = pixels.stdout as List<int>;
        final sums = [0.0, 0.0, 0.0];
        for (var i = 0; i + 2 < bytes.length; i += 3) {
          for (var c = 0; c < 3; c++) {
            sums[c] += bytes[i + c];
          }
        }
        final count = bytes.length ~/ 3;
        return [for (final sum in sums) sum / count];
      }

      return (await roi('16:12:72:39'), await roi('12:12:2:2'));
    }

    void expectNear(List<double> actual, List<int> expected, double tolerance) {
      for (var c = 0; c < 3; c++) {
        expect(actual[c], closeTo(expected[c], tolerance), reason: '$actual');
      }
    }

    test('Normal paints the white-ish layer', () async {
      if (!hasFfmpeg) return markTestSkipped('Desktop FFmpeg is unavailable.');
      final (center, corner) = await render(ClipBlendMode.normal);
      expectNear(center, [0xF2, 0xF2, 0xF2], 10);
      expectNear(corner, [0x33, 0x66, 0xCC], 10);
    });

    test('Multiply with a white-ish layer keeps the base colour', () async {
      if (!hasFfmpeg) return markTestSkipped('Desktop FFmpeg is unavailable.');
      final (center, corner) = await render(ClipBlendMode.multiply);
      // 0xF2/255 = 0.95 of the base.
      expectNear(center, [0x30, 0x61, 0xC2], 10);
      expectNear(corner, [0x33, 0x66, 0xCC], 10);
    });

    test('Screen brightens the base towards white', () async {
      if (!hasFfmpeg) return markTestSkipped('Desktop FFmpeg is unavailable.');
      final (center, corner) = await render(ClipBlendMode.screen);
      for (var c = 0; c < 3; c++) {
        expect(center[c], greaterThan(corner[c] + 20));
      }
      expect(center[0], greaterThan(0xE8));
      expectNear(corner, [0x33, 0x66, 0xCC], 10);
    });

    test('opacity mixes the blended result with the base', () async {
      if (!hasFfmpeg) return markTestSkipped('Desktop FFmpeg is unavailable.');
      final (full, _) = await render(ClipBlendMode.difference);
      final (half, corner) = await render(
        ClipBlendMode.difference,
        opacity: 0.5,
      );
      for (var c = 0; c < 3; c++) {
        final midpoint = (full[c] + corner[c]) / 2;
        expect(half[c], closeTo(midpoint, 14), reason: '$half vs $midpoint');
      }
    });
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
