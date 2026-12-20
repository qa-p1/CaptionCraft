import 'dart:math' as math;
import 'dart:ui';

import '../models/timeline_models.dart';

/// Space between and around the cells of a layout, in pixels of a canvas
/// whose short edge is 1080 px (so it scales with the export size).
enum LayoutGap {
  none(0, 'None'),
  thin(8, 'Thin'),
  wide(16, 'Wide');

  const LayoutGap(this.pixels, this.label);

  final double pixels;
  final String label;
}

/// How a layout arranges its cells.
enum LayoutTemplateKind {
  sideBySide,
  topAndBottom,
  threeColumns,
  threeRows,
  grid2x2,
  bigPlusTwo,
  pipTopLeft,
  pipTopRight,
  pipBottomLeft,
  pipBottomRight,
}

/// One split-screen or picture-in-picture arrangement.
class LayoutTemplate {
  const LayoutTemplate._(this.kind, this.label, this.slotCount);

  final LayoutTemplateKind kind;
  final String label;
  final int slotCount;

  bool get isPictureInPicture => switch (kind) {
    LayoutTemplateKind.pipTopLeft ||
    LayoutTemplateKind.pipTopRight ||
    LayoutTemplateKind.pipBottomLeft ||
    LayoutTemplateKind.pipBottomRight => true,
    _ => false,
  };

  /// The cells, in slot order, as canvas-normalised rectangles (0..1 on both
  /// axes). Slot 0 receives the lowest clip in paint order.
  List<Rect> cells({
    required double canvasAspect,
    LayoutGap gap = LayoutGap.none,
  }) {
    final aspect = _safeAspect(canvasAspect);
    // A virtual canvas whose short edge is 1080 px.
    final width = aspect >= 1 ? 1080 * aspect : 1080.0;
    final height = aspect >= 1 ? 1080.0 : 1080 / aspect;
    final g = gap.pixels;

    List<Rect> grid(int columns, int rows) {
      final cellWidth = (width - g * (columns + 1)) / columns;
      final cellHeight = (height - g * (rows + 1)) / rows;
      return [
        for (var row = 0; row < rows; row++)
          for (var column = 0; column < columns; column++)
            Rect.fromLTWH(
              g + column * (cellWidth + g),
              g + row * (cellHeight + g),
              cellWidth,
              cellHeight,
            ),
      ];
    }

    List<Rect> bigPlusTwo() {
      if (aspect >= 1) {
        final innerWidth = width - g * 3;
        final bigWidth = innerWidth * 2 / 3;
        final smallWidth = innerWidth - bigWidth;
        final smallHeight = (height - g * 3) / 2;
        final x = g * 2 + bigWidth;
        return [
          Rect.fromLTWH(g, g, bigWidth, height - g * 2),
          Rect.fromLTWH(x, g, smallWidth, smallHeight),
          Rect.fromLTWH(x, g * 2 + smallHeight, smallWidth, smallHeight),
        ];
      }
      final innerHeight = height - g * 3;
      final bigHeight = innerHeight * 2 / 3;
      final smallHeight = innerHeight - bigHeight;
      final smallWidth = (width - g * 3) / 2;
      final y = g * 2 + bigHeight;
      return [
        Rect.fromLTWH(g, g, width - g * 2, bigHeight),
        Rect.fromLTWH(g, y, smallWidth, smallHeight),
        Rect.fromLTWH(g * 2 + smallWidth, y, smallWidth, smallHeight),
      ];
    }

    List<Rect> pictureInPicture({required bool right, required bool bottom}) {
      // The inset keeps the canvas shape at a third of its size, a fixed
      // margin from the corner plus the chosen gap.
      final margin = 36 + g;
      final insetWidth = width / 3;
      final insetHeight = height / 3;
      return [
        Rect.fromLTWH(0, 0, width, height),
        Rect.fromLTWH(
          right ? width - margin - insetWidth : margin,
          bottom ? height - margin - insetHeight : margin,
          insetWidth,
          insetHeight,
        ),
      ];
    }

    final pixels = switch (kind) {
      LayoutTemplateKind.sideBySide => grid(2, 1),
      LayoutTemplateKind.topAndBottom => grid(1, 2),
      LayoutTemplateKind.threeColumns => grid(3, 1),
      LayoutTemplateKind.threeRows => grid(1, 3),
      LayoutTemplateKind.grid2x2 => grid(2, 2),
      LayoutTemplateKind.bigPlusTwo => bigPlusTwo(),
      LayoutTemplateKind.pipTopLeft => pictureInPicture(
        right: false,
        bottom: false,
      ),
      LayoutTemplateKind.pipTopRight => pictureInPicture(
        right: true,
        bottom: false,
      ),
      LayoutTemplateKind.pipBottomLeft => pictureInPicture(
        right: false,
        bottom: true,
      ),
      LayoutTemplateKind.pipBottomRight => pictureInPicture(
        right: true,
        bottom: true,
      ),
    };
    return [
      for (final cell in pixels)
        Rect.fromLTWH(
          cell.left / width,
          cell.top / height,
          cell.width / width,
          cell.height / height,
        ),
    ];
  }
}

/// The transform, crop and fit that put a clip exactly into a cell.
class LayoutPlacement {
  const LayoutPlacement({
    required this.transform,
    required this.crop,
    required this.fitMode,
  });

  final TimelineTransform transform;
  final ClipCropSettings crop;
  final ClipFitMode fitMode;
}

/// What applying a layout produced: a new timeline, or why it could not.
class LayoutApplyResult {
  const LayoutApplyResult._({this.timeline, this.error, this.clipCount = 0});

  const LayoutApplyResult.failure(String message) : this._(error: message);

  final EditorTimeline? timeline;
  final String? error;
  final int clipCount;
}

/// Split-screen and picture-in-picture layouts.
///
/// The geometry mirrors preview and export exactly: a visual clip is cropped
/// in source space, fitted into its fit box (the whole canvas on the Base
/// layer, a 36%-wide by 50%-high box on overlays), scaled about its centre and
/// moved by `offsetX * canvasWidth / 390` and `offsetY * canvasHeight / 360`.
/// A layout crops each source to its cell's shape (cover, centred), uses
/// [ClipFitMode.contain] so the fit keeps that shape, and scales the result to
/// the cell's size. It therefore fills its cell on any canvas and any source.
class LayoutTemplates {
  LayoutTemplates._();

  static const sideBySide = LayoutTemplate._(
    LayoutTemplateKind.sideBySide,
    'Side by side',
    2,
  );
  static const topAndBottom = LayoutTemplate._(
    LayoutTemplateKind.topAndBottom,
    'Top & bottom',
    2,
  );
  static const threeColumns = LayoutTemplate._(
    LayoutTemplateKind.threeColumns,
    'Three columns',
    3,
  );
  static const threeRows = LayoutTemplate._(
    LayoutTemplateKind.threeRows,
    'Three rows',
    3,
  );
  static const grid2x2 = LayoutTemplate._(
    LayoutTemplateKind.grid2x2,
    '2×2 grid',
    4,
  );
  static const bigPlusTwo = LayoutTemplate._(
    LayoutTemplateKind.bigPlusTwo,
    'Big + two',
    3,
  );
  static const pipTopLeft = LayoutTemplate._(
    LayoutTemplateKind.pipTopLeft,
    'PiP top left',
    2,
  );
  static const pipTopRight = LayoutTemplate._(
    LayoutTemplateKind.pipTopRight,
    'PiP top right',
    2,
  );
  static const pipBottomLeft = LayoutTemplate._(
    LayoutTemplateKind.pipBottomLeft,
    'PiP bottom left',
    2,
  );
  static const pipBottomRight = LayoutTemplate._(
    LayoutTemplateKind.pipBottomRight,
    'PiP bottom right',
    2,
  );

  static const all = [
    sideBySide,
    topAndBottom,
    threeColumns,
    threeRows,
    grid2x2,
    bigPlusTwo,
    pipTopLeft,
    pipTopRight,
    pipBottomLeft,
    pipBottomRight,
  ];

  /// Export's overlay fit box, as a fraction of the canvas.
  static const overlayBoxWidth = 0.36;
  static const overlayBoxHeight = 0.5;

  /// The transform scale range preview and export honour.
  static const minimumScale = 0.2;
  static const maximumScale = 4.0;

  /// Crop insets that keep the centre of a [sourceAspect] frame in the shape
  /// of [cellAspect] (both width / height in pixels).
  static ClipCropSettings coverCrop({
    required double sourceAspect,
    required double cellAspect,
  }) {
    final source = _safeAspect(sourceAspect);
    final cell = _safeAspect(cellAspect);
    if ((source / cell - 1).abs() < 1e-9) return const ClipCropSettings();
    if (source > cell) {
      final inset = (1 - cell / source) / 2;
      return ClipCropSettings(left: inset, right: inset);
    }
    final inset = (1 - source / cell) / 2;
    return ClipCropSettings(top: inset, bottom: inset);
  }

  /// The placement that makes a clip fill [cell] (canvas-normalised).
  ///
  /// [current] supplies the opacity and flips to keep. [bleed] grows the
  /// cell by that fraction of the canvas short edge on every side so touching
  /// cells overlap by a hair instead of leaving a rounding seam.
  static LayoutPlacement placementForCell({
    required Rect cell,
    required double canvasAspect,
    required double sourceAspect,
    required bool isBase,
    TimelineTransform current = const TimelineTransform(),
    double bleed = 0,
  }) {
    final aspect = _safeAspect(canvasAspect);
    final target = bleed > 0
        ? Rect.fromLTRB(
            cell.left - bleed * math.min(aspect, 1) / aspect,
            cell.top - bleed * math.min(aspect, 1),
            cell.right + bleed * math.min(aspect, 1) / aspect,
            cell.bottom + bleed * math.min(aspect, 1),
          )
        : cell;
    final cellAspect = target.width * aspect / target.height;
    final crop = coverCrop(sourceAspect: sourceAspect, cellAspect: cellAspect);
    final contained = _containedSize(
      croppedAspect: _croppedAspect(sourceAspect, crop),
      canvasAspect: aspect,
      isBase: isBase,
    );
    final scale = (target.width / contained.width)
        .clamp(minimumScale, maximumScale)
        .toDouble();
    return LayoutPlacement(
      transform: TimelineTransform(
        offsetX: (target.center.dx - 0.5) * kTimelineDesignWidth,
        offsetY: (target.center.dy - 0.5) * kTimelineDesignHeight,
        scale: scale,
        opacity: current.opacity,
        flipX: current.flipX,
        flipY: current.flipY,
      ),
      crop: crop,
      fitMode: ClipFitMode.contain,
    );
  }

  /// Where a clip with this placement lands on the canvas, canvas-normalised.
  /// Mirrors the export graph (crop, fit, scale, offset); rotation ignored.
  static Rect renderedRect({
    required TimelineTransform transform,
    required ClipCropSettings crop,
    required ClipFitMode fitMode,
    required double canvasAspect,
    required double sourceAspect,
    required bool isBase,
  }) {
    final aspect = _safeAspect(canvasAspect);
    final boxWidth = isBase ? 1.0 : overlayBoxWidth;
    final boxHeight = isBase ? 1.0 : overlayBoxHeight;
    final fitted = fitMode == ClipFitMode.contain
        ? _containedSize(
            croppedAspect: _croppedAspect(sourceAspect, crop),
            canvasAspect: aspect,
            isBase: isBase,
          )
        : Size(boxWidth, boxHeight);
    final scale = transform.scale.clamp(minimumScale, maximumScale);
    final width = fitted.width * scale;
    final height = fitted.height * scale;
    final centerX = 0.5 + transform.offsetX / kTimelineDesignWidth;
    final centerY = 0.5 + transform.offsetY / kTimelineDesignHeight;
    return Rect.fromCenter(
      center: Offset(centerX, centerY),
      width: width,
      height: height,
    );
  }

  /// Arranges [clipIds] with [template] as one edit.
  ///
  /// Clips take slots from the bottom of the stack up (the Base layer first),
  /// or the other way round with [reverseOrder]. [sourceAspects] maps clip id
  /// to the width / height of its media.
  static LayoutApplyResult apply(
    EditorTimeline timeline, {
    required List<String> clipIds,
    required LayoutTemplate template,
    required double canvasAspect,
    required Map<String, double> sourceAspects,
    LayoutGap gap = LayoutGap.none,
    bool reverseOrder = false,
  }) {
    final ids = clipIds.toSet();
    final found = <({TimelineTrack track, TimelineClip clip, int index})>[];
    for (final (index, track) in timeline.tracks.indexed) {
      for (final clip in track.clips) {
        if (ids.contains(clip.id)) {
          found.add((track: track, clip: clip, index: index));
        }
      }
    }
    if (found.length != template.slotCount) {
      final count = found.length;
      return LayoutApplyResult.failure(
        '${template.label} needs ${template.slotCount} clips. '
        '${count == 1 ? '1 clip is' : '$count clips are'} selected.',
      );
    }
    if (found.any((entry) => !entry.clip.type.isVisualMedia)) {
      return const LayoutApplyResult.failure(
        'Layouts arrange video, photo, GIF and sticker clips. '
        'Deselect text, audio and effect clips.',
      );
    }
    if (found.any((entry) => entry.track.isLocked)) {
      return const LayoutApplyResult.failure(
        'A selected clip is on a locked track. Unlock it first.',
      );
    }
    final overlapStart = found
        .map((entry) => entry.clip.startTime)
        .reduce((a, b) => a > b ? a : b);
    final overlapEnd = found
        .map((entry) => entry.clip.endTime)
        .reduce((a, b) => a < b ? a : b);
    if (overlapEnd <= overlapStart) {
      return const LayoutApplyResult.failure(
        'The selected clips never play at the same time. Stack them on '
        'separate tracks so they overlap.',
      );
    }
    for (final entry in found) {
      final aspect = sourceAspects[entry.clip.id];
      if (aspect == null || !aspect.isFinite || aspect <= 0) {
        return LayoutApplyResult.failure(
          'The size of "${entry.clip.label}" is unknown, so it cannot be '
          'fitted into a cell.',
        );
      }
    }

    found.sort(_bottomFirst);
    final ordered = reverseOrder ? found.reversed.toList() : found;
    final cells = template.cells(canvasAspect: canvasAspect, gap: gap);
    final placed = <String, TimelineClip>{};
    for (final (slot, entry) in ordered.indexed) {
      final clip = entry.clip;
      final isInset = template.isPictureInPicture && slot > 0;
      final placement = placementForCell(
        cell: cells[slot],
        canvasAspect: canvasAspect,
        sourceAspect: sourceAspects[clip.id]!,
        isBase: entry.track.section == TimelineTrackSection.baseVideo,
        current: clip.transform,
        bleed: gap == LayoutGap.none && !isInset ? 1 / 1080 : 0,
      );
      placed[clip.id] = clip.copyWith(
        transform: placement.transform,
        crop: placement.crop,
        fitMode: placement.fitMode,
        keyframes: [
          for (final keyframe in clip.keyframes)
            if (!_geometryKeyframes.contains(keyframe.property)) keyframe,
        ],
      );
    }
    final tracks = [
      for (final track in timeline.tracks)
        track.clips.any((clip) => placed.containsKey(clip.id))
            ? track.copyWith(
                clips: [
                  for (final clip in track.clips) placed[clip.id] ?? clip,
                ],
              )
            : track,
    ];
    return LayoutApplyResult._(
      timeline: timeline.copyWith(tracks: tracks),
      clipCount: placed.length,
    );
  }

  /// The clips among [clipIds], in the order they take layout slots: from
  /// the bottom of the stack up (the Base layer first).
  static List<TimelineClip> slotOrder(
    EditorTimeline timeline,
    Iterable<String> clipIds,
  ) {
    final ids = clipIds.toSet();
    final found = [
      for (final (index, track) in timeline.tracks.indexed)
        for (final clip in track.clips)
          if (ids.contains(clip.id)) (track: track, clip: clip, index: index),
    ]..sort(_bottomFirst);
    return [for (final entry in found) entry.clip];
  }

  /// The last track paints first, then lower layers, then earlier clips.
  static int _bottomFirst(
    ({TimelineTrack track, TimelineClip clip, int index}) a,
    ({TimelineTrack track, TimelineClip clip, int index}) b,
  ) {
    final track = b.index.compareTo(a.index);
    if (track != 0) return track;
    final layer = a.clip.layer.compareTo(b.clip.layer);
    if (layer != 0) return layer;
    return a.clip.startTime.compareTo(b.clip.startTime);
  }

  static const _geometryKeyframes = {
    TimelineKeyframeProperty.positionX,
    TimelineKeyframeProperty.positionY,
    TimelineKeyframeProperty.scale,
    TimelineKeyframeProperty.rotation,
  };

  static double _croppedAspect(double sourceAspect, ClipCropSettings crop) {
    return _safeAspect(sourceAspect) * crop.visibleWidth / crop.visibleHeight;
  }

  /// The contained size of a [croppedAspect] frame in its fit box, as a
  /// fraction of the canvas.
  static Size _containedSize({
    required double croppedAspect,
    required double canvasAspect,
    required bool isBase,
  }) {
    final boxWidth = isBase ? 1.0 : overlayBoxWidth;
    final boxHeight = isBase ? 1.0 : overlayBoxHeight;
    final boxAspect = canvasAspect * boxWidth / boxHeight;
    if (croppedAspect > boxAspect) {
      return Size(boxWidth, boxWidth * canvasAspect / croppedAspect);
    }
    return Size(boxHeight * croppedAspect / canvasAspect, boxHeight);
  }
}

double _safeAspect(double aspect) {
  if (!aspect.isFinite || aspect <= 0) return 16 / 9;
  return aspect.clamp(0.05, 20.0).toDouble();
}
