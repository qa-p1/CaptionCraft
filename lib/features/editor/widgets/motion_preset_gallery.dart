import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../models/clip_motion_presets.dart';
import '../models/timeline_models.dart';

class MotionPresetGallery extends StatefulWidget {
  const MotionPresetGallery({
    super.key,
    required this.onSelected,
    this.selected,
  });
  final ValueChanged<ClipMotionPreset> onSelected;

  /// The recipe the clip currently uses, shown as selected.
  final ClipMotionPreset? selected;

  @override
  State<MotionPresetGallery> createState() => _MotionPresetGalleryState();
}

class _MotionPresetGalleryState extends State<MotionPresetGallery>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  late final _samples = {
    for (final preset in ClipMotionPreset.values)
      preset: preset.apply(
        TimelineClip(
          trackId: 'sample',
          type: TimelineTrackType.image,
          label: 'Motion',
          startTime: Duration.zero,
          endTime: const Duration(seconds: 1),
        ),
      ),
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _clock.stop();
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const spacing = 8.0;
      final columns = constraints.maxWidth >= 560 ? 6 : 3;
      final width = ((constraints.maxWidth - spacing * (columns - 1)) / columns)
          .floorToDouble();
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final preset in ClipMotionPreset.values)
            SizedBox(width: width, child: _tile(preset)),
        ],
      );
    },
  );

  Widget _tile(ClipMotionPreset preset) {
    final isSelected = preset == widget.selected;
    return Semantics(
      button: true,
      selected: isSelected,
      label: 'Apply ${preset.label} motion',
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('motion_preset_${preset.name}'),
        onTap: () => widget.onSelected(preset),
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          height: 86,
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
              SizedBox(
                height: 44,
                child: Center(
                  // The sample frame moves the way the clip will.
                  child: AnimatedBuilder(
                    animation: _clock,
                    builder: (context, child) {
                      final progress = MediaQuery.disableAnimationsOf(context)
                          ? 0.5
                          : _clock.value;
                      final transform = _samples[preset]!.transformAt(
                        Duration(microseconds: (progress * 1000000).round()),
                      );
                      return Transform.translate(
                        offset: Offset(
                          transform.offsetX / 6,
                          transform.offsetY / 3,
                        ),
                        child: Transform.rotate(
                          angle: transform.rotation,
                          child: Transform.scale(
                            scale: transform.scale,
                            child: child,
                          ),
                        ),
                      );
                    },
                    child: Container(
                      width: 34,
                      height: 24,
                      decoration: BoxDecoration(
                        color: isSelected ? kAccent : kSurfaceHigh,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(
                          color: isSelected ? kAccent : kTextTertiary,
                        ),
                      ),
                      child: Icon(
                        Icons.landscape_rounded,
                        color: isSelected ? kOnAccent : kTextSecondary,
                        size: 16,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                preset.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  color: isSelected ? kTextPrimary : kTextSecondary,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
