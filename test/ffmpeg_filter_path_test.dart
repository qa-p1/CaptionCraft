import 'dart:io';

import 'package:caption_craft/core/utils/ffmpeg_filter_escape.dart';
import 'package:caption_craft/core/utils/timeline_export_service.dart';
import 'package:caption_craft/features/editor/models/editor_effect_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'native LUT and captions read apostrophes and filter punctuation in parent paths',
    () async {
      try {
        if ((await Process.run('ffmpeg', ['-version'])).exitCode != 0) {
          markTestSkipped('FFmpeg is unavailable.');
          return;
        }
      } on ProcessException {
        markTestSkipped('FFmpeg is unavailable.');
        return;
      }
      final root = await Directory.systemTemp.createTemp('filter_path_');
      addTearDown(() => root.delete(recursive: true));
      final directory = await Directory(
        "${root.path}/O'Brien, [fonts]; support: folder${Platform.isWindows ? '' : r'\literal'}",
      ).create();
      final lut = File('${directory.path}/identity.cube');
      await lut.writeAsString(
        'LUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n',
      );
      final lutFilters =
          TimelineExportService.buildEditorEffectFiltersForTesting(
            EditorEffect(
              type: EditorEffectType.lut,
              parameters: {'path': lut.path},
            ),
          );
      final ass = File('${directory.path}/captions.ass');
      await ass.writeAsString('''[Script Info]
ScriptType: v4.00+
PlayResX: 64
PlayResY: 64
[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Default,DejaVu Sans,12,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,0,0,2,0,0,0,1
[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:00.00,0:00:01.00,Default,,0,0,0,,Caption
''');
      final graph = [
        ...lutFilters,
        'ass=filename=${escapeFfmpegFilterValue(ass.path)}:fontsdir=${escapeFfmpegFilterValue(directory.path)}',
      ].join(',');
      final result = await Process.run('ffmpeg', [
        '-v',
        'error',
        '-f',
        'lavfi',
        '-i',
        'color=s=64x64:d=0.1',
        '-vf',
        graph,
        '-frames:v',
        '1',
        '-f',
        'null',
        '-',
      ]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
    },
  );
}
