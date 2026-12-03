import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../models/timeline_models.dart';

/// The in/out animations a clip can use, in the order they are offered.
const clipAnimationChoices = <(TransitionType, String, IconData)>[
  (TransitionType.none, 'None', Icons.block_rounded),
  (TransitionType.fade, 'Fade', Icons.gradient_rounded),
  (TransitionType.slideLeft, 'Slide left', Icons.west_rounded),
  (TransitionType.slideRight, 'Slide right', Icons.east_rounded),
  (TransitionType.slideUp, 'Slide up', Icons.north_rounded),
  (TransitionType.slideDown, 'Slide down', Icons.south_rounded),
  (TransitionType.slideUpLeft, 'Up-left', Icons.north_west_rounded),
  (TransitionType.slideUpRight, 'Up-right', Icons.north_east_rounded),
  (TransitionType.zoom, 'Zoom in', Icons.zoom_in_rounded),
  (TransitionType.zoomOut, 'Zoom out', Icons.zoom_out_rounded),
  (TransitionType.pop, 'Pop', Icons.bubble_chart_rounded),
  (TransitionType.spin, 'Spin', Icons.rotate_right_rounded),
];

/// A heading with an optional value on the right, used above each control.
class ClipAnimationLabel extends StatelessWidget {
  const ClipAnimationLabel(this.text, {super.key, this.value});

  final String text;
  final String? value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: kTextPrimary,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (value != null)
          Text(
            value!,
            style: const TextStyle(
              color: kTextSecondary,
              fontSize: 13,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
      ],
    ),
  );
}

/// One horizontally scrolling row of animation tiles. The selected tile is
/// outlined in the accent colour and announced as selected.
class ClipAnimationStrip extends StatelessWidget {
  const ClipAnimationStrip({
    super.key,
    required this.keyPrefix,
    required this.selected,
    required this.onSelected,
  });

  final String keyPrefix;
  final TransitionType selected;
  final ValueChanged<TransitionType> onSelected;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 70,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: clipAnimationChoices.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (context, index) {
        final (type, label, icon) = clipAnimationChoices[index];
        final isSelected = type == selected;
        return Semantics(
          button: true,
          selected: isSelected,
          label: label,
          excludeSemantics: true,
          child: InkWell(
            key: ValueKey('${keyPrefix}_${type.name}'),
            onTap: () => onSelected(type),
            borderRadius: BorderRadius.circular(12),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 74,
              decoration: BoxDecoration(
                color: isSelected
                    ? kAccent.withValues(alpha: 0.16)
                    : kSurfaceElevated,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isSelected ? kAccent : kBorder,
                  width: isSelected ? 1.5 : 1,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 22,
                    color: isSelected ? kAccent : kTextSecondary,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isSelected ? kTextPrimary : kTextSecondary,
                      fontSize: 12,
                      fontWeight: isSelected
                          ? FontWeight.w600
                          : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// "0.35 s" style readout for an animation or fade length.
String formatAnimationLength(int milliseconds) {
  final seconds = milliseconds / 1000;
  return '${seconds.toStringAsFixed(seconds < 10 ? 2 : 1)} s';
}
