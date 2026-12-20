import 'dart:io';

import 'package:caption_craft/core/utils/timeline_export_service.dart';
import 'package:caption_craft/features/editor/models/export_settings.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/services/layout_templates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _settings = ExportSettings(
  quality: ExportQuality.maximum,
  includeAudio: false,
  saveToGallery: false,
);

/// Real FFmpeg renders of layouts: each colour must land in its own cell.
void main() {
  late Directory directory;
  late bool hasFfmpeg;
  final sources = <String, String>{};

  Future<bool> run(List<String> arguments) async {
    final result = await Process.run('ffmpeg', arguments);
    return result.exitCode == 0;
  }

  setUpAll(() async {
    try {
      hasFfmpeg = (await Process.run('ffmpeg', ['-version'])).exitCode == 0;
    } catch (_) {
      hasFfmpeg = false;
    }
    directory = await Directory.systemTemp.createTemp('cc-layouts-');
    if (!hasFfmpeg) return;
    Future<void> make(String name, String color, String size) async {
      final path = p.join(directory.path, '$name.mp4');
      final ok = await run([
        '-y',
        '-f',
        'lavfi',
        '-i',
        'color=c=$color:size=$size:rate=10:duration=1',
        '-c:v',
        'libx264',
        '-crf',
        '10',
        '-pix_fmt',
        'yuv444p',
        path,
      ]);
      if (!ok) hasFfmpeg = false;
      sources[name] = path;
    }

    await make('red', 'red', '160x90');
    await make('blue', 'blue', '160x90');
    await make('tallGreen', 'lime', '90x160');
  });

  tearDownAll(() => directory.delete(recursive: true));

  Future<String> render({
    required LayoutTemplate template,
    required ExportCanvasSize canvas,
    required String baseSource,
    required String overlaySource,
    required double baseAspect,
    required double overlayAspect,
    LayoutGap gap = LayoutGap.none,
  }) async {
    TimelineClip clip(String id, String track) => TimelineClip(
      id: id,
      trackId: track,
      type: TimelineTrackType.video,
      label: id,
      assetId: id,
      startTime: Duration.zero,
      endTime: const Duration(seconds: 1),
    );
    final timeline = EditorTimeline(
      assets: [
        EditorAssetReference(
          id: 'base',
          type: EditorAssetType.video,
          label: 'Base',
          sourcePath: baseSource,
          metadata: const {'durationMs': 1000},
        ),
        EditorAssetReference(
          id: 'top',
          type: EditorAssetType.video,
          label: 'Top',
          sourcePath: overlaySource,
          metadata: const {'durationMs': 1000},
        ),
      ],
      tracks: [
        TimelineTrack(
          id: 'overlay',
          name: 'Overlay',
          type: TimelineTrackType.video,
          section: TimelineTrackSection.overlay,
          clips: [clip('top', 'overlay')],
        ),
        TimelineTrack(
          id: 'base',
          name: 'Base',
          type: TimelineTrackType.video,
          section: TimelineTrackSection.baseVideo,
          clips: [clip('base', 'base')],
        ),
      ],
    );
    final result = LayoutTemplates.apply(
      timeline,
      clipIds: const ['base', 'top'],
      template: template,
      gap: gap,
      canvasAspect: canvas.width / canvas.height,
      sourceAspects: {'base': baseAspect, 'top': overlayAspect},
    );
    expect(result.error, isNull);
    final laidOut = result.timeline!;
    TimelineTrack track(String id) =>
        laidOut.tracks.firstWhere((candidate) => candidate.id == id);
    final output = p.join(
      directory.path,
      '${template.kind.name}_${canvas.width}x${canvas.height}_${gap.name}.mp4',
    );
    final arguments = TimelineExportService.buildFfmpegArguments(
      timeline: laidOut,
      inputs: [
        TimelineRenderInput(
          index: 0,
          trackIndex: 0,
          track: track('overlay'),
          clip: track('overlay').clips.single,
          asset: laidOut.assets[1],
          sourcePath: overlaySource,
          hasAudio: false,
        ),
        TimelineRenderInput(
          index: 1,
          trackIndex: 1,
          track: track('base'),
          clip: track('base').clips.single,
          asset: laidOut.assets[0],
          sourcePath: baseSource,
          hasAudio: false,
        ),
      ],
      settings: _settings,
      canvasSize: canvas,
      timelineDuration: const Duration(seconds: 1),
      assPath: null,
      outputPath: output,
    );
    final rendered = await Process.run('ffmpeg', arguments);
    expect(rendered.exitCode, 0, reason: '${rendered.stderr}');
    return output;
  }

  /// Average RGB of a `w:h:x:y` region of the frame at 0.5 s.
  Future<List<double>> roi(String video, String crop) async {
    final pixels = await Process.run('ffmpeg', [
      '-hide_banner',
      '-loglevel',
      'error',
      '-ss',
      '0.5',
      '-i',
      video,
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

  void expectColor(List<double> actual, List<int> expected) {
    for (var c = 0; c < 3; c++) {
      expect(actual[c], closeTo(expected[c], 24), reason: '$actual');
    }
  }

  test('side by side on 16:9 renders red on the left half and blue on the '
      'right half', () async {
    if (!hasFfmpeg) return markTestSkipped('Desktop FFmpeg is unavailable.');
    final video = await render(
      template: LayoutTemplates.sideBySide,
      canvas: const ExportCanvasSize(
        width: 320,
        height: 180,
        framesPerSecond: 10,
      ),
      baseSource: sources['red']!,
      overlaySource: sources['blue']!,
      baseAspect: 16 / 9,
      overlayAspect: 16 / 9,
    );
    // Whole halves, minus a 2 px margin at the shared edge.
    expectColor(await roi(video, '158:180:0:0'), [255, 0, 0]);
    expectColor(await roi(video, '158:180:162:0'), [0, 0, 255]);
    // No background shows anywhere along the corners.
    expectColor(await roi(video, '4:4:0:0'), [255, 0, 0]);
    expectColor(await roi(video, '4:4:316:176'), [0, 0, 255]);
  });

  test('top & bottom on 9:16 fills both halves from a landscape and a '
      'portrait source', () async {
    if (!hasFfmpeg) return markTestSkipped('Desktop FFmpeg is unavailable.');
    final video = await render(
      template: LayoutTemplates.topAndBottom,
      canvas: const ExportCanvasSize(
        width: 180,
        height: 320,
        framesPerSecond: 10,
      ),
      baseSource: sources['red']!,
      overlaySource: sources['tallGreen']!,
      baseAspect: 16 / 9,
      overlayAspect: 9 / 16,
    );
    expectColor(await roi(video, '180:158:0:0'), [255, 0, 0]);
    expectColor(await roi(video, '180:158:0:162'), [0, 255, 0]);
  });

  test('picture-in-picture keeps the base full frame with the inset in its '
      'corner and a gap shows the background', () async {
    if (!hasFfmpeg) return markTestSkipped('Desktop FFmpeg is unavailable.');
    final video = await render(
      template: LayoutTemplates.pipTopRight,
      canvas: const ExportCanvasSize(
        width: 320,
        height: 180,
        framesPerSecond: 10,
      ),
      baseSource: sources['red']!,
      overlaySource: sources['blue']!,
      baseAspect: 16 / 9,
      overlayAspect: 16 / 9,
    );
    // Inset: a third of the canvas (~107x60), 36/1080 of the short edge
    // (~6 px) from the top-right corner.
    expectColor(await roi(video, '90:46:220:13'), [0, 0, 255]);
    expectColor(await roi(video, '120:100:10:70'), [255, 0, 0]);

    final framed = await render(
      template: LayoutTemplates.sideBySide,
      canvas: const ExportCanvasSize(
        width: 640,
        height: 360,
        framesPerSecond: 10,
      ),
      baseSource: sources['red']!,
      overlaySource: sources['blue']!,
      baseAspect: 16 / 9,
      overlayAspect: 16 / 9,
      gap: LayoutGap.wide,
    );
    // 16 px at 1080 is ~5 px at 360: the edges and the gutter are
    // background.
    expectColor(await roi(framed, '2:100:0:130'), [0, 0, 0]);
    expectColor(await roi(framed, '2:100:319:130'), [0, 0, 0]);
    expectColor(await roi(framed, '240:240:40:60'), [255, 0, 0]);
    expectColor(await roi(framed, '240:240:360:60'), [0, 0, 255]);
  });
}
