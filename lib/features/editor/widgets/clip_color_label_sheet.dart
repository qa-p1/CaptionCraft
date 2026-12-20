import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../models/timeline_models.dart';
import 'resizable_editor_sheet.dart';

/// Picks a colour label for the selected clips. Pops with the label.
class ClipColorLabelSheet extends StatelessWidget {
  const ClipColorLabelSheet({
    super.key,
    required this.clipCount,
    required this.current,
  });

  final int clipCount;

  /// The label the selection shares, or null when it is mixed.
  final ClipColorLabel? current;

  @override
  Widget build(BuildContext context) {
    return ResizableEditorSheet(
      title: 'Colour label',
      subtitle: clipCount == 1 ? '1 clip' : '$clipCount clips',
      icon: Icons.label_outline_rounded,
      initialHeightFactor: 0.34,
      minHeightFactor: 0.26,
      maxHeightFactor: 0.6,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 14,
            alignment: WrapAlignment.center,
            children: [
              for (final label in ClipColorLabel.values)
                _Swatch(
                  key: ValueKey('color_label_${label.name}'),
                  label: label,
                  selected: label == current,
                  onTap: () => Navigator.of(context).pop(label),
                ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'Labels sort clips on the timeline. They never show in the video.',
            textAlign: TextAlign.center,
            style: TextStyle(color: kTextTertiary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final ClipColorLabel label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final none = label == ClipColorLabel.none;
    return Semantics(
      button: true,
      selected: selected,
      label: none ? 'No label' : '${label.displayName} label',
      child: Tooltip(
        message: none ? 'No label' : label.displayName,
        child: InkResponse(
          onTap: onTap,
          radius: 26,
          child: SizedBox(
            width: 52,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  width: 38,
                  height: 38,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? kAccent : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: none ? kSurfaceHigh : label.color,
                      border: none ? Border.all(color: kBorderStrong) : null,
                    ),
                    child: none
                        ? const Icon(
                            Icons.block_rounded,
                            size: 16,
                            color: kTextTertiary,
                          )
                        : selected
                        ? const Icon(
                            Icons.check_rounded,
                            size: 18,
                            color: Color(0xE6000000),
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  label.displayName,
                  style: TextStyle(
                    color: selected ? kTextPrimary : kTextSecondary,
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
