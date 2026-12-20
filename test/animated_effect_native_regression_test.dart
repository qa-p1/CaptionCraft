import 'dart:io';

import 'package:caption_craft/core/utils/timeline_export_service.dart';
import 'package:caption_craft/features/editor/models/editor_effect_models.dart';
import 'package:caption_craft/features/editor/models/export_settings.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'identical Glow and Drop Shadow keys preserve static composite pixels',
    () async {
      if (!await _hasFfmpeg()) return;
      for (final type in [EditorEffectType.glow, EditorEffectType.dropShadow]) {
        final property = type == EditorEffectType.glow ? 'radius' : 'blur';
        final original = EditorEffect(
          type: type,
          parameters: {'radius': 4.0, 'blur': 4.0, 'amount': 0.65},
        );
        final animated = original.copyWith(
          keyframes: [
            EditorEffectParameterKeyframe(
              parameter: property,
              time: Duration.zero,
              value: 4,
            ),
            EditorEffectParameterKeyframe(
              parameter: property,
              time: const Duration(seconds: 1),
              value: 4,
            ),
          ],
        );
        expect(
          await _render(animated),
          await _render(original),
          reason: '${type.name} changed its source-preserving algorithm',
        );
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'changing composites retain the source and accept native automation commands',
    () async {
      if (!await _hasFfmpeg()) return;
      for (final type in [
        EditorEffectType.glow,
        EditorEffectType.bloom,
        EditorEffectType.cinematicGlow,
        EditorEffectType.glare,
        EditorEffectType.bokeh,
        EditorEffectType.flare,
        EditorEffectType.lightLeak,
        EditorEffectType.prism,
        EditorEffectType.dropShadow,
        EditorEffectType.outline,
        EditorEffectType.stroke,
        EditorEffectType.reflection,
      ]) {
        final effect = EditorEffect(
          type: type,
          keyframes: [
            EditorEffectParameterKeyframe(
              parameter: 'amount',
              time: Duration.zero,
              value: 0.1,
            ),
            EditorEffectParameterKeyframe(
              parameter: 'amount',
              time: const Duration(milliseconds: 200),
              value: 0.8,
            ),
            EditorEffectParameterKeyframe(
              parameter: 'amount',
              time: const Duration(milliseconds: 400),
              value: 0.1,
            ),
          ],
        );
        final pixels = await _render(effect);
        expect(pixels, hasLength(64 * 64 * 4 * 30));
        final center = (32 * 64 + 32) * 4;
        if (type == EditorEffectType.glow ||
            type == EditorEffectType.dropShadow) {
          expect(
            pixels[center],
            greaterThan(240),
            reason: '${type.name} destroyed the original',
          );
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'a brief keyframe pulse is present in the actual 600-second export graph',
    () async {
      if (!await _hasFfmpeg()) return;
      final directory = await Directory.systemTemp.createTemp('effect_pulse_');
      addTearDown(() => directory.delete(recursive: true));
      final source = '${directory.path}/source.png';
      final created = await Process.run('ffmpeg', [
        '-v',
        'error',
        '-f',
        'lavfi',
        '-i',
        _source,
        '-frames:v',
        '1',
        source,
      ]);
      expect(created.exitCode, 0, reason: '${created.stderr}');
      final asset = EditorAssetReference(
        id: 'asset',
        type: EditorAssetType.image,
        label: 'Image',
        sourcePath: source,
      );
      final effect = EditorEffect(
        type: EditorEffectType.gaussianBlur,
        parameters: {'radius': 2.0},
        keyframes: [
          EditorEffectParameterKeyframe(
            parameter: 'radius',
            time: Duration.zero,
            value: 2,
          ),
          EditorEffectParameterKeyframe(
            parameter: 'radius',
            time: const Duration(milliseconds: 200),
            value: 32,
          ),
          EditorEffectParameterKeyframe(
            parameter: 'radius',
            time: const Duration(milliseconds: 400),
            value: 2,
          ),
        ],
      );
      final clip = TimelineClip(
        id: 'image',
        trackId: 'base',
        type: TimelineTrackType.video,
        label: 'Image',
        assetId: 'asset',
        startTime: Duration.zero,
        endTime: const Duration(seconds: 600),
        sourceDuration: const Duration(seconds: 600),
        effectStack: EditorEffectStack(effects: [effect]),
      );
      final track = TimelineTrack(
        id: 'base',
        name: 'Base',
        type: TimelineTrackType.video,
        clips: [clip],
      );
      final timeline = EditorTimeline(assets: [asset], tracks: [track]);
      final args = TimelineExportService.buildFfmpegArguments(
        timeline: timeline,
        inputs: [
          TimelineRenderInput(
            index: 0,
            trackIndex: 0,
            track: track,
            clip: clip,
            asset: asset,
            sourcePath: source,
            hasAudio: false,
          ),
        ],
        settings: const ExportSettings(includeAudio: false),
        canvasSize: const ExportCanvasSize(
          width: 64,
          height: 64,
          framesPerSecond: 30,
        ),
        timelineDuration: const Duration(seconds: 600),
        assPath: null,
        outputPath: '${directory.path}/output.mp4',
      );
      final graph = args[args.indexOf('-filter_complex') + 1];
      expect(graph, contains('sendcmd'));
      expect(graph, contains('32'));
      // Render only the beginning of the real long-clip graph. The authored peak
      // must affect pixels; source duration must not alter its timing.
      args.insertAll(args.length - 1, ['-t', '0.6']);
      final rendered = await Process.run('ffmpeg', ['-v', 'error', ...args]);
      expect(rendered.exitCode, 0, reason: '${rendered.stderr}');
      final decoded = await Process.run('ffmpeg', [
        '-v',
        'error',
        '-i',
        '${directory.path}/output.mp4',
        '-f',
        'rawvideo',
        '-pix_fmt',
        'rgb24',
        '-',
      ], stdoutEncoding: null);
      expect(decoded.exitCode, 0, reason: '${decoded.stderr}');
      final pixels = decoded.stdout as List<int>;
      const frameSize = 64 * 64 * 3;
      const center = (32 * 64 + 32) * 3;
      final atStart = pixels[center];
      final atPeak = pixels[6 * frameSize + center];
      final afterPulse = pixels[15 * frameSize + center];
      expect(atPeak, lessThan(atStart - 60));
      expect(afterPulse, closeTo(atStart, 5));
    },
  );
}

const _source =
    'color=c=0x303030:s=64x64:r=30:d=1,drawbox=x=24:y=24:w=16:h=16:color=white:t=fill,format=rgba';

Future<List<int>> _render(EditorEffect effect) async {
  final plan = TimelineExportService.buildEditorEffectGraphPlanForTesting(
    effect,
    animationDuration: const Duration(seconds: 1),
    framesPerSecond: 30,
  );
  final result = await Process.run('ffmpeg', [
    '-v',
    'debug',
    '-filter_complex_threads',
    '1',
    '-f',
    'lavfi',
    '-i',
    _source,
    '-filter_complex',
    '[0:v]null[input];${plan.filterGraph}',
    '-map',
    '[${plan.outputLabel}]',
    '-frames:v',
    '30',
    '-pix_fmt',
    'rgba',
    '-f',
    'rawvideo',
    '-',
  ], stdoutEncoding: null);
  expect(
    result.exitCode,
    0,
    reason: '${effect.type.name}: ${result.stderr}\n${plan.filterGraph}',
  );
  expect(
    RegExp(r'Command reply.*ret:(?!Success)').allMatches('${result.stderr}'),
    isEmpty,
    reason: '${effect.type.name}: native automation command was rejected',
  );
  return result.stdout as List<int>;
}

Future<bool> _hasFfmpeg() async {
  try {
    if ((await Process.run('ffmpeg', ['-version'])).exitCode == 0) return true;
  } on ProcessException {
    // Optional native fixtures.
  }
  markTestSkipped('FFmpeg is unavailable.');
  return false;
}
