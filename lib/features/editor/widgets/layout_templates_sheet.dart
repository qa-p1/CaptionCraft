import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../services/layout_templates.dart';
import 'resizable_editor_sheet.dart';

/// Applies a layout. Returns null when it was applied, or why it was not.
typedef LayoutApplyCallback =
    String? Function(LayoutTemplate template, LayoutGap gap, bool reverseOrder);

/// Cell colours, slot by slot: the timeline's own track colours, so a cell
/// reads as "a clip" at a glance.
const _slotStrokes = [kTrackVideo, kTrackOverlay, kTrackText, kTrackAudio];

/// Picks a split-screen or picture-in-picture layout for the selected clips.
///
/// Pops with the applied [LayoutTemplate].
class LayoutTemplatesSheet extends StatefulWidget {
  const LayoutTemplatesSheet({
    super.key,
    required this.clipLabels,
    required this.canvasAspect,
    required this.onApply,
  });

  /// The selected clips' names in slot order (bottom of the stack first).
  final List<String> clipLabels;

  /// Width / height of the project canvas.
  final double canvasAspect;
  final LayoutApplyCallback onApply;

  @override
  State<LayoutTemplatesSheet> createState() => _LayoutTemplatesSheetState();
}

class _LayoutTemplatesSheetState extends State<LayoutTemplatesSheet> {
  LayoutTemplate? _template;
  LayoutGap _gap = LayoutGap.none;
  bool _reverse = false;
  String? _error;

  int get _count => widget.clipLabels.length;

  @override
  void initState() {
    super.initState();
    _template = LayoutTemplates.all
        .where((template) => template.slotCount == _count)
        .firstOrNull;
  }

  List<String> get _orderedLabels =>
      _reverse ? widget.clipLabels.reversed.toList() : widget.clipLabels;

  void _apply() {
    final template = _template;
    if (template == null) return;
    final error = widget.onApply(template, _gap, _reverse);
    if (!mounted) return;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(template);
  }

  @override
  Widget build(BuildContext context) {
    final template = _template;
    return ResizableEditorSheet(
      title: 'Layouts',
      subtitle: '$_count ${_count == 1 ? 'clip' : 'clips'} selected',
      icon: Icons.dashboard_outlined,
      initialHeightFactor: 0.78,
      minHeightFactor: 0.45,
      maxHeightFactor: 0.94,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (template == null)
            _Notice(
              'Layouts take 2, 3 or 4 clips that play at the same time. '
              '$_count ${_count == 1 ? 'is' : 'are'} selected.',
              key: const ValueKey('layout_no_template'),
            )
          else
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: AspectRatio(
                  aspectRatio: widget.canvasAspect,
                  child: _LayoutPreview(
                    key: const ValueKey('layout_preview'),
                    template: template,
                    gap: _gap,
                    canvasAspect: widget.canvasAspect,
                    labels: _orderedLabels,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 18),
          const _SectionLabel('Layout'),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 12,
            children: [
              for (final candidate in LayoutTemplates.all)
                LayoutTemplateTile(
                  key: ValueKey('layout_template_${candidate.kind.name}'),
                  template: candidate,
                  canvasAspect: widget.canvasAspect,
                  enabled: candidate.slotCount == _count,
                  selected: candidate == template,
                  onTap: () => setState(() {
                    _template = candidate;
                    _error = null;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              const _SectionLabel('Border'),
              const SizedBox(width: 12),
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final gap in LayoutGap.values)
                      ChoiceChip(
                        key: ValueKey('layout_gap_${gap.name}'),
                        label: Text(gap.label),
                        selected: _gap == gap,
                        onSelected: (_) => setState(() {
                          _gap = gap;
                          _error = null;
                        }),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('layout_swap'),
              onPressed: _count < 2
                  ? null
                  : () => setState(() {
                      _reverse = !_reverse;
                      _error = null;
                    }),
              icon: const Icon(Icons.swap_horiz_rounded, size: 18),
              label: const Text('Swap clip order'),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 4),
              child: _Notice(
                _error!,
                key: const ValueKey('layout_error'),
                error: true,
              ),
            ),
          const SizedBox(height: 10),
          FilledButton.icon(
            key: const ValueKey('layout_apply'),
            onPressed: template == null ? null : _apply,
            icon: const Icon(Icons.dashboard_customize_outlined, size: 18),
            label: Text(
              template == null ? 'Apply layout' : 'Apply ${template.label}',
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Each clip is cropped to fill its cell. Undo puts them back.',
            textAlign: TextAlign.center,
            style: TextStyle(color: kTextTertiary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// One template, drawn as its cells on a miniature of the canvas.
class LayoutTemplateTile extends StatelessWidget {
  const LayoutTemplateTile({
    super.key,
    required this.template,
    required this.canvasAspect,
    required this.enabled,
    required this.selected,
    required this.onTap,
  });

  final LayoutTemplate template;
  final double canvasAspect;
  final bool enabled;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Tall canvases get tall tiles; the label row keeps one height.
    final miniature = canvasAspect >= 1
        ? Size(64, 64 / canvasAspect)
        : Size(40 * canvasAspect / (9 / 16), 40 / (9 / 16));
    return Tooltip(
      message: enabled
          ? template.label
          : '${template.label} needs ${template.slotCount} clips',
      child: Semantics(
        button: true,
        enabled: enabled,
        selected: selected,
        label: template.label,
        child: Opacity(
          opacity: enabled ? 1 : 0.38,
          child: InkWell(
            onTap: enabled ? onTap : null,
            borderRadius: BorderRadius.circular(kRadiusMedium),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 88,
              padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
              decoration: BoxDecoration(
                color: selected ? kAccentContainer : kSurfaceElevated,
                borderRadius: BorderRadius.circular(kRadiusMedium),
                border: Border.all(
                  color: selected ? kAccent : kBorder,
                  width: selected ? 1.6 : 1,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 72,
                    child: Center(
                      child: SizedBox.fromSize(
                        size: miniature,
                        child: CustomPaint(
                          painter: LayoutCellsPainter(
                            cells: template.cells(canvasAspect: canvasAspect),
                            highlight: selected,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    template.label,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected ? kOnAccentContainer : kTextSecondary,
                      fontSize: 11,
                      height: 1.2,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints canvas-normalised cells over a canvas-shaped background.
class LayoutCellsPainter extends CustomPainter {
  const LayoutCellsPainter({required this.cells, this.highlight = false});

  final List<Rect> cells;
  final bool highlight;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(3),
    );
    canvas.drawRRect(frame, Paint()..color = kSurfaceSunken);
    canvas.save();
    canvas.clipRRect(frame);
    for (final (slot, cell) in cells.indexed) {
      final stroke = _slotStrokes[slot % _slotStrokes.length];
      final rect = Rect.fromLTWH(
        cell.left * size.width,
        cell.top * size.height,
        cell.width * size.width,
        cell.height * size.height,
      ).deflate(0.8);
      final rounded = RRect.fromRectAndRadius(rect, const Radius.circular(2));
      canvas.drawRRect(
        rounded,
        Paint()..color = stroke.withValues(alpha: highlight ? 0.42 : 0.3),
      );
      canvas.drawRRect(
        rounded,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = stroke.withValues(alpha: 0.9),
      );
    }
    canvas.restore();
    canvas.drawRRect(
      frame,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = highlight ? kAccent : kBorderStrong,
    );
  }

  @override
  bool shouldRepaint(covariant LayoutCellsPainter oldDelegate) =>
      oldDelegate.highlight != highlight || oldDelegate.cells != cells;
}

/// The selected layout at size, with each cell named after its clip.
class _LayoutPreview extends StatelessWidget {
  const _LayoutPreview({
    super.key,
    required this.template,
    required this.gap,
    required this.canvasAspect,
    required this.labels,
  });

  final LayoutTemplate template;
  final LayoutGap gap;
  final double canvasAspect;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final cells = template.cells(canvasAspect: canvasAspect, gap: gap);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: LayoutCellsPainter(cells: cells, highlight: true),
              ),
            ),
            for (final (slot, cell) in cells.indexed)
              if (slot < labels.length)
                Positioned(
                  left: cell.left * size.width,
                  top: cell.top * size.height,
                  width: cell.width * size.width,
                  height: cell.height * size.height,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Text(
                        labels[slot],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: kTextPrimary,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          shadows: [
                            Shadow(color: Color(0xAA000000), blurRadius: 4),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
          ],
        );
      },
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      color: kTextSecondary,
      fontSize: 12,
      fontWeight: FontWeight.w700,
    ),
  );
}

class _Notice extends StatelessWidget {
  const _Notice(this.text, {super.key, this.error = false});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: BoxDecoration(
      color: (error ? kError : kInfo).withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(kRadiusSmall),
      border: Border.all(
        color: (error ? kError : kInfo).withValues(alpha: 0.4),
      ),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: error ? kError : kTextSecondary,
        fontSize: 13,
        height: 1.35,
      ),
    ),
  );
}
