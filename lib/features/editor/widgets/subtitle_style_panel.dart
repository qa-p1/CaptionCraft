import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/caption_font_service.dart';
import '../models/timeline_models.dart';
import '../models/subtitle_style_model.dart';
import '../providers/editor_provider.dart';
import '../providers/subtitle_provider.dart';
import 'animated_subtitle_overlay.dart';

/// Style panel for customizing subtitle appearance.
class SubtitleStylePanel extends ConsumerWidget {
  const SubtitleStylePanel({super.key, this.entryIds});
  final Set<String>? entryIds;

  void _updateStyle(WidgetRef ref, SubtitleStyleModel style) {
    if (_targetTrackIsLocked(ref.read(editorProvider).timeline)) return;
    final notifier = ref.read(subtitleProvider.notifier);
    if (entryIds == null) {
      notifier.updateGlobalStyle(style);
    } else {
      notifier.updateEntriesStyle(entryIds!, style);
    }
  }

  void _updateStyleLive(WidgetRef ref, SubtitleStyleModel style) {
    if (_targetTrackIsLocked(ref.read(editorProvider).timeline)) return;
    final notifier = ref.read(subtitleProvider.notifier);
    if (entryIds == null) {
      notifier.updateGlobalStyleLive(style);
    } else {
      for (final id in entryIds!) {
        notifier.setEntryStyleOverrideLive(id, style);
      }
    }
  }

  bool _targetTrackIsLocked(EditorTimeline timeline) {
    if (entryIds == null) {
      return timeline.tracks.any(
        (track) => track.type == TimelineTrackType.subtitle && track.isLocked,
      );
    }
    if (entryIds!.isEmpty) return false;
    return timeline.tracks.any(
      (track) =>
          track.type == TimelineTrackType.subtitle &&
          track.isLocked &&
          track.clips.any((clip) => entryIds!.contains(clip.id)),
    );
  }

  // Available fonts
  static const _fonts = CaptionFontService.supportedFamilies;

  // Pre-built style presets
  static final _presets = <String, SubtitleStyleModel>{
    'Clean White': const SubtitleStyleModel(
      fontFamily: 'Inter',
      textColor: Colors.white,
      backgroundType: SubtitleBackground.outlineShadow,
    ),
    'Cinema Black': SubtitleStyleModel(
      fontFamily: 'Playfair Display',
      textColor: Colors.white,
      backgroundType: SubtitleBackground.semiTransparentBox,
      backgroundColor: Colors.black,
      backgroundOpacity: 0.7,
      isBold: true,
    ),
    'TikTok Bold': SubtitleStyleModel(
      fontFamily: 'Montserrat',
      textColor: Colors.yellow,
      backgroundType: SubtitleBackground.outlineShadow,
      isBold: true,
      isAllCaps: true,
    ),
    'Minimal Grey': SubtitleStyleModel(
      fontFamily: 'Roboto',
      textColor: const Color(0xFFBBBBBB),
      backgroundType: SubtitleBackground.none,
    ),
    'Neon Pop': SubtitleStyleModel(
      fontFamily: 'Space Mono',
      textColor: const Color(0xFF00BCD4),
      backgroundType: SubtitleBackground.semiTransparentBox,
      backgroundColor: const Color(0xFF1A1A2E),
      backgroundOpacity: 0.8,
    ),
    'News Ticker': SubtitleStyleModel(
      fontFamily: 'Roboto',
      textColor: Colors.white,
      backgroundType: SubtitleBackground.fullBar,
      backgroundColor: Colors.black,
    ),
    'Documentary': SubtitleStyleModel(
      fontFamily: 'Playfair Display',
      textColor: const Color(0xFFFFF8E1),
      backgroundType: SubtitleBackground.outlineShadow,
      isItalic: true,
    ),
    'Highlight Reel': SubtitleStyleModel(
      fontFamily: 'Poppins',
      textColor: Colors.black,
      backgroundType: SubtitleBackground.semiTransparentBox,
      backgroundColor: Colors.yellow,
      backgroundOpacity: 0.9,
      isBold: true,
    ),
  };

  static const _textSwatches = [
    Colors.white,
    Color(0xFFFFE14D),
    Color(0xFF7CFF6B),
    Color(0xFF4DE3FF),
    Color(0xFFFF6BCB),
    Color(0xFFFF7A45),
    Color(0xFF111111),
  ];

  static const _backgroundSwatches = [
    Colors.black,
    Colors.white,
    Color(0xFFFFE14D),
    Color(0xFFFF7A45),
    Color(0xFF2F6BFF),
    Color(0xFF8E44FF),
  ];

  static bool _matchesLook(SubtitleStyleModel a, SubtitleStyleModel b) =>
      a.fontFamily == b.fontFamily &&
      a.textColor.toARGB32() == b.textColor.toARGB32() &&
      a.backgroundType == b.backgroundType &&
      a.isBold == b.isBold &&
      a.isItalic == b.isItalic;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subtitleState = ref.watch(subtitleProvider);
    final editorState = ref.watch(editorProvider);
    final targetTrackIsLocked = _targetTrackIsLocked(editorState.timeline);
    final style =
        (entryIds == null
            ? null
            : subtitleState.entries
                  .where((e) => entryIds!.contains(e.id))
                  .firstOrNull
                  ?.styleOverride) ??
        subtitleState.globalStyle;

    final controls = ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Section: Animation Presets
        _sectionHeader('Animation'),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            // Even columns: two on phones, more on wide sheets.
            const gap = 8.0;
            final columns = (constraints.maxWidth / 150).floor().clamp(2, 5);
            final width =
                (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final preset in <SubtitleAnimationPreset?>[
                  null,
                  ...SubtitleAnimationPreset.values,
                ])
                  SizedBox(
                    width: width,
                    child: AnimationPresetCard(
                      key: ValueKey(
                        'caption_animation_${preset?.name ?? 'static'}',
                      ),
                      preset: preset,
                      isSelected: style.animationPreset == preset,
                      onTap: () => _updateStyle(
                        ref,
                        preset == null
                            ? style.copyWith(clearAnimationPreset: true)
                            : style.copyWith(animationPreset: preset),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 20),
        const Divider(color: kBorder),
        const SizedBox(height: 12),

        // Section: Style Presets
        _sectionHeader('Looks'),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 8.0;
            final columns = (constraints.maxWidth / 150).floor().clamp(2, 5);
            final width =
                (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final preset in _presets.entries)
                  SizedBox(
                    width: width,
                    child: _PresetChip(
                      key: ValueKey('caption_look_${preset.key}'),
                      name: preset.key,
                      style: preset.value,
                      isSelected: _matchesLook(style, preset.value),
                      onTap: () => _updateStyle(ref, preset.value),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 20),
        const Divider(color: kBorder),
        const SizedBox(height: 12),

        // Section: Font
        _sectionHeader('Font'),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: kSurfaceElevated,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: kBorder),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _fonts.contains(style.fontFamily)
                  ? style.fontFamily
                  : 'Inter',
              dropdownColor: kSurfaceElevated,
              isExpanded: true,
              items: _fonts
                  .map(
                    (f) => DropdownMenuItem(
                      value: f,
                      child: Text(
                        f,
                        style: TextStyle(
                          fontFamily: f,
                          color: kTextPrimary,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) {
                  _updateStyle(ref, style.copyWith(fontFamily: value));
                }
              },
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Font size slider
        _sectionHeader('Size'),
        const SizedBox(height: 4),
        Row(
          children: [
            Text(
              '${style.fontSize.round()}px',
              style: TextStyle(
                fontFamily: 'Space Mono',
                color: kTextSecondary,
                fontSize: 12,
              ),
            ),
            Expanded(
              child: Slider(
                value: style.fontSize,
                min: 1,
                max: 48,
                activeColor: kAccent,
                inactiveColor: kBorder,
                onChangeStart: (_) =>
                    ref.read(subtitleProvider.notifier).beginStyleGestureEdit(),
                onChanged: (value) =>
                    _updateStyleLive(ref, style.copyWith(fontSize: value)),
                onChangeEnd: (_) =>
                    ref.read(subtitleProvider.notifier).endStyleGestureEdit(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _sectionHeader('Max width'),
        Row(
          children: [
            SizedBox(
              width: 48,
              child: Text(
                '${(style.maxWidthFactor * 100).round()}%',
                style: TextStyle(
                  fontFamily: 'Space Mono',
                  color: kTextSecondary,
                  fontSize: 12,
                ),
              ),
            ),
            Expanded(
              child: Slider(
                value: style.maxWidthFactor.clamp(0.25, 1.0),
                min: 0.25,
                max: 1.0,
                activeColor: kAccent,
                inactiveColor: kBorder,
                onChangeStart: (_) =>
                    ref.read(subtitleProvider.notifier).beginStyleGestureEdit(),
                onChanged: (value) => _updateStyleLive(
                  ref,
                  style.copyWith(maxWidthFactor: value),
                ),
                onChangeEnd: (_) =>
                    ref.read(subtitleProvider.notifier).endStyleGestureEdit(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                'Drag the caption in the preview to move or resize it.',
                style: TextStyle(color: kTextSecondary, fontSize: 12.5),
              ),
            ),
            TextButton(
              onPressed: () {
                _updateStyle(
                  ref,
                  style.copyWith(
                    offsetX: 0,
                    offsetY: 0,
                    verticalOffset: 0,
                    maxWidthFactor: 0.85,
                  ),
                );
              },
              child: const Text('Reset'),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Text Color
        _sectionHeader('Text colour'),
        const SizedBox(height: 8),
        _ColorSwatches(
          keyPrefix: 'caption_text_color',
          selected: style.textColor,
          colors: _textSwatches,
          onPick: (color) =>
              _updateStyle(ref, style.copyWith(textColor: color)),
          onCustom: () => _showColorPicker(context, ref, style.textColor, true),
        ),
        const SizedBox(height: 16),

        // Background
        _sectionHeader('Background'),
        const SizedBox(height: 8),
        _backgroundSelector(ref, style),
        if (style.backgroundType != SubtitleBackground.none) ...[
          const SizedBox(height: 12),
          _sectionHeader('Background colour'),
          const SizedBox(height: 8),
          _ColorSwatches(
            keyPrefix: 'caption_background_color',
            selected: style.backgroundColor,
            colors: _backgroundSwatches,
            onPick: (color) =>
                _updateStyle(ref, style.copyWith(backgroundColor: color)),
            onCustom: () =>
                _showColorPicker(context, ref, style.backgroundColor, false),
          ),
          const SizedBox(height: 12),
          _sectionHeader('Opacity'),
          Slider(
            value: style.backgroundOpacity,
            min: 0,
            max: 1,
            activeColor: kAccent,
            inactiveColor: kBorder,
            onChangeStart: (_) =>
                ref.read(subtitleProvider.notifier).beginStyleGestureEdit(),
            onChanged: (value) =>
                _updateStyleLive(ref, style.copyWith(backgroundOpacity: value)),
            onChangeEnd: (_) =>
                ref.read(subtitleProvider.notifier).endStyleGestureEdit(),
          ),
        ],
        const SizedBox(height: 16),

        // Position
        _sectionHeader('Position'),
        const SizedBox(height: 8),
        _positionSelector(ref, style),
        const SizedBox(height: 10),
        _sectionHeader('Vertical nudge'),
        Row(
          children: [
            SizedBox(
              width: 48,
              child: Text(
                style.verticalOffset.toStringAsFixed(0),
                style: TextStyle(
                  fontFamily: 'Space Mono',
                  color: kTextSecondary,
                  fontSize: 12,
                ),
              ),
            ),
            Expanded(
              child: Slider(
                value: style.verticalOffset.clamp(-60.0, 60.0).toDouble(),
                min: -60,
                max: 60,
                activeColor: kAccent,
                inactiveColor: kBorder,
                onChangeStart: (_) =>
                    ref.read(subtitleProvider.notifier).beginStyleGestureEdit(),
                onChanged: (value) => _updateStyleLive(
                  ref,
                  style.copyWith(verticalOffset: value),
                ),
                onChangeEnd: (_) =>
                    ref.read(subtitleProvider.notifier).endStyleGestureEdit(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Text Alignment
        _sectionHeader('Alignment'),
        const SizedBox(height: 8),
        _alignmentSelector(ref, style),
        const SizedBox(height: 16),

        // Text Style toggles
        _sectionHeader('Text style'),
        const SizedBox(height: 8),
        Row(
          children: [
            _ToggleChip(
              label: 'B',
              isActive: style.isBold,
              fontWeight: FontWeight.bold,
              onTap: () {
                _updateStyle(ref, style.copyWith(isBold: !style.isBold));
              },
            ),
            const SizedBox(width: 8),
            _ToggleChip(
              label: 'I',
              isActive: style.isItalic,
              isItalic: true,
              onTap: () {
                _updateStyle(ref, style.copyWith(isItalic: !style.isItalic));
              },
            ),
            const SizedBox(width: 8),
            _ToggleChip(
              label: 'AA',
              isActive: style.isAllCaps,
              onTap: () {
                _updateStyle(ref, style.copyWith(isAllCaps: !style.isAllCaps));
              },
            ),
          ],
        ),
      ],
    );

    return Container(
      color: kSurface,
      child: Stack(
        children: [
          IgnorePointer(ignoring: targetTrackIsLocked, child: controls),
          if (targetTrackIsLocked)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Container(
                color: kSurfaceElevated,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: const Row(
                  children: [
                    Icon(Icons.lock_outline, color: kTextSecondary, size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'This caption track is locked. Unlock it to edit style.',
                        style: TextStyle(color: kTextSecondary, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String text) {
    return Text(
      text,
      style: TextStyle(
        color: kTextSecondary,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.5,
      ),
    );
  }

  Widget _backgroundSelector(WidgetRef ref, SubtitleStyleModel style) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: SubtitleBackground.values.map((bg) {
        final labels = {
          SubtitleBackground.none: 'None',
          SubtitleBackground.semiTransparentBox: 'Box',
          SubtitleBackground.fullBar: 'Bar',
          SubtitleBackground.outlineShadow: 'Shadow',
        };
        return _ToggleChip(
          label: labels[bg] ?? '',
          isActive: style.backgroundType == bg,
          onTap: () {
            _updateStyle(ref, style.copyWith(backgroundType: bg));
          },
        );
      }).toList(),
    );
  }

  Widget _positionSelector(WidgetRef ref, SubtitleStyleModel style) {
    return Row(
      children: SubtitlePosition.values.map((pos) {
        final labels = {
          SubtitlePosition.top: 'Top',
          SubtitlePosition.center: 'Center',
          SubtitlePosition.bottom: 'Bottom',
        };
        final icons = {
          SubtitlePosition.top: Icons.vertical_align_top_rounded,
          SubtitlePosition.center: Icons.vertical_align_center_rounded,
          SubtitlePosition.bottom: Icons.vertical_align_bottom_rounded,
        };
        return Padding(
          padding: const EdgeInsets.only(right: 8),
          child: _ToggleChip(
            label: labels[pos] ?? '',
            icon: icons[pos],
            isActive: style.position == pos,
            onTap: () {
              _updateStyle(ref, style.copyWith(position: pos));
            },
          ),
        );
      }).toList(),
    );
  }

  Widget _alignmentSelector(WidgetRef ref, SubtitleStyleModel style) {
    return Row(
      children: [
        _ToggleChip(
          icon: Icons.format_align_left_rounded,
          label: '',
          isActive: style.textAlignment == TextAlign.left,
          onTap: () {
            _updateStyle(ref, style.copyWith(textAlignment: TextAlign.left));
          },
        ),
        const SizedBox(width: 8),
        _ToggleChip(
          icon: Icons.format_align_center_rounded,
          label: '',
          isActive: style.textAlignment == TextAlign.center,
          onTap: () {
            _updateStyle(ref, style.copyWith(textAlignment: TextAlign.center));
          },
        ),
        const SizedBox(width: 8),
        _ToggleChip(
          icon: Icons.format_align_right_rounded,
          label: '',
          isActive: style.textAlignment == TextAlign.right,
          onTap: () {
            _updateStyle(ref, style.copyWith(textAlignment: TextAlign.right));
          },
        ),
      ],
    );
  }

  void _showColorPicker(
    BuildContext context,
    WidgetRef ref,
    Color currentColor,
    bool isTextColor,
  ) {
    Color pickedColor = currentColor;
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: kSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            isTextColor ? 'Text colour' : 'Background colour',
            style: TextStyle(color: kTextPrimary),
          ),
          content: SingleChildScrollView(
            child: ColorPicker(
              pickerColor: currentColor,
              onColorChanged: (color) => pickedColor = color,
              enableAlpha: false,
              labelTypes: const [],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                if (_targetTrackIsLocked(ref.read(editorProvider).timeline)) {
                  Navigator.pop(ctx);
                  return;
                }
                // Re-read the target style when applying. The panel can stay
                // open while another editor update arrives, and using the
                // global style here would erase a selected cue's formatting.
                final state = ref.read(subtitleProvider);
                final liveStyle = entryIds == null
                    ? state.globalStyle
                    : state.entries
                              .where((entry) => entryIds!.contains(entry.id))
                              .firstOrNull
                              ?.styleOverride ??
                          state.globalStyle;
                final style = liveStyle;
                if (isTextColor) {
                  _updateStyle(ref, style.copyWith(textColor: pickedColor));
                } else {
                  _updateStyle(
                    ref,
                    style.copyWith(backgroundColor: pickedColor),
                  );
                }
                Navigator.pop(ctx);
              },
              child: const Text('Apply'),
            ),
          ],
        );
      },
    );
  }
}

/// A look, drawn the way it renders over video.
class _PresetChip extends StatelessWidget {
  final String name;
  final SubtitleStyleModel style;
  final bool isSelected;
  final VoidCallback onTap;

  const _PresetChip({
    super.key,
    required this.name,
    required this.style,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final background = switch (style.backgroundType) {
      SubtitleBackground.semiTransparentBox || SubtitleBackground.fullBar =>
        style.backgroundColor.withValues(alpha: style.backgroundOpacity),
      _ => null,
    };
    final text = Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontFamily: CaptionFontService.resolveFamily(style.fontFamily),
        color: style.textColor,
        fontSize: 13,
        fontWeight: style.isBold ? FontWeight.w800 : FontWeight.w500,
        fontStyle: style.isItalic ? FontStyle.italic : FontStyle.normal,
        shadows: style.backgroundType == SubtitleBackground.outlineShadow
            ? const [
                Shadow(blurRadius: 3, color: Colors.black),
                Shadow(offset: Offset(1, 1), color: Colors.black),
              ]
            : null,
      ),
    );
    return Semantics(
      button: true,
      selected: isSelected,
      label: '$name look',
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 58,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            // A muted "frame" so light and dark looks both read.
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF39414C), Color(0xFF1C2027)],
            ),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected ? kAccent : kBorder,
              width: isSelected ? 1.5 : 1,
            ),
          ),
          alignment: Alignment.center,
          child: style.backgroundType == SubtitleBackground.fullBar
              ? Container(
                  width: double.infinity,
                  color: background,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: text,
                )
              : Container(
                  margin: const EdgeInsets.symmetric(horizontal: 8),
                  padding: background == null
                      ? EdgeInsets.zero
                      : const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: background == null
                      ? null
                      : BoxDecoration(
                          color: background,
                          borderRadius: BorderRadius.circular(5),
                        ),
                  child: text,
                ),
        ),
      ),
    );
  }
}

/// Common colours one tap away, plus a full picker.
class _ColorSwatches extends StatelessWidget {
  const _ColorSwatches({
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

class _ToggleChip extends StatelessWidget {
  final String label;
  final bool isActive;
  final VoidCallback onTap;
  final FontWeight? fontWeight;
  final bool isItalic;
  final IconData? icon;

  const _ToggleChip({
    required this.label,
    required this.isActive,
    required this.onTap,
    this.fontWeight,
    this.isItalic = false,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isActive ? kAccent.withValues(alpha: 0.2) : kSurfaceElevated,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: isActive ? kAccent : kBorder),
        ),
        child: icon != null
            ? Icon(icon, size: 16, color: isActive ? kAccent : kTextSecondary)
            : Text(
                label,
                style: TextStyle(
                  color: isActive ? kAccent : kTextSecondary,
                  fontSize: 12,
                  fontWeight: fontWeight ?? FontWeight.w500,
                  fontStyle: isItalic ? FontStyle.italic : FontStyle.normal,
                ),
              ),
      ),
    );
  }
}
