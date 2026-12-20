import 'package:caption_craft/core/utils/timeline_export_service.dart';
import 'package:caption_craft/features/editor/models/export_settings.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/services/editor_shortcuts.dart';
import 'package:caption_craft/features/editor/widgets/framing_guides_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pumpOverlay(
  WidgetTester tester,
  FramingGuides guides, {
  Size size = const Size(180, 320),
}) {
  return tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox.fromSize(
          size: size,
          child: FramingGuidesOverlay(guides: guides),
        ),
      ),
    ),
  );
}

Finder get _painter => find.byKey(const ValueKey('framing_guides_overlay'));

void main() {
  group('workspace settings', () {
    test('new guide flags stay out of the JSON until they are on', () {
      const settings = TimelineWorkspaceSettings();
      final json = settings.toJson();
      expect(json.containsKey('showCenterCross'), isFalse);
      expect(json.containsKey('showSocialSafeZone'), isFalse);
      expect(settings.showCenterCross, isFalse);
      expect(settings.showSocialSafeZone, isFalse);
    });

    test('round-trip when on', () {
      final settings = const TimelineWorkspaceSettings().copyWith(
        showCenterCross: true,
        showSocialSafeZone: true,
      );
      final json = settings.toJson();
      expect(json['showCenterCross'], isTrue);
      expect(json['showSocialSafeZone'], isTrue);
      final restored = TimelineWorkspaceSettings.fromJson(json);
      expect(restored.showCenterCross, isTrue);
      expect(restored.showSocialSafeZone, isTrue);
      // Older settings still load.
      final older = TimelineWorkspaceSettings.fromJson(
        const TimelineWorkspaceSettings().toJson(),
      );
      expect(older.showCenterCross, isFalse);
    });
  });

  group('guides from a timeline', () {
    test('thirds is the 3x3 grid, safe areas the canvas flag', () {
      final timeline = EditorTimeline(
        canvasSettings: const CanvasSettings(
          showGrid: true,
          gridDivisions: 3,
          showSafeAreas: false,
        ),
        workspaceSettings: const TimelineWorkspaceSettings().copyWith(
          showCenterCross: true,
        ),
      );
      final guides = FramingGuides.of(timeline);
      expect(guides.ruleOfThirds, isTrue);
      expect(guides.safeAreas, isFalse);
      expect(guides.centerCross, isTrue);
      expect(guides.socialSafeZone, isFalse);
      expect(guides.any, isTrue);
    });

    test('a 4x4 grid is not rule of thirds', () {
      final guides = FramingGuides.of(
        EditorTimeline(
          canvasSettings: const CanvasSettings(
            showGrid: true,
            gridDivisions: 4,
          ),
        ),
      );
      expect(guides.ruleOfThirds, isFalse);
      expect(guides.grid, isTrue);
    });
  });

  group('overlay', () {
    testWidgets('is absent when every guide is off', (tester) async {
      await _pumpOverlay(tester, const FramingGuides());
      expect(_painter, findsNothing);
    });

    testWidgets('paints the thirds lines', (tester) async {
      await _pumpOverlay(
        tester,
        const FramingGuides(grid: true, gridDivisions: 3),
      );
      expect(
        _painter,
        paints
          ..line(p1: const Offset(60, 0), p2: const Offset(60, 320))
          ..line(p1: const Offset(0, 320 / 3), p2: const Offset(180, 320 / 3))
          ..line(p1: const Offset(120, 0), p2: const Offset(120, 320)),
      );
    });

    testWidgets('paints the centre cross', (tester) async {
      await _pumpOverlay(tester, const FramingGuides(centerCross: true));
      expect(
        _painter,
        paints
          ..line(p1: const Offset(78, 160), p2: const Offset(102, 160))
          ..line(p1: const Offset(90, 148), p2: const Offset(90, 172)),
      );
    });

    testWidgets('paints title and action safe at 80% and 90%', (tester) async {
      await _pumpOverlay(tester, const FramingGuides(safeAreas: true));
      expect(
        _painter,
        paints
          ..rect(rect: const Rect.fromLTWH(9, 16, 162, 288))
          ..rect(rect: const Rect.fromLTWH(18, 32, 144, 256)),
      );
    });

    testWidgets('shades the social UI on a 9:16 canvas and labels it '
        'approximate', (tester) async {
      await _pumpOverlay(tester, const FramingGuides(socialSafeZone: true));
      final zone = FramingGuides.socialZones;
      expect(
        _painter,
        paints
          ..rect(rect: _scale(zone[0], const Size(180, 320)))
          ..rect(rect: _scale(zone[1], const Size(180, 320)))
          ..rect(rect: _scale(zone[2], const Size(180, 320))),
      );
      expect(FramingGuides.socialLabel, contains('approximate'));
    });

    testWidgets('leaves the social zone off a landscape canvas', (
      tester,
    ) async {
      await _pumpOverlay(
        tester,
        const FramingGuides(socialSafeZone: true),
        size: const Size(320, 180),
      );
      expect(_painter, isNot(paints..rect()));
    });
  });

  test('guides never reach the export graph', () {
    TimelineClip clip() => TimelineClip(
      id: 'clip',
      trackId: 'base',
      type: TimelineTrackType.video,
      label: 'Clip',
      assetId: 'asset',
      startTime: Duration.zero,
      endTime: const Duration(seconds: 1),
    );
    List<String> argumentsFor(EditorTimeline timeline) {
      final track = timeline.tracks.single;
      return TimelineExportService.buildFfmpegArguments(
        timeline: timeline,
        inputs: [
          TimelineRenderInput(
            index: 0,
            trackIndex: 0,
            track: track,
            clip: track.clips.single,
            asset: timeline.assets.single,
            sourcePath: '/tmp/clip.mp4',
            hasAudio: false,
          ),
        ],
        settings: const ExportSettings(includeAudio: false),
        canvasSize: const ExportCanvasSize(
          width: 1080,
          height: 1920,
          framesPerSecond: 30,
        ),
        timelineDuration: const Duration(seconds: 1),
        assPath: null,
        outputPath: '/tmp/out.mp4',
      );
    }

    final plain = EditorTimeline(
      canvasSettings: const CanvasSettings(showSafeAreas: false),
      assets: [
        EditorAssetReference(
          id: 'asset',
          type: EditorAssetType.video,
          label: 'Clip',
          sourcePath: '/tmp/clip.mp4',
        ),
      ],
      tracks: [
        TimelineTrack(
          id: 'base',
          name: 'Base',
          type: TimelineTrackType.video,
          section: TimelineTrackSection.baseVideo,
          clips: [clip()],
        ),
      ],
    );
    final guided = plain.copyWith(
      canvasSettings: const CanvasSettings(
        showSafeAreas: true,
        showGrid: true,
        gridDivisions: 3,
      ),
      workspaceSettings: const TimelineWorkspaceSettings().copyWith(
        showCenterCross: true,
        showSocialSafeZone: true,
      ),
    );
    expect(argumentsFor(guided), argumentsFor(plain));
  });

  test('G toggles the framing guides', () {
    expect(
      resolveEditorShortcut(
        key: LogicalKeyboardKey.keyG,
        controlOrMeta: false,
        shift: false,
        alt: false,
      ),
      EditorShortcutCommand.toggleFramingGuides,
    );
    expect(
      resolveEditorShortcut(
        key: LogicalKeyboardKey.keyG,
        controlOrMeta: true,
        shift: false,
        alt: false,
      ),
      isNull,
    );
  });
}

Rect _scale(Rect normalized, Size size) => Rect.fromLTWH(
  normalized.left * size.width,
  normalized.top * size.height,
  normalized.width * size.width,
  normalized.height * size.height,
);
