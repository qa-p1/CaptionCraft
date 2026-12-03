import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/user_facing_error.dart';
import '../models/timeline_models.dart';
import '../services/auto_reframe_planner.dart';
import 'resizable_editor_sheet.dart';

/// Runs subject tracking from the shown frame. [box] is in normalized source
/// coordinates. Returns clip-relative samples.
typedef AutoReframeTracker =
    Future<List<AutoReframeSample>> Function(
      Rect box,
      ValueChanged<double> onProgress,
    );

/// What the sheet asks the editor to do.
class AutoReframeResult {
  const AutoReframeResult({required this.target, required this.plan});

  /// The canvas shape the plan was made for.
  final CanvasAspectRatioPreset target;
  final AutoReframePlan plan;
}

/// Aspect ratio of a fixed canvas preset; null for [original].
double? autoReframeAspectOf(CanvasAspectRatioPreset preset) => switch (preset) {
  CanvasAspectRatioPreset.original => null,
  CanvasAspectRatioPreset.ratio16x9 => 16 / 9,
  CanvasAspectRatioPreset.ratio9x16 => 9 / 16,
  CanvasAspectRatioPreset.ratio1x1 => 1,
  CanvasAspectRatioPreset.ratio4x5 => 4 / 5,
};

String autoReframeLabelOf(CanvasAspectRatioPreset preset) => switch (preset) {
  CanvasAspectRatioPreset.original => 'Original',
  CanvasAspectRatioPreset.ratio16x9 => '16:9',
  CanvasAspectRatioPreset.ratio9x16 => '9:16',
  CanvasAspectRatioPreset.ratio1x1 => '1:1',
  CanvasAspectRatioPreset.ratio4x5 => '4:5',
};

const _targets = [
  CanvasAspectRatioPreset.ratio9x16,
  CanvasAspectRatioPreset.ratio4x5,
  CanvasAspectRatioPreset.ratio1x1,
  CanvasAspectRatioPreset.ratio16x9,
];

/// Reframes a clip for another canvas shape: the person outlines the subject
/// on a frame, and the clip is scaled to fill and panned to keep it centred,
/// optionally following it with tracking. Pops an [AutoReframeResult].
class AutoReframeSheet extends StatefulWidget {
  const AutoReframeSheet({
    super.key,
    required this.clip,
    required this.sourceAspect,
    required this.currentCanvas,
    required this.frame,
    this.track,
    this.frameTimeLabel,
  });

  final TimelineClip clip;
  final double sourceAspect;
  final CanvasAspectRatioPreset currentCanvas;

  /// The frame the subject is outlined on. Null shows a plain surface.
  final Future<ImageProvider?> frame;

  /// Null when the clip cannot be tracked, such as a photo.
  final AutoReframeTracker? track;

  /// Where the frame was taken, e.g. "0:03.2 into the clip".
  final String? frameTimeLabel;

  /// The preset to suggest first: the current canvas when it differs from
  /// the source, otherwise the usual opposite orientation.
  static CanvasAspectRatioPreset suggestedTarget({
    required double sourceAspect,
    required CanvasAspectRatioPreset currentCanvas,
  }) {
    final current = autoReframeAspectOf(currentCanvas);
    if (current != null &&
        AutoReframePlanner.axisFor(
              sourceAspect: sourceAspect,
              canvasAspect: current,
            ) !=
            AutoReframeAxis.none) {
      return currentCanvas;
    }
    return sourceAspect >= 1
        ? CanvasAspectRatioPreset.ratio9x16
        : CanvasAspectRatioPreset.ratio16x9;
  }

  @override
  State<AutoReframeSheet> createState() => _AutoReframeSheetState();
}

class _AutoReframeSheetState extends State<AutoReframeSheet> {
  late CanvasAspectRatioPreset _target = AutoReframeSheet.suggestedTarget(
    sourceAspect: widget.sourceAspect,
    currentCanvas: widget.currentCanvas,
  );
  Rect _box = Rect.fromCenter(
    center: const Offset(0.5, 0.48),
    width: 0.28,
    height: 0.56,
  );
  late bool _follow = widget.track != null;
  bool _busy = false;
  double _progress = 0;
  String? _error;

  double get _targetAspect => autoReframeAspectOf(_target)!;

  AutoReframeAxis get _axis => AutoReframePlanner.axisFor(
    sourceAspect: widget.sourceAspect,
    canvasAspect: _targetAspect,
  );

  Future<void> _apply() async {
    final flipX = widget.clip.transform.flipX;
    final flipY = widget.clip.transform.flipY;
    final track = widget.track;
    if (!_follow || track == null) {
      Navigator.of(context).pop(
        AutoReframeResult(
          target: _target,
          plan: AutoReframePlanner.still(
            sourceAspect: widget.sourceAspect,
            canvasAspect: _targetAspect,
            centerX: _box.center.dx,
            centerY: _box.center.dy,
            flipX: flipX,
            flipY: flipY,
          ),
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _progress = 0;
      _error = null;
    });
    try {
      final samples = await track(_box, (value) {
        if (mounted) setState(() => _progress = value.clamp(0.0, 1.0));
      });
      if (!mounted) return;
      final plan = AutoReframePlanner.plan(
        sourceAspect: widget.sourceAspect,
        canvasAspect: _targetAspect,
        clipDuration: widget.clip.duration,
        samples: samples,
        flipX: flipX,
        flipY: flipY,
      );
      Navigator.of(context).pop(AutoReframeResult(target: _target, plan: plan));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = userFacingError(
          error,
          fallback: 'The subject could not be followed.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final axis = _axis;
    final changesCanvas = widget.currentCanvas != _target;
    final sheet = ResizableEditorSheet(
      title: 'Auto reframe',
      subtitle: widget.clip.label,
      icon: Icons.center_focus_strong_rounded,
      initialHeightFactor: 0.8,
      minHeightFactor: 0.5,
      maxHeightFactor: 0.94,
      onClose: _busy ? null : () => Navigator.of(context).pop(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Fill a new shape without losing your subject. Drag the box onto '
            'the person or thing that should stay in frame.',
            style: TextStyle(color: kTextSecondary, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 14),
          const _Label('New shape'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in _targets)
                ChoiceChip(
                  key: ValueKey('auto_reframe_target_${preset.name}'),
                  label: Text(autoReframeLabelOf(preset)),
                  selected: preset == _target,
                  showCheckmark: false,
                  onSelected: _busy
                      ? null
                      : (_) => setState(() => _target = preset),
                ),
            ],
          ),
          const SizedBox(height: 14),
          _FrameEditor(
            frame: widget.frame,
            sourceAspect: widget.sourceAspect,
            targetAspect: _targetAspect,
            box: _box,
            enabled: !_busy,
            onBoxChanged: (box) => setState(() => _box = box),
          ),
          if (widget.frameTimeLabel != null) ...[
            const SizedBox(height: 6),
            Text(
              widget.frameTimeLabel!,
              style: const TextStyle(color: kTextTertiary, fontSize: 12),
            ),
          ],
          const SizedBox(height: 10),
          if (axis == AutoReframeAxis.none)
            const _Notice(
              key: ValueKey('auto_reframe_same_shape'),
              icon: Icons.info_outline_rounded,
              color: kInfo,
              text:
                  'This clip is already this shape, so there is nothing to '
                  'reframe. Pick another shape.',
            )
          else if (widget.track != null)
            SwitchListTile.adaptive(
              key: const ValueKey('auto_reframe_follow'),
              contentPadding: EdgeInsets.zero,
              value: _follow,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _follow = value),
              title: const Text(
                'Follow the subject',
                style: TextStyle(color: kTextPrimary, fontSize: 14),
              ),
              subtitle: Text(
                _follow
                    ? 'Tracks from this frame to the end of the clip and pans '
                          'smoothly with it.'
                    : 'Keeps this framing for the whole clip.',
                style: const TextStyle(color: kTextSecondary, fontSize: 12.5),
              ),
            ),
          if (changesCanvas && axis != AutoReframeAxis.none)
            _Notice(
              key: const ValueKey('auto_reframe_canvas_note'),
              icon: Icons.aspect_ratio_rounded,
              color: kTextSecondary,
              text:
                  'The project changes to ${autoReframeLabelOf(_target)}. '
                  'Other clips fill the new shape from their centre.',
            ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            _Notice(
              key: const ValueKey('auto_reframe_error'),
              icon: Icons.error_outline_rounded,
              color: kError,
              text: '$_error Try a tighter box, or turn off Follow.',
            ),
          ],
          const SizedBox(height: 14),
          if (_busy) ...[
            LinearProgressIndicator(
              key: const ValueKey('auto_reframe_progress'),
              value: _progress > 0 ? _progress : null,
              minHeight: 4,
              borderRadius: BorderRadius.circular(2),
            ),
            const SizedBox(height: 8),
            Text(
              'Following the subject… ${(_progress * 100).round()}%',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: kTextSecondary,
                fontSize: 12.5,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ] else
            FilledButton.icon(
              key: const ValueKey('auto_reframe_apply'),
              onPressed: axis == AutoReframeAxis.none ? null : _apply,
              icon: const Icon(Icons.center_focus_strong_rounded, size: 18),
              label: Text(
                'Reframe to ${autoReframeLabelOf(_target)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          const SizedBox(height: 8),
          const Text(
            'Replaces this clip\'s crop, scale and position. Undo restores '
            'them.',
            textAlign: TextAlign.center,
            style: TextStyle(color: kTextTertiary, fontSize: 12),
          ),
        ],
      ),
    );
    // Tracking cannot be cancelled midway, so the sheet stays until it ends.
    return PopScope(canPop: !_busy, child: sheet);
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: const TextStyle(
        color: kTextPrimary,
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              color: color == kTextSecondary ? kTextSecondary : kTextPrimary,
              fontSize: 12.5,
              height: 1.35,
            ),
          ),
        ),
      ],
    ),
  );
}

/// The frame with the subject box and the window the new shape keeps.
class _FrameEditor extends StatelessWidget {
  const _FrameEditor({
    required this.frame,
    required this.sourceAspect,
    required this.targetAspect,
    required this.box,
    required this.enabled,
    required this.onBoxChanged,
  });

  final Future<ImageProvider?> frame;
  final double sourceAspect;
  final double targetAspect;
  final Rect box;
  final bool enabled;
  final ValueChanged<Rect> onBoxChanged;

  static const _minimumSize = 0.06;

  /// The part of the source the new shape keeps, centred on the box where
  /// the frame allows.
  Rect _window() {
    final axis = AutoReframePlanner.axisFor(
      sourceAspect: sourceAspect,
      canvasAspect: targetAspect,
    );
    final fraction =
        1 /
        AutoReframePlanner.fillScale(
          sourceAspect: sourceAspect,
          canvasAspect: targetAspect,
        );
    double place(double center, double size) =>
        center.clamp(size / 2, 1 - size / 2).toDouble();
    return switch (axis) {
      AutoReframeAxis.horizontal => Rect.fromCenter(
        center: Offset(place(box.center.dx, fraction), 0.5),
        width: fraction,
        height: 1,
      ),
      AutoReframeAxis.vertical => Rect.fromCenter(
        center: Offset(0.5, place(box.center.dy, fraction)),
        width: 1,
        height: fraction,
      ),
      AutoReframeAxis.none => const Rect.fromLTWH(0, 0, 1, 1),
    };
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxHeight = MediaQuery.sizeOf(context).height * 0.36;
        var width = constraints.maxWidth;
        var height = width / sourceAspect;
        if (height > maxHeight) {
          height = maxHeight;
          width = height * sourceAspect;
        }
        final size = Size(width, height);
        Rect toPixels(Rect value) => Rect.fromLTRB(
          value.left * size.width,
          value.top * size.height,
          value.right * size.width,
          value.bottom * size.height,
        );
        final boxPixels = toPixels(box);

        void move(DragUpdateDetails details) {
          final dx = details.delta.dx / size.width;
          final dy = details.delta.dy / size.height;
          final left = (box.left + dx).clamp(0.0, 1 - box.width).toDouble();
          final top = (box.top + dy).clamp(0.0, 1 - box.height).toDouble();
          onBoxChanged(Rect.fromLTWH(left, top, box.width, box.height));
        }

        void resize(DragUpdateDetails details) {
          final right = (box.right + details.delta.dx / size.width)
              .clamp(box.left + _minimumSize, 1.0)
              .toDouble();
          final bottom = (box.bottom + details.delta.dy / size.height)
              .clamp(box.top + _minimumSize, 1.0)
              .toDouble();
          onBoxChanged(Rect.fromLTRB(box.left, box.top, right, bottom));
        }

        return Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox.fromSize(
              size: size,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: FutureBuilder<ImageProvider?>(
                      future: frame,
                      builder: (context, snapshot) {
                        final image = snapshot.data;
                        if (image != null) {
                          return Image(
                            image: image,
                            fit: BoxFit.fill,
                            gaplessPlayback: true,
                          );
                        }
                        final loading =
                            snapshot.connectionState != ConnectionState.done;
                        return ColoredBox(
                          color: kSurfaceHigh,
                          child: Center(
                            child: loading
                                ? const SizedBox.square(
                                    dimension: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text(
                                    'Frame preview unavailable',
                                    style: TextStyle(
                                      color: kTextSecondary,
                                      fontSize: 12.5,
                                    ),
                                  ),
                          ),
                        );
                      },
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _WindowPainter(window: toPixels(_window())),
                      ),
                    ),
                  ),
                  Positioned.fromRect(
                    rect: boxPixels,
                    child: Semantics(
                      label: 'Subject box. Drag to move.',
                      child: GestureDetector(
                        key: const ValueKey('auto_reframe_box'),
                        behavior: HitTestBehavior.opaque,
                        onPanUpdate: enabled ? move : null,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(color: kAccent, width: 2),
                            borderRadius: BorderRadius.circular(6),
                            color: kAccent.withValues(alpha: 0.08),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: boxPixels.right - 28,
                    top: boxPixels.bottom - 28,
                    width: 32,
                    height: 32,
                    child: Semantics(
                      label: 'Resize subject box',
                      child: GestureDetector(
                        key: const ValueKey('auto_reframe_box_resize'),
                        behavior: HitTestBehavior.opaque,
                        onPanUpdate: enabled ? resize : null,
                        child: Center(
                          child: Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              color: kAccent,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Dims everything outside the kept window and outlines it.
class _WindowPainter extends CustomPainter {
  _WindowPainter({required this.window});

  final Rect window;

  @override
  void paint(Canvas canvas, Size size) {
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(window);
    canvas.drawPath(outside, Paint()..color = const Color(0x99000000));
    canvas.drawRect(
      window.deflate(0.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white.withValues(alpha: 0.85),
    );
  }

  @override
  bool shouldRepaint(_WindowPainter oldDelegate) =>
      oldDelegate.window != window;
}
