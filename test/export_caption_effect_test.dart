import 'dart:io';

import 'package:caption_craft/core/utils/caption_font_service.dart';
import 'package:caption_craft/core/utils/subtitle_export_service.dart';
import 'package:caption_craft/core/utils/timeline_export_service.dart';
import 'package:caption_craft/features/editor/models/export_settings.dart';
import 'package:caption_craft/features/editor/models/subtitle_entry.dart';
import 'package:caption_craft/features/editor/models/subtitle_style_model.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/models/word_timing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('caption export safeguards', () {
    test('bounds imported cues to the playable composition', () {
      final inside = SubtitleEntry(
        id: 'inside',
        startTime: const Duration(seconds: 1),
        endTime: const Duration(seconds: 2),
        text: 'Inside',
      );
      final crossing = SubtitleEntry(
        id: 'crossing',
        startTime: const Duration(milliseconds: 2500),
        endTime: const Duration(seconds: 5),
        text: 'Crossing',
      );
      final outside = SubtitleEntry(
        id: 'outside',
        startTime: const Duration(seconds: 6),
        endTime: const Duration(seconds: 7),
        text: 'Outside',
      );

      final result = SubtitleExportService.clampEntriesToDuration([
        outside,
        crossing,
        inside,
      ], const Duration(seconds: 3));

      expect(result.map((entry) => entry.id), ['inside', 'crossing']);
      expect(result.first, same(inside));
      expect(result.last.endTime, const Duration(seconds: 3));
    });

    test('resolves visible captions without losing rich cue data', () {
      final richEntry = SubtitleEntry(
        id: 'enabled',
        startTime: const Duration(milliseconds: 500),
        endTime: const Duration(seconds: 2),
        text: 'Keep every word',
        confidenceScore: 0.73,
        words: const [
          WordTiming(
            word: 'Keep',
            startTime: Duration(milliseconds: 500),
            endTime: Duration(milliseconds: 850),
          ),
          WordTiming(
            word: 'every',
            startTime: Duration(milliseconds: 900),
            endTime: Duration(milliseconds: 1300),
          ),
          WordTiming(
            word: 'word',
            startTime: Duration(milliseconds: 1400),
            endTime: Duration(milliseconds: 1900),
          ),
        ],
        styleOverride: const SubtitleStyleModel(
          fontFamily: 'Poppins',
          isBold: true,
        ),
      );
      final disabledEntry = SubtitleEntry(
        id: 'disabled',
        startTime: const Duration(seconds: 2),
        endTime: const Duration(seconds: 3),
        text: 'Do not render',
      );
      final hiddenEntry = SubtitleEntry(
        id: 'hidden',
        startTime: const Duration(seconds: 3),
        endTime: const Duration(seconds: 4),
        text: 'Hidden track',
      );
      final importedEntry = SubtitleEntry(
        id: 'imported',
        startTime: const Duration(seconds: 4),
        endTime: const Duration(seconds: 5),
        text: 'Migration-safe caption',
      );
      final timeline = EditorTimeline(
        tracks: [
          TimelineTrack(
            id: 'visible_subtitles',
            name: 'Captions',
            type: TimelineTrackType.subtitle,
            clips: [
              TimelineClip.fromSubtitleEntry(
                richEntry,
                trackId: 'visible_subtitles',
              ),
              TimelineClip.fromSubtitleEntry(
                disabledEntry,
                trackId: 'visible_subtitles',
              ).copyWith(enabled: false),
            ],
          ),
          TimelineTrack(
            id: 'hidden_subtitles',
            name: 'Hidden captions',
            type: TimelineTrackType.subtitle,
            isHidden: true,
            clips: [
              TimelineClip.fromSubtitleEntry(
                hiddenEntry,
                trackId: 'hidden_subtitles',
              ),
            ],
          ),
        ],
      );

      final resolved = SubtitleExportService.effectiveTimelineCaptions(
        timeline: timeline,
        entries: [richEntry, disabledEntry, hiddenEntry, importedEntry],
      );

      expect(resolved.map((entry) => entry.id), ['enabled', 'imported']);
      expect(identical(resolved.first, richEntry), isTrue);
      expect(resolved.first.words, same(richEntry.words));
      expect(resolved.first.styleOverride, same(richEntry.styleOverride));
      expect(resolved.first.confidenceScore, 0.73);
    });

    test('preflight rejects empty ASS output and accepts dialogue', () async {
      final directory = await Directory.systemTemp.createTemp(
        'captioncraft_ass_preflight_',
      );
      addTearDown(() async {
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });

      final missing = File('${directory.path}/missing.ass');
      await expectLater(
        SubtitleExportService.preflightAssFile(missing.path),
        throwsA(isA<StateError>()),
      );

      final empty = File('${directory.path}/empty.ass');
      await empty.writeAsString('');
      await expectLater(
        SubtitleExportService.preflightAssFile(empty.path),
        throwsA(isA<StateError>()),
      );

      final headerOnly = File('${directory.path}/header.ass');
      await headerOnly.writeAsString('[Events]\nFormat: Layer, Start, End\n');
      await expectLater(
        SubtitleExportService.preflightAssFile(headerOnly.path),
        throwsA(isA<StateError>()),
      );

      final valid = File('${directory.path}/valid.ass');
      await valid.writeAsString(
        '[Events]\n'
        'Dialogue: 0,0:00:00.00,0:00:01.00,Default,,0,0,0,,Visible\n',
      );
      final result = await SubtitleExportService.preflightAssFile(valid.path);
      expect(result.fileSize, greaterThan(0));
      expect(result.dialogueCount, 1);
    });

    test('ASS font names always resolve to bundled families', () {
      expect(CaptionFontService.resolveFamily('Arial'), 'Roboto');
      expect(CaptionFontService.resolveFamily('unknown-device-font'), 'Inter');

      final document = SubtitleExportService.buildAssDocument([
        SubtitleEntry(
          startTime: Duration.zero,
          endTime: const Duration(seconds: 1),
          text: 'Bundled font',
        ),
      ], const SubtitleStyleModel(fontFamily: 'Arial'));
      expect(document, contains('Style: Default,Roboto,'));
    });

    test('timeline text rotation and opacity survive ASS export', () async {
      const pathProviderChannel = MethodChannel(
        'plugins.flutter.io/path_provider',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            pathProviderChannel,
            (_) async => Directory.systemTemp.path,
          );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pathProviderChannel, null);
      });
      final clip = TimelineClip(
        id: 'title',
        trackId: 'text-track',
        type: TimelineTrackType.text,
        label: 'Title',
        text: 'Title',
        startTime: Duration.zero,
        endTime: const Duration(seconds: 2),
        transform: const TimelineTransform(
          rotation: 0.7853981633974483,
          opacity: 0.5,
          scale: 1.25,
          offsetX: 40,
          offsetY: -20,
        ),
        subtitleStyle: const SubtitleStyleModel(
          position: SubtitlePosition.center,
          fontSize: 32,
        ),
      );
      final path = await TimelineExportService.buildAssTrack(
        timeline: EditorTimeline(
          tracks: [
            TimelineTrack(
              id: 'text-track',
              name: 'Text',
              type: TimelineTrackType.text,
              section: TimelineTrackSection.textSubtitle,
              clips: [clip],
            ),
          ],
        ),
        subtitleEntries: const [],
        globalSubtitleStyle: const SubtitleStyleModel(),
        settings: const ExportSettings(),
        canvasSize: const ExportCanvasSize(
          width: 1920,
          height: 1080,
          framesPerSecond: 30,
        ),
      );
      addTearDown(() async {
        if (path != null && await File(path).exists()) {
          await File(path).delete();
        }
      });

      final document = await File(path!).readAsString();
      final style = document
          .split(RegExp(r'\r?\n'))
          .singleWhere((line) => line.startsWith('Style: Cue0,'))
          .split(',');
      expect(style[3], '&H7FFFFFFF');
      expect(style[5], '&H7F000000');
      expect(style[14], '45');
    });
  });

  group('timed export effects', () {
    test('effect clips round-trip and are applied before captions', () {
      final baseClip = TimelineClip(
        id: 'base_clip',
        trackId: 'base_track',
        type: TimelineTrackType.video,
        label: 'Base',
        assetId: 'base_asset',
        startTime: Duration.zero,
        endTime: const Duration(seconds: 3),
      );
      final baseTrack = TimelineTrack(
        id: 'base_track',
        name: 'Video 1',
        type: TimelineTrackType.video,
        section: TimelineTrackSection.baseVideo,
        clips: [baseClip],
      );
      final regionBlur = TimelineClip.effect(
        id: 'blur_effect',
        trackId: 'effect_track',
        effectKind: TimelineEffectKind.blur,
        label: 'Region blur',
        startTime: const Duration(milliseconds: 500),
        endTime: const Duration(milliseconds: 1500),
        blur: const ClipBlurSettings(
          mode: ClipBlurMode.region,
          strength: 14,
          regionX: 0.1,
          regionY: 0.2,
          regionWidth: 0.4,
          regionHeight: 0.3,
        ),
      );
      final warmFilter = TimelineClip.effect(
        id: 'filter_effect',
        trackId: 'filter_track',
        effectKind: TimelineEffectKind.filter,
        label: 'Warm',
        startTime: const Duration(seconds: 1),
        endTime: const Duration(milliseconds: 2500),
        colorAdjustments: ClipColorAdjustments.forPreset(ClipFilterPreset.warm),
      );
      final blurTrack = TimelineTrack(
        id: 'effect_track',
        name: 'Blur',
        type: TimelineTrackType.effect,
        section: TimelineTrackSection.overlay,
        clips: [regionBlur],
      );
      final filterTrack = TimelineTrack(
        id: 'filter_track',
        name: 'Filter',
        type: TimelineTrackType.effect,
        section: TimelineTrackSection.overlay,
        clips: [warmFilter],
      );
      // Rows are persisted top-to-bottom. Concurrent effects belong on
      // separate lanes, both above the main visual lane.
      final timeline = EditorTimeline(
        tracks: [blurTrack, filterTrack, baseTrack],
      );

      final restored = EditorTimeline.fromJson(timeline.toJson());
      expect(
        restored.tracks
            .singleWhere((track) => track.id == blurTrack.id)
            .clips
            .single
            .effectKind,
        TimelineEffectKind.blur,
      );
      expect(
        restored.tracks
            .singleWhere((track) => track.id == filterTrack.id)
            .clips
            .single
            .effectKind,
        TimelineEffectKind.filter,
      );

      final restoredBase = restored.tracks.singleWhere(
        (track) => track.id == baseTrack.id,
      );

      final arguments = TimelineExportService.buildFfmpegArguments(
        timeline: restored,
        inputs: [
          TimelineRenderInput(
            index: 0,
            trackIndex: restored.tracks.indexOf(restoredBase),
            track: restoredBase,
            clip: restoredBase.clips.single,
            asset: null,
            sourcePath: 'base.mp4',
            hasAudio: false,
          ),
        ],
        settings: const ExportSettings(includeAudio: false),
        canvasSize: const ExportCanvasSize(
          width: 640,
          height: 360,
          framesPerSecond: 30,
        ),
        timelineDuration: const Duration(seconds: 3),
        assPath: 'C:/tmp/captions.ass',
        captionFontDirectory: 'C:/tmp/caption fonts',
        outputPath: 'output.mp4',
      );
      final graph = arguments[arguments.indexOf('-filter_complex') + 1];

      expect(graph, contains('gte(t,0.500000)*lt(t,1.500000)'));
      expect(graph, contains('gte(t,1.000000)*lt(t,2.500000)'));
      expect(graph, contains('effectBlurRegion'));
      expect(graph, contains('colorchannelmixer=rr='));
      expect(graph, contains(r'fontsdir=C\\:/tmp/caption\\ fonts'));
      expect(graph.indexOf('timelineEffect'), lessThan(graph.indexOf('ass=')));
      // Source frames are normalized before effect automation, then the final
      // composition retains its output frame-rate contract.
      expect(RegExp(r'fps=30').allMatches(graph), hasLength(2));
      expect(arguments, isNot(contains('-r')));
    });
  });
}
