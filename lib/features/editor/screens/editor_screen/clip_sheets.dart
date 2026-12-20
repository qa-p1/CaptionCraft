part of '../editor_screen.dart';

/// Inspector, timing, crop and filter sheets.
extension _EditorClipSheets on _EditorScreenState {
  Future<void> _openClipInspectorSheet(TimelineClip initialClip) async {
    final initialState = ref.read(editorProvider);
    final initialTrack = _trackForClip(initialClip, initialState);
    if (!initialClip.supportsVisualEffects ||
        initialTrack == null ||
        initialTrack.isLocked) {
      return;
    }
    var clip = initialClip;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          void refreshClip() {
            final latest = _clipById(clip.id, ref.read(editorProvider));
            if (latest != null) {
              setSheetState(() => clip = latest);
            }
          }

          void update(
            TimelineClip Function(TimelineClip current) mapper, {
            bool recordHistory = true,
          }) {
            _updateTimelineClip(clip, mapper, recordHistory: recordHistory);
            refreshClip();
          }

          void updateTransform(
            TimelineTransform Function(TimelineTransform current) mapper, {
            bool recordHistory = true,
          }) {
            ref
                .read(editorProvider.notifier)
                .updateClipTransformAt(
                  clipId: clip.id,
                  absolutePosition: ref.read(playbackProvider).position,
                  mapper: mapper,
                  recordHistory: recordHistory,
                );
            refreshClip();
          }

          final resolvedTransform = clip.transformAt(
            ref.read(playbackProvider).position,
          );

          return _buildEditorSheet(
            title: 'Clip inspector',
            subtitle: clip.label,
            resizable: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sheetSectionTitle('Layout'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: ClipFitMode.values.map((fit) {
                    return ChoiceChip(
                      label: Text(switch (fit) {
                        ClipFitMode.cover => 'Fill',
                        ClipFitMode.contain => 'Fit',
                        ClipFitMode.stretch => 'Stretch',
                      }),
                      selected: clip.fitMode == fit,
                      onSelected: (_) {
                        update((current) => current.copyWith(fitMode: fit));
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _sheetActionTile(
                        icon: Icons.rotate_left_rounded,
                        label: 'Rotate −90°',
                        onTap: () => updateTransform(
                          (current) => current.copyWith(
                            rotation: current.rotation - math.pi / 2,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _sheetActionTile(
                        icon: Icons.rotate_right_rounded,
                        label: 'Rotate +90°',
                        onTap: () => updateTransform(
                          (current) => current.copyWith(
                            rotation: current.rotation + math.pi / 2,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _sheetActionTile(
                        icon: Icons.flip_rounded,
                        label: 'Flip horizontal',
                        active: clip.transform.flipX,
                        onTap: () => update(
                          (current) => current.copyWith(
                            transform: current.transform.copyWith(
                              flipX: !current.transform.flipX,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _sheetActionTile(
                        icon: Icons.flip_camera_android_rounded,
                        label: 'Flip vertical',
                        active: clip.transform.flipY,
                        onTap: () => update(
                          (current) => current.copyWith(
                            transform: current.transform.copyWith(
                              flipY: !current.transform.flipY,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _sheetSliderHeader(
                  'Opacity',
                  '${(resolvedTransform.opacity * 100).round()}%',
                ),
                Slider(
                  value: resolvedTransform.opacity.clamp(0.0, 1.0),
                  onChangeStart: (_) => ref
                      .read(editorProvider.notifier)
                      .beginTimelineGestureEdit(),
                  onChanged: (value) => updateTransform(
                    (current) => current.copyWith(opacity: value),
                    recordHistory: false,
                  ),
                  onChangeEnd: (_) => ref
                      .read(editorProvider.notifier)
                      .endTimelineGestureEdit(),
                ),
                if (clip.type.isVisualMedia &&
                    _trackForClip(clip, ref.read(editorProvider))?.section ==
                        TimelineTrackSection.overlay)
                  Row(
                    children: [
                      Expanded(child: _sheetSectionTitle('Blend mode')),
                      DropdownButton<ClipBlendMode>(
                        key: const ValueKey('clip_sheet_blend_mode'),
                        value: clip.blendMode,
                        underline: const SizedBox.shrink(),
                        items: [
                          for (final mode in ClipBlendMode.values)
                            DropdownMenuItem(
                              value: mode,
                              child: Text(mode.label),
                            ),
                        ],
                        onChanged: (mode) {
                          if (mode == null) return;
                          _updateTimelineClip(
                            clip,
                            (current) => current.copyWith(blendMode: mode),
                          );
                          refreshClip();
                        },
                      ),
                    ],
                  ),
                if (clip.type == TimelineTrackType.video ||
                    clip.type == TimelineTrackType.audio) ...[
                  const SizedBox(height: 10),
                  _sheetSectionTitle('Speed'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: const [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 4.0]
                        .map(
                          (speed) => ChoiceChip(
                            label: Text('${speed}x'),
                            selected: (clip.playbackRate - speed).abs() < 0.001,
                            onSelected: (_) {
                              _updateClipPlaybackRate(clip, speed);
                              refreshClip();
                            },
                          ),
                        )
                        .toList(),
                  ),
                ],
                const SizedBox(height: 18),
                _sheetSectionTitle('Layer'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _sheetActionTile(
                        icon: Icons.move_down_rounded,
                        label: 'Send backward',
                        onTap: () => update(
                          (current) => current.copyWith(
                            layer: math.max(0, current.layer - 1),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _sheetActionTile(
                        icon: Icons.move_up_rounded,
                        label: 'Bring forward',
                        onTap: () => update(
                          (current) =>
                              current.copyWith(layer: current.layer + 1),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Clip enabled'),
                  subtitle: const Text('Disabled clips are skipped in export'),
                  value: clip.enabled,
                  onChanged: (value) =>
                      update((current) => current.copyWith(enabled: value)),
                ),
                if (clip.assetId != null)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.link_rounded),
                    title: const Text('Relink media'),
                    subtitle: const Text('Replace a missing or moved source'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () async {
                      await _replaceClipMedia(clip);
                      refreshClip();
                    },
                  ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => update(
                    (current) => current.copyWith(
                      transform: const TimelineTransform(),
                      fitMode: current.type == TimelineTrackType.video
                          ? ClipFitMode.cover
                          : ClipFitMode.contain,
                    ),
                  ),
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: const Text('Reset transform'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openTimingSheet(TimelineClip initialClip) async {
    final initialState = ref.read(editorProvider);
    final initialTrack = _trackForClip(initialClip, initialState);
    if (!initialClip.supportsSourceTiming ||
        initialTrack == null ||
        initialTrack.isLocked) {
      return;
    }
    var clip = initialClip;
    final initialTimeline = ref.read(editorProvider).timeline;
    final initialAssetDurationMs = _assetDurationMs(initialTimeline, clip);
    var trimRange = RangeValues(
      clip.sourceStartTime.inMilliseconds
          .clamp(0, initialAssetDurationMs - 100)
          .toDouble(),
      (clip.sourceStartTime.inMilliseconds +
              math.max(100, clip.sourceDuration.inMilliseconds))
          .clamp(100, initialAssetDurationMs)
          .toDouble(),
    );

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
      builder: (_) => StatefulBuilder(
        builder: (context, setSheetState) {
          void refreshClip() {
            final latest = _clipById(clip.id, ref.read(editorProvider));
            if (latest == null) return;
            setSheetState(() {
              clip = latest;
              final timeline = ref.read(editorProvider).timeline;
              final assetDurationMs = _assetDurationMs(timeline, latest);
              trimRange = RangeValues(
                latest.sourceStartTime.inMilliseconds
                    .clamp(0, assetDurationMs - 100)
                    .toDouble(),
                (latest.sourceStartTime.inMilliseconds +
                        math.max(100, latest.sourceDuration.inMilliseconds))
                    .clamp(100, assetDurationMs)
                    .toDouble(),
              );
            });
          }

          final timeline = ref.read(editorProvider).timeline;
          final assetDurationMs = _assetDurationMs(timeline, clip);
          final canReverse = _canReverseClip(clip);
          return _buildEditorSheet(
            title: 'Timing',
            subtitle: canReverse
                ? 'Trim, speed, split and reverse'
                : 'Trim, speed and split',
            resizable: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sheetSectionTitle('Source trim'),
                const SizedBox(height: 5),
                Text(
                  '${_formatEditorDuration(Duration(milliseconds: trimRange.start.round()))}'
                  '  —  '
                  '${_formatEditorDuration(Duration(milliseconds: trimRange.end.round()))}',
                  style: const TextStyle(
                    color: kTextSecondary,
                    fontFamily: 'Space Mono',
                    fontSize: 11,
                  ),
                ),
                RangeSlider(
                  values: RangeValues(
                    trimRange.start.clamp(0, assetDurationMs - 100).toDouble(),
                    trimRange.end.clamp(100, assetDurationMs).toDouble(),
                  ),
                  min: 0,
                  max: assetDurationMs.toDouble(),
                  divisions: (assetDurationMs ~/ 100).clamp(1, 1000),
                  labels: RangeLabels(
                    _formatEditorDuration(
                      Duration(milliseconds: trimRange.start.round()),
                    ),
                    _formatEditorDuration(
                      Duration(milliseconds: trimRange.end.round()),
                    ),
                  ),
                  onChanged: (value) {
                    if (value.end - value.start < 100) return;
                    setSheetState(() => trimRange = value);
                  },
                  onChangeEnd: (value) {
                    _applySourceTrim(
                      clip,
                      sourceStartMs: value.start.round(),
                      sourceEndMs: value.end.round(),
                    );
                    refreshClip();
                  },
                ),
                if (!clip.freezeFrame) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Slip',
                          style: TextStyle(
                            color: kTextSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      for (final (key, icon, tooltip, deltaMs) in const [
                        (
                          'slip_back_second',
                          Icons.keyboard_double_arrow_left_rounded,
                          'Show 1 s earlier in the source',
                          -1000,
                        ),
                        (
                          'slip_back_frame',
                          Icons.chevron_left_rounded,
                          'Show 1 frame earlier in the source',
                          -33,
                        ),
                        (
                          'slip_forward_frame',
                          Icons.chevron_right_rounded,
                          'Show 1 frame later in the source',
                          33,
                        ),
                        (
                          'slip_forward_second',
                          Icons.keyboard_double_arrow_right_rounded,
                          'Show 1 s later in the source',
                          1000,
                        ),
                      ])
                        IconButton(
                          key: ValueKey(key),
                          tooltip: tooltip,
                          icon: Icon(icon),
                          // Slip keeps the clip's place and length on the
                          // timeline and moves which part of the source plays.
                          onPressed: () {
                            final length = (trimRange.end - trimRange.start)
                                .round();
                            final start = (trimRange.start.round() + deltaMs)
                                .clamp(0, math.max(0, assetDurationMs - length))
                                .toInt();
                            if (start == trimRange.start.round()) return;
                            _applySourceTrim(
                              clip,
                              sourceStartMs: start,
                              sourceEndMs: start + length,
                            );
                            refreshClip();
                          },
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                _sheetSectionTitle('Speed'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: const [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 4.0]
                      .map(
                        (speed) => ChoiceChip(
                          label: Text('${speed}x'),
                          selected: (clip.playbackRate - speed).abs() < 0.001,
                          onSelected: (_) {
                            _updateClipPlaybackRate(clip, speed);
                            refreshClip();
                          },
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 8),
                _sheetSliderHeader(
                  'Fine speed',
                  '${clip.playbackRate.toStringAsFixed(2)}x',
                ),
                Slider(
                  value: clip.playbackRate.clamp(0.25, 4),
                  min: 0.25,
                  max: 4,
                  divisions: 75,
                  onChangeStart: (_) => ref
                      .read(editorProvider.notifier)
                      .beginTimelineGestureEdit(),
                  onChanged: (value) {
                    _updateClipPlaybackRate(clip, value, recordHistory: false);
                    refreshClip();
                  },
                  onChangeEnd: (_) => ref
                      .read(editorProvider.notifier)
                      .endTimelineGestureEdit(),
                ),
                if (canReverse) ...[
                  const SizedBox(height: 10),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Reverse playback'),
                    subtitle: const Text(
                      'Preview scrubs backward; export reverses picture and audio',
                    ),
                    value: clip.isReversed,
                    onChanged: (_) {
                      _toggleClipReverse(clip);
                      refreshClip();
                    },
                  ),
                ],
                if (!clip.freezeFrame &&
                    (clip.type == TimelineTrackType.video ||
                        clip.type == TimelineTrackType.gif))
                  SwitchListTile.adaptive(
                    key: const ValueKey('clip_smooth_slow_motion'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Smooth slow motion (slower export)'),
                    subtitle: Text(
                      clip.playbackRate < 0.999
                          ? 'Export creates in-between frames by motion '
                                'interpolation instead of repeating frames'
                          : 'Applies when the clip plays slower than 1x',
                    ),
                    value: clip.smoothSlowMotion,
                    onChanged: (value) {
                      _updateTimelineClip(
                        clip,
                        (current) => current.copyWith(smoothSlowMotion: value),
                      );
                      refreshClip();
                    },
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _sheetActionTile(
                        icon: Icons.content_cut_rounded,
                        label: 'Split at playhead',
                        onTap: () {
                          _splitClipAtPlayhead(clip);
                          Navigator.pop(context);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _sheetActionTile(
                        icon: Icons.restart_alt_rounded,
                        label: 'Reset speed',
                        onTap: () {
                          _updateClipPlaybackRate(clip, 1);
                          refreshClip();
                        },
                      ),
                    ),
                  ],
                ),
                if (!clip.freezeFrame &&
                    (clip.type == TimelineTrackType.video ||
                        clip.type == TimelineTrackType.audio)) ...[
                  const SizedBox(height: 8),
                  _sheetActionTile(
                    icon: Icons.speed_rounded,
                    label: 'Speed ramp…',
                    onTap: () {
                      Navigator.pop(context);
                      _openSpeedRampSheet(clip);
                    },
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  String _formatEditorDuration(Duration duration) {
    final totalMs = math.max(0, duration.inMilliseconds);
    final minutes = totalMs ~/ 60000;
    final seconds = (totalMs % 60000) ~/ 1000;
    final millis = totalMs % 1000;
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}.'
        '${millis.toString().padLeft(3, '0')}';
  }

  ClipCropSettings _centerCropForAspect(
    TimelineClip clip,
    double targetAspect,
  ) {
    final timeline = ref.read(editorProvider).timeline;
    final asset = timeline.assetForClip(clip);
    var width = (asset?.metadata['width'] as num?)?.toDouble() ?? 0;
    var height = (asset?.metadata['height'] as num?)?.toDouble() ?? 0;
    if (width <= 0 || height <= 0) {
      final canvasAspect = _selectedAspectRatioValue;
      width = canvasAspect ?? 16 / 9;
      height = 1;
    }
    final sourceAspect = width / height;
    if ((sourceAspect - targetAspect).abs() < 0.001) {
      return const ClipCropSettings();
    }
    if (sourceAspect > targetAspect) {
      final visibleWidth = (targetAspect / sourceAspect).clamp(0.05, 1.0);
      final inset = (1 - visibleWidth) / 2;
      return ClipCropSettings(left: inset, right: inset);
    }
    final visibleHeight = (sourceAspect / targetAspect).clamp(0.05, 1.0);
    final inset = (1 - visibleHeight) / 2;
    return ClipCropSettings(top: inset, bottom: inset);
  }

  Future<void> _openCropSheet(TimelineClip initialClip) async {
    final editorState = ref.read(editorProvider);
    final track = _trackForClip(initialClip, editorState);
    if (!_isVisualClip(initialClip) || track == null || track.isLocked) return;
    var clip = initialClip;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
      builder: (_) => StatefulBuilder(
        builder: (context, setSheetState) {
          void update(ClipCropSettings crop, {bool recordHistory = true}) {
            _updateTimelineClip(
              clip,
              (current) => current.copyWith(crop: crop),
              recordHistory: recordHistory,
            );
            final latest = _clipById(clip.id, ref.read(editorProvider));
            if (latest != null) setSheetState(() => clip = latest);
          }

          Widget cropSlider({
            required String label,
            required double value,
            required double opposite,
            required ClipCropSettings Function(double value) mapper,
          }) {
            final max = math.max(0.0, 0.9 - opposite);
            return Column(
              children: [
                _sheetSliderHeader(label, '${(value * 100).round()}%'),
                Slider(
                  value: value.clamp(0, max),
                  min: 0,
                  max: math.max(0.01, max),
                  divisions: math.max(1, (max * 100).round()),
                  onChangeStart: (_) => ref
                      .read(editorProvider.notifier)
                      .beginTimelineGestureEdit(),
                  onChanged: (next) =>
                      update(mapper(next), recordHistory: false),
                  onChangeEnd: (_) => ref
                      .read(editorProvider.notifier)
                      .endTimelineGestureEdit(),
                ),
              ],
            );
          }

          final crop = clip.crop;
          return _buildEditorSheet(
            title: 'Crop',
            subtitle: 'Non-destructive and reusable on any visual clip',
            resizable: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sheetSectionTitle('Aspect presets'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.restart_alt_rounded, size: 16),
                      label: const Text('Original'),
                      onPressed: () => update(const ClipCropSettings()),
                    ),
                    for (final preset in const [
                      (1.0, '1:1'),
                      (16 / 9, '16:9'),
                      (9 / 16, '9:16'),
                      (4 / 5, '4:5'),
                    ])
                      ActionChip(
                        label: Text(preset.$2),
                        onPressed: () =>
                            update(_centerCropForAspect(clip, preset.$1)),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                _sheetSectionTitle('Free crop'),
                cropSlider(
                  label: 'Left',
                  value: crop.safeLeft,
                  opposite: crop.safeRight,
                  mapper: (value) => crop.copyWith(left: value),
                ),
                cropSlider(
                  label: 'Right',
                  value: crop.safeRight,
                  opposite: crop.safeLeft,
                  mapper: (value) => crop.copyWith(right: value),
                ),
                cropSlider(
                  label: 'Top',
                  value: crop.safeTop,
                  opposite: crop.safeBottom,
                  mapper: (value) => crop.copyWith(top: value),
                ),
                cropSlider(
                  label: 'Bottom',
                  value: crop.safeBottom,
                  opposite: crop.safeTop,
                  mapper: (value) => crop.copyWith(bottom: value),
                ),
                const SizedBox(height: 8),
                Text(
                  'Visible area: ${(crop.visibleWidth * 100).round()}% × '
                  '${(crop.visibleHeight * 100).round()}%',
                  style: const TextStyle(color: kTextSecondary, fontSize: 11),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openFilterSheet(TimelineClip? initialClip) async {
    final isExistingFilter =
        initialClip?.type == TimelineTrackType.effect &&
        initialClip?.effectKind == TimelineEffectKind.filter;
    final editorState = ref.read(editorProvider);
    final track = _trackForClip(initialClip, editorState);
    if (initialClip != null &&
        (track == null ||
            track.isLocked ||
            (!isExistingFilter && !initialClip.supportsVisualEffects))) {
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
      builder: (_) => _buildEditorSheet(
        title: isExistingFilter
            ? 'Change filter overlay'
            : 'Add filter overlay',
        subtitle: isExistingFilter
            ? 'Choose a preset for this timeline overlay'
            : 'The preset becomes a draggable, resizable timeline clip',
        child: Wrap(
          spacing: 10,
          runSpacing: 10,
          children: ClipFilterPreset.values
              .where((preset) => preset != ClipFilterPreset.original)
              .map((preset) {
                return ActionChip(
                  avatar: const Icon(Icons.tonality_rounded, size: 17),
                  label: Text(_filterPresetLabel(preset)),
                  onPressed: () {
                    if (isExistingFilter) {
                      _replaceFilterEffect(initialClip!, preset);
                    } else {
                      final adjustments = ClipColorAdjustments.forPreset(
                        preset,
                      );
                      _addEffectOverlay(
                        anchor: initialClip,
                        kind: TimelineEffectKind.filter,
                        label: '${_filterPresetLabel(preset)} filter',
                        colorAdjustments: adjustments,
                      );
                    }
                    Navigator.pop(context);
                  },
                );
              })
              .toList(),
        ),
      ),
    );
  }
}
