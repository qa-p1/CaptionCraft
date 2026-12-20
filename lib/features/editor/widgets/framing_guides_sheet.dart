import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import 'framing_guides_overlay.dart';
import 'resizable_editor_sheet.dart';

/// Turns the preview's framing guides on and off. Changes apply live.
class FramingGuidesSheet extends StatefulWidget {
  const FramingGuidesSheet({
    super.key,
    required this.initial,
    required this.canvasAspect,
    required this.onChanged,
  });

  final FramingGuides initial;

  /// Width / height of the project canvas, for the miniatures.
  final double canvasAspect;
  final ValueChanged<FramingGuides> onChanged;

  @override
  State<FramingGuidesSheet> createState() => _FramingGuidesSheetState();
}

class _FramingGuidesSheetState extends State<FramingGuidesSheet> {
  late FramingGuides _guides = widget.initial;

  void _set(FramingGuides next) {
    setState(() => _guides = next);
    widget.onChanged(next);
  }

  FramingGuides _copy({
    bool? grid,
    int? gridDivisions,
    bool? safeAreas,
    bool? centerCross,
    bool? socialSafeZone,
  }) => FramingGuides(
    grid: grid ?? _guides.grid,
    gridDivisions: gridDivisions ?? _guides.gridDivisions,
    safeAreas: safeAreas ?? _guides.safeAreas,
    centerCross: centerCross ?? _guides.centerCross,
    socialSafeZone: socialSafeZone ?? _guides.socialSafeZone,
  );

  @override
  Widget build(BuildContext context) {
    final portrait = widget.canvasAspect <= 0.7;
    return ResizableEditorSheet(
      title: 'Guides',
      subtitle: 'Shown in the preview, never exported',
      icon: Icons.grid_on_rounded,
      initialHeightFactor: 0.56,
      minHeightFactor: 0.36,
      maxHeightFactor: 0.9,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _GuideRow(
            key: const ValueKey('guide_thirds'),
            title: 'Rule of thirds',
            subtitle: _guides.grid && !_guides.ruleOfThirds
                ? 'A ${_guides.gridDivisions} × ${_guides.gridDivisions} '
                      'grid is on. Switch on for thirds.'
                : 'Place subjects where the lines cross',
            preview: const FramingGuides(grid: true, gridDivisions: 3),
            canvasAspect: widget.canvasAspect,
            value: _guides.ruleOfThirds,
            onChanged: (on) => _set(_copy(grid: on, gridDivisions: 3)),
          ),
          _GuideRow(
            key: const ValueKey('guide_center'),
            title: 'Centre cross',
            subtitle: 'Mark the middle of the frame',
            preview: const FramingGuides(centerCross: true),
            canvasAspect: widget.canvasAspect,
            value: _guides.centerCross,
            onChanged: (on) => _set(_copy(centerCross: on)),
          ),
          _GuideRow(
            key: const ValueKey('guide_safe'),
            title: 'Title and action safe',
            subtitle: 'Keep text inside 80% and action inside 90%',
            preview: const FramingGuides(safeAreas: true),
            canvasAspect: widget.canvasAspect,
            value: _guides.safeAreas,
            onChanged: (on) => _set(_copy(safeAreas: on)),
          ),
          _GuideRow(
            key: const ValueKey('guide_social'),
            title: 'Social safe zone',
            subtitle: portrait
                ? 'Shades where TikTok, Reels and Shorts put their buttons '
                      'and captions (approximate)'
                : 'Shows on 9:16 canvases: where TikTok, Reels and Shorts '
                      'put their UI (approximate)',
            preview: const FramingGuides(socialSafeZone: true),
            canvasAspect: 9 / 16,
            value: _guides.socialSafeZone,
            onChanged: (on) => _set(_copy(socialSafeZone: on)),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const ValueKey('guide_clear'),
            onPressed: _guides.any
                ? () => _set(
                    _copy(
                      grid: false,
                      safeAreas: false,
                      centerCross: false,
                      socialSafeZone: false,
                    ),
                  )
                : null,
            icon: const Icon(Icons.layers_clear_rounded, size: 18),
            label: const Text('Hide all guides'),
          ),
          const SizedBox(height: 6),
          const Text(
            'Press G to show or hide guides.',
            textAlign: TextAlign.center,
            style: TextStyle(color: kTextTertiary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _GuideRow extends StatelessWidget {
  const _GuideRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.preview,
    required this.canvasAspect,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final FramingGuides preview;
  final double canvasAspect;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final size = canvasAspect >= 1
        ? Size(44, 44 / canvasAspect)
        : Size(44 * canvasAspect, 44);
    return SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      value: value,
      onChanged: onChanged,
      secondary: SizedBox(
        width: 48,
        height: 48,
        child: Center(
          child: Container(
            width: size.width,
            height: size.height,
            decoration: BoxDecoration(
              color: kSurfaceSunken,
              borderRadius: BorderRadius.circular(3),
              border: Border.all(color: value ? kAccent : kBorderStrong),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: CustomPaint(painter: FramingGuidesPainter(preview)),
            ),
          ),
        ),
      ),
      title: Text(title),
      subtitle: Text(
        subtitle,
        style: const TextStyle(color: kTextSecondary, fontSize: 12),
      ),
    );
  }
}
