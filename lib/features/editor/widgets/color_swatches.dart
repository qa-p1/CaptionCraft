import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';

import '../../../core/theme/app_theme.dart';

/// Common colours one tap away, plus a full picker.
class ColorSwatches extends StatelessWidget {
  const ColorSwatches({
    super.key,
    required this.keyPrefix,
    required this.selected,
    required this.colors,
    required this.onPick,
    required this.onCustom,
  });

  final String keyPrefix;
  final Color selected;
  final List<Color> colors;
  final ValueChanged<Color> onPick;
  final VoidCallback onCustom;

  @override
  Widget build(BuildContext context) {
    final isCustom = !colors.any(
      (color) => color.toARGB32() == selected.toARGB32(),
    );
    Widget swatch({
      required Key key,
      required String label,
      required bool active,
      required VoidCallback onTap,
      required Widget child,
    }) {
      return Tooltip(
        message: label,
        child: Semantics(
          button: true,
          selected: active,
          label: label,
          child: InkResponse(
            key: key,
            onTap: onTap,
            radius: 24,
            child: Container(
              width: 38,
              height: 38,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: active ? kAccent : Colors.transparent,
                  width: 2,
                ),
              ),
              child: child,
            ),
          ),
        ),
      );
    }

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final color in colors)
          swatch(
            key: ValueKey('${keyPrefix}_${color.toARGB32().toRadixString(16)}'),
            label: '#${color.toARGB32().toRadixString(16).substring(2)}',
            active: color.toARGB32() == selected.toARGB32(),
            onTap: () => onPick(color),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white24),
              ),
            ),
          ),
        swatch(
          key: ValueKey('${keyPrefix}_custom'),
          label: 'Custom colour',
          active: isCustom,
          onTap: onCustom,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isCustom ? selected : null,
              gradient: isCustom
                  ? null
                  : const SweepGradient(
                      colors: [
                        Color(0xFFFF4D4D),
                        Color(0xFFFFE14D),
                        Color(0xFF4DFF88),
                        Color(0xFF4DB8FF),
                        Color(0xFFB84DFF),
                        Color(0xFFFF4D4D),
                      ],
                    ),
              border: Border.all(color: Colors.white24),
            ),
            child: isCustom
                ? null
                : const Icon(Icons.add_rounded, size: 16, color: Colors.white),
          ),
        ),
      ],
    );
  }
}

/// Shows a full colour picker and returns the chosen colour, or null when
/// the dialog is dismissed.
Future<Color?> showColourPickerDialog(
  BuildContext context, {
  required String title,
  required Color initial,
}) {
  var picked = initial;
  return showDialog<Color>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: kSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(title, style: const TextStyle(color: kTextPrimary)),
      content: SingleChildScrollView(
        child: ColorPicker(
          pickerColor: initial,
          onColorChanged: (color) => picked = color,
          enableAlpha: false,
          labelTypes: const [],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, picked),
          child: const Text('Apply'),
        ),
      ],
    ),
  );
}
