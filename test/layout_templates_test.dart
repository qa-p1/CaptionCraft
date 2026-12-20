import 'dart:ui';

import 'package:caption_craft/features/auth/providers/auth_provider.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/providers/editor_provider.dart';
import 'package:caption_craft/features/editor/services/layout_templates.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _wide = 16 / 9;
const _tall = 9 / 16;

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

void expectRect(Rect actual, Rect expected, {double tolerance = 1e-9}) {
  expect(actual.left, closeTo(expected.left, tolerance), reason: '$actual');
  expect(actual.top, closeTo(expected.top, tolerance), reason: '$actual');
  expect(actual.width, closeTo(expected.width, tolerance), reason: '$actual');
  expect(actual.height, closeTo(expected.height, tolerance), reason: '$actual');
}

TimelineClip clip(
  String id,
  String track, {
  num start = 0,
  num end = 4,
  TimelineTrackType type = TimelineTrackType.video,
  List<TimelineKeyframe>? keyframes,
  TimelineTransform transform = const TimelineTransform(),
}) => TimelineClip(
  id: id,
  trackId: track,
  type: type,
  label: id,
  assetId: id,
  startTime: s(start),
  endTime: s(end),
  keyframes: keyframes,
  transform: transform,
);

EditorTimeline fixture({
  List<TimelineClip> overlays = const [],
  List<TimelineClip> upper = const [],
  List<TimelineClip>? base,
  bool lockOverlay = false,
}) => EditorTimeline(
  tracks: [
    TimelineTrack(
      id: 'text',
      name: 'Text',
      type: TimelineTrackType.text,
      section: TimelineTrackSection.textSubtitle,
      clips: [
        TimelineClip(
          id: 'title',
          trackId: 'text',
          type: TimelineTrackType.text,
          label: 'Title',
          text: 'Hello',
          startTime: s(0),
          endTime: s(4),
        ),
      ],
    ),
    TimelineTrack(
      id: 'upper',
      name: 'Overlay 2',
      type: TimelineTrackType.video,
      section: TimelineTrackSection.overlay,
      clips: upper,
    ),
    TimelineTrack(
      id: 'overlay',
      name: 'Overlay 1',
      type: TimelineTrackType.video,
      section: TimelineTrackSection.overlay,
      isLocked: lockOverlay,
      clips: overlays,
    ),
    TimelineTrack(
      id: 'base',
      name: 'Base',
      type: TimelineTrackType.video,
      section: TimelineTrackSection.baseVideo,
      clips: base ?? [clip('main', 'base')],
    ),
  ],
);

TimelineClip clipIn(EditorTimeline timeline, String id) => timeline.tracks
    .expand((track) => track.clips)
    .firstWhere((c) => c.id == id);

void main() {
  group('cells', () {
    test('side by side splits a 16:9 canvas into two halves', () {
      final cells = LayoutTemplates.sideBySide.cells(canvasAspect: _wide);
      expect(cells, hasLength(2));
      expectRect(cells[0], const Rect.fromLTWH(0, 0, 0.5, 1));
      expectRect(cells[1], const Rect.fromLTWH(0.5, 0, 0.5, 1));
    });

    test(
      'a gap is measured in pixels of a 1080 short edge, inside and out',
      () {
        final cells = LayoutTemplates.sideBySide.cells(
          canvasAspect: _wide,
          gap: LayoutGap.thin,
        );
        // 1920x1080 virtual canvas with an 8 px border and gutter.
        const cellWidth = (1920 - 24) / 2;
        expectRect(
          cells[0],
          const Rect.fromLTWH(
            8 / 1920,
            8 / 1080,
            cellWidth / 1920,
            1064 / 1080,
          ),
        );
        expectRect(
          cells[1],
          const Rect.fromLTWH(
            (16 + cellWidth) / 1920,
            8 / 1080,
            cellWidth / 1920,
            1064 / 1080,
          ),
        );
      },
    );

    test(
      'every template has as many cells as slots, all inside the canvas',
      () {
        for (final template in LayoutTemplates.all) {
          for (final aspect in [_wide, _tall, 1.0, 4 / 5]) {
            for (final gap in LayoutGap.values) {
              final cells = template.cells(canvasAspect: aspect, gap: gap);
              expect(
                cells,
                hasLength(template.slotCount),
                reason: template.label,
              );
              for (final cell in cells) {
                expect(cell.left, greaterThanOrEqualTo(-1e-9));
                expect(cell.top, greaterThanOrEqualTo(-1e-9));
                expect(cell.right, lessThanOrEqualTo(1 + 1e-9));
                expect(cell.bottom, lessThanOrEqualTo(1 + 1e-9));
                expect(cell.width, greaterThan(0));
                expect(cell.height, greaterThan(0));
              }
            }
          }
        }
      },
    );

    test('grids tile the canvas exactly when there is no gap', () {
      final grid = LayoutTemplates.grid2x2.cells(canvasAspect: _tall);
      expectRect(grid[0], const Rect.fromLTWH(0, 0, 0.5, 0.5));
      expectRect(grid[3], const Rect.fromLTWH(0.5, 0.5, 0.5, 0.5));
      final rows = LayoutTemplates.threeRows.cells(canvasAspect: _wide);
      expectRect(rows[1], const Rect.fromLTWH(0, 1 / 3, 1, 1 / 3));
      final columns = LayoutTemplates.threeColumns.cells(canvasAspect: _wide);
      expectRect(columns[2], const Rect.fromLTWH(2 / 3, 0, 1 / 3, 1));
      final stack = LayoutTemplates.topAndBottom.cells(canvasAspect: _tall);
      expectRect(stack[1], const Rect.fromLTWH(0, 0.5, 1, 0.5));
    });

    test('big + two puts the big cell left on wide canvases, top on tall', () {
      final wide = LayoutTemplates.bigPlusTwo.cells(canvasAspect: _wide);
      expectRect(wide[0], const Rect.fromLTWH(0, 0, 2 / 3, 1));
      expectRect(wide[1], const Rect.fromLTWH(2 / 3, 0, 1 / 3, 0.5));
      expectRect(wide[2], const Rect.fromLTWH(2 / 3, 0.5, 1 / 3, 0.5));
      final tall = LayoutTemplates.bigPlusTwo.cells(canvasAspect: _tall);
      expectRect(tall[0], const Rect.fromLTWH(0, 0, 1, 2 / 3));
      expectRect(tall[1], const Rect.fromLTWH(0, 2 / 3, 0.5, 1 / 3));
      expectRect(tall[2], const Rect.fromLTWH(0.5, 2 / 3, 0.5, 1 / 3));
    });

    test('picture-in-picture fills with the first slot and insets the second '
        'in its corner with a margin', () {
      final cells = LayoutTemplates.pipTopRight.cells(canvasAspect: _wide);
      expectRect(cells[0], const Rect.fromLTWH(0, 0, 1, 1));
      final inset = cells[1];
      expect(inset.width, closeTo(1 / 3, 1e-9));
      expect(inset.height, closeTo(1 / 3, 1e-9));
      expect(inset.right, lessThan(1));
      expect(inset.top, greaterThan(0));
      // Same margin in pixels on both edges (1920x1080).
      expect((1 - inset.right) * 1920, closeTo(inset.top * 1080, 1e-6));

      final bottomLeft = LayoutTemplates.pipBottomLeft.cells(
        canvasAspect: _tall,
      )[1];
      expect(bottomLeft.left, greaterThan(0));
      expect(bottomLeft.left, lessThan(0.1));
      expect(bottomLeft.bottom, greaterThan(0.9));
      expect(bottomLeft.bottom, lessThan(1));
    });
  });

  group('cover crop', () {
    test('a 16:9 source in a square cell keeps the centre square', () {
      final crop = LayoutTemplates.coverCrop(
        sourceAspect: _wide,
        cellAspect: 1,
      );
      expect(crop.left, closeTo((1 - 9 / 16) / 2, 1e-9));
      expect(crop.right, closeTo((1 - 9 / 16) / 2, 1e-9));
      expect(crop.top, 0);
      expect(crop.bottom, 0);
    });

    test('a 9:16 source in a 16:9 cell keeps a centred horizontal band', () {
      final crop = LayoutTemplates.coverCrop(
        sourceAspect: _tall,
        cellAspect: _wide,
      );
      final visible = _tall / _wide;
      expect(crop.top, closeTo((1 - visible) / 2, 1e-9));
      expect(crop.bottom, closeTo((1 - visible) / 2, 1e-9));
      expect(crop.left, 0);
      expect(crop.right, 0);
    });

    test('a matching aspect needs no crop', () {
      expect(
        LayoutTemplates.coverCrop(
          sourceAspect: 1.5,
          cellAspect: 1.5,
        ).isIdentity,
        isTrue,
      );
    });
  });

  group('placement round trip', () {
    for (final canvasAspect in [_wide, _tall, 1.0, 4 / 5]) {
      for (final sourceAspect in [_wide, _tall, 4 / 3, 1.0]) {
        for (final isBase in [true, false]) {
          test('every cell is rendered exactly on canvas $canvasAspect, '
              'source $sourceAspect, ${isBase ? 'base' : 'overlay'}', () {
            for (final template in LayoutTemplates.all) {
              for (final gap in LayoutGap.values) {
                for (final cell in template.cells(
                  canvasAspect: canvasAspect,
                  gap: gap,
                )) {
                  final placement = LayoutTemplates.placementForCell(
                    cell: cell,
                    canvasAspect: canvasAspect,
                    sourceAspect: sourceAspect,
                    isBase: isBase,
                  );
                  expect(placement.fitMode, ClipFitMode.contain);
                  expect(placement.transform.rotation, 0);
                  final rendered = LayoutTemplates.renderedRect(
                    transform: placement.transform,
                    crop: placement.crop,
                    fitMode: placement.fitMode,
                    canvasAspect: canvasAspect,
                    sourceAspect: sourceAspect,
                    isBase: isBase,
                  );
                  expectRect(rendered, cell, tolerance: 1e-6);
                }
              }
            }
          });
        }
      }
    }

    test('keeps opacity and flips, clears rotation', () {
      final placement = LayoutTemplates.placementForCell(
        cell: const Rect.fromLTWH(0, 0, 0.5, 1),
        canvasAspect: _wide,
        sourceAspect: _wide,
        isBase: false,
        current: const TimelineTransform(
          rotation: 0.4,
          opacity: 0.7,
          flipX: true,
        ),
      );
      expect(placement.transform.rotation, 0);
      expect(placement.transform.opacity, 0.7);
      expect(placement.transform.flipX, isTrue);
    });
  });

  group('apply', () {
    final aspects = {
      'main': _wide,
      'pip': _wide,
      'b': _tall,
      'c': 1.0,
      'title': 1.0,
    };

    test(
      'side by side puts the lowest layer left and the upper layer right',
      () {
        final timeline = fixture(overlays: [clip('pip', 'overlay', start: 1)]);
        final result = LayoutTemplates.apply(
          timeline,
          clipIds: const ['pip', 'main'],
          template: LayoutTemplates.sideBySide,
          canvasAspect: _wide,
          sourceAspects: aspects,
        );
        expect(result.error, isNull);
        final next = result.timeline!;
        final main = clipIn(next, 'main');
        final pip = clipIn(next, 'pip');
        final mainRect = LayoutTemplates.renderedRect(
          transform: main.transform,
          crop: main.crop,
          fitMode: main.fitMode,
          canvasAspect: _wide,
          sourceAspect: _wide,
          isBase: true,
        );
        final pipRect = LayoutTemplates.renderedRect(
          transform: pip.transform,
          crop: pip.crop,
          fitMode: pip.fitMode,
          canvasAspect: _wide,
          sourceAspect: _wide,
          isBase: false,
        );
        expect(mainRect.center.dx, closeTo(0.25, 0.01));
        expect(pipRect.center.dx, closeTo(0.75, 0.01));
        // A little bleed hides rounding seams between touching cells.
        expect(mainRect.right, greaterThanOrEqualTo(0.5));
        expect(pipRect.left, lessThanOrEqualTo(0.5));
      },
    );

    test('slot order runs from the bottom of the stack up', () {
      final timeline = fixture(
        overlays: [clip('b', 'overlay')],
        upper: [clip('c', 'upper')],
      );
      expect(
        LayoutTemplates.slotOrder(timeline, const [
          'c',
          'main',
          'b',
        ]).map((clip) => clip.id),
        ['main', 'b', 'c'],
      );
    });

    test('reverse order swaps the slots', () {
      final timeline = fixture(overlays: [clip('pip', 'overlay')]);
      final result = LayoutTemplates.apply(
        timeline,
        clipIds: const ['main', 'pip'],
        template: LayoutTemplates.sideBySide,
        canvasAspect: _wide,
        sourceAspects: aspects,
        reverseOrder: true,
      );
      final main = clipIn(result.timeline!, 'main');
      expect(main.transform.offsetX, greaterThan(0));
    });

    test('drops transform keyframes but keeps the others', () {
      final timeline = fixture(
        overlays: [
          clip(
            'pip',
            'overlay',
            keyframes: [
              TimelineKeyframe(
                property: TimelineKeyframeProperty.scale,
                time: Duration.zero,
                value: 2,
              ),
              TimelineKeyframe(
                property: TimelineKeyframeProperty.opacity,
                time: Duration.zero,
                value: 0.5,
              ),
              TimelineKeyframe(
                property: TimelineKeyframeProperty.volume,
                time: Duration.zero,
                value: 0.5,
              ),
            ],
          ),
        ],
      );
      final result = LayoutTemplates.apply(
        timeline,
        clipIds: const ['main', 'pip'],
        template: LayoutTemplates.pipBottomRight,
        canvasAspect: _wide,
        sourceAspects: aspects,
      );
      final pip = clipIn(result.timeline!, 'pip');
      expect(pip.keyframes.map((key) => key.property), [
        TimelineKeyframeProperty.opacity,
        TimelineKeyframeProperty.volume,
      ]);
    });

    test('refuses the wrong number of clips', () {
      final result = LayoutTemplates.apply(
        fixture(),
        clipIds: const ['main'],
        template: LayoutTemplates.sideBySide,
        canvasAspect: _wide,
        sourceAspects: aspects,
      );
      expect(result.timeline, isNull);
      expect(result.error, contains('needs 2 clips'));
    });

    test('refuses text and other non-visual clips', () {
      final result = LayoutTemplates.apply(
        fixture(),
        clipIds: const ['main', 'title'],
        template: LayoutTemplates.sideBySide,
        canvasAspect: _wide,
        sourceAspects: aspects,
      );
      expect(result.error, contains('video, photo'));
    });

    test('refuses clips on locked tracks', () {
      final result = LayoutTemplates.apply(
        fixture(overlays: [clip('pip', 'overlay')], lockOverlay: true),
        clipIds: const ['main', 'pip'],
        template: LayoutTemplates.sideBySide,
        canvasAspect: _wide,
        sourceAspects: aspects,
      );
      expect(result.error, contains('locked'));
    });

    test('refuses clips that never play at the same time', () {
      final result = LayoutTemplates.apply(
        fixture(overlays: [clip('pip', 'overlay', start: 5, end: 8)]),
        clipIds: const ['main', 'pip'],
        template: LayoutTemplates.sideBySide,
        canvasAspect: _wide,
        sourceAspects: aspects,
      );
      expect(result.error, contains('same time'));
    });

    test('refuses when a clip size is unknown', () {
      final result = LayoutTemplates.apply(
        fixture(overlays: [clip('pip', 'overlay')]),
        clipIds: const ['main', 'pip'],
        template: LayoutTemplates.sideBySide,
        canvasAspect: _wide,
        sourceAspects: const {'main': _wide},
      );
      expect(result.error, contains('size'));
    });

    test('three clips across three tracks fill three columns and undo as one '
        'step', () {
      final timeline = fixture(
        overlays: [clip('b', 'overlay')],
        upper: [clip('c', 'upper')],
      );
      final container = ProviderContainer(
        overrides: [currentUserProvider.overrideWithValue(null)],
      );
      addTearDown(container.dispose);
      final editor = container.read(editorProvider.notifier);
      editor.loadProject(
        videoPath: 'missing.mp4',
        projectId: 'layouts',
        projectName: 'Layouts',
        timeline: timeline,
      );
      final result = LayoutTemplates.apply(
        container.read(editorProvider).timeline,
        clipIds: const ['c', 'b', 'main'],
        template: LayoutTemplates.threeColumns,
        canvasAspect: _wide,
        sourceAspects: aspects,
      );
      expect(result.error, isNull);
      expect(result.clipCount, 3);
      editor.setTimeline(result.timeline!);
      final applied = container.read(editorProvider).timeline;
      expect(clipIn(applied, 'main').transform.offsetX, lessThan(0));
      expect(clipIn(applied, 'b').transform.offsetX.abs(), lessThan(1));
      expect(clipIn(applied, 'c').transform.offsetX, greaterThan(0));

      editor.undo();
      final restored = container.read(editorProvider).timeline;
      for (final id in ['main', 'b', 'c']) {
        expect(clipIn(restored, id).transform.isIdentity, isTrue);
        expect(clipIn(restored, id).crop.isIdentity, isTrue);
        expect(clipIn(restored, id).fitMode, ClipFitMode.cover);
      }
      expect(container.read(editorProvider).canUndo, isFalse);
    });
  });
}
