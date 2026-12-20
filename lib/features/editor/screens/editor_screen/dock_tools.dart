part of '../editor_screen.dart';

/// The tools each dock category offers for the current selection.
extension _EditorDockTools on _EditorScreenState {
  List<_ActionSpec> _keyframeDockActions(
    EditorState editorState,
    TimelineClip? clip,
    _SelectionCapabilities capabilities,
  ) {
    final timeline = editorState.timeline;
    final canAnimate =
        capabilities.canEdit && _clipCanUseStateKeyframes(timeline, clip);
    final time = clip == null ? null : _snappedKeyframeTimeAtPlayhead(clip);
    final hasCurrent =
        clip != null && time != null && clip.hasKeyframeStateAt(time);
    final relativeUs = clip == null
        ? 0
        : (ref.read(playbackProvider).position - clip.startTime).inMicroseconds;
    final hasPrevious =
        clip?.keyframeStateTimes.any(
          (candidate) => candidate.inMicroseconds < relativeUs,
        ) ??
        false;
    final hasNext =
        clip?.keyframeStateTimes.any(
          (candidate) => candidate.inMicroseconds > relativeUs,
        ) ??
        false;
    final hasAudio = clip != null && timeline.clipHasAudio(clip);
    final canTransformKeyframes =
        capabilities.canEdit && clip?.supportsTransformKeyframes == true;
    final graphProperties = clip == null
        ? const <TimelineKeyframeProperty>[]
        : _graphPropertiesForClip(timeline, clip);
    final initialGraphProperty = graphProperties.firstOrNull;

    return [
      _ActionSpec(
        group: 'States',
        label: hasCurrent ? 'Update key' : 'Add key',
        tooltip: hasCurrent
            ? 'Save the current position, scale, rotation, opacity and effect values into this keyframe'
            : 'Add a keyframe here that remembers position, scale, rotation, opacity and effect values',
        icon: hasCurrent ? Icons.diamond_rounded : Icons.add_rounded,
        active: hasCurrent,
        onTap: canAnimate ? () => _addSelectedKeyframeState() : null,
      ),
      _ActionSpec(
        group: 'States',
        label: 'Delete key',
        tooltip: 'Delete the keyframe at the playhead',
        icon: Icons.delete_outline_rounded,
        onTap: capabilities.canEdit && hasCurrent
            ? _deleteSelectedKeyframeState
            : null,
      ),
      _ActionSpec(
        group: 'States',
        label: 'Prev key',
        tooltip: 'Jump to the previous keyframe',
        icon: Icons.skip_previous_rounded,
        onTap: hasPrevious ? () => _seekSelectedKeyframe(previous: true) : null,
      ),
      _ActionSpec(
        group: 'States',
        label: 'Next key',
        tooltip: 'Jump to the next keyframe',
        icon: Icons.skip_next_rounded,
        onTap: hasNext ? () => _seekSelectedKeyframe(previous: false) : null,
      ),
      _ActionSpec(
        group: 'Curves',
        label: 'Graph',
        tooltip: 'Edit values and curves on a graph',
        icon: Icons.multiline_chart_rounded,
        active: clip?.hasKeyframes == true,
        onTap:
            capabilities.canEdit && clip != null && initialGraphProperty != null
            ? () => _openKeyframeGraphEditor(
                clip,
                initialProperty: initialGraphProperty,
              )
            : null,
      ),
      _ActionSpec(
        group: 'Curves',
        label: 'Easing',
        tooltip: 'Choose how motion eases out of this keyframe',
        icon: Icons.ssid_chart_rounded,
        onTap:
            capabilities.canEdit &&
                clip != null &&
                clip.keyframeStateTimes.length >= 2 &&
                hasNext
            ? () => _openStateCurvePicker(clip)
            : null,
      ),
      _ActionSpec(
        group: 'Curves',
        label: 'Clear all',
        tooltip: 'Remove every keyframe from this clip',
        icon: Icons.delete_sweep_rounded,
        onTap: capabilities.canEdit && clip?.hasKeyframes == true
            ? () {
                final editor = ref.read(editorProvider.notifier);
                if (!editor.removeKeyframes(clip!.id)) return;
                ScaffoldMessenger.maybeOf(context)
                  ?..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: const Text('Keyframes cleared'),
                      action: SnackBarAction(
                        label: 'Undo',
                        onPressed: editor.undo,
                      ),
                    ),
                  );
              }
            : null,
      ),
      _ActionSpec(
        group: 'Advanced',
        label: 'Opacity',
        tooltip: 'Edit only the opacity channel at the playhead',
        icon: Icons.opacity_rounded,
        onTap: canTransformKeyframes
            ? () => _addSelectedKeyframe(
                TimelineKeyframeProperty.opacity,
                targetClip: clip,
              )
            : null,
      ),
      _ActionSpec(
        group: 'Advanced',
        label: 'Scale',
        tooltip: 'Edit only the scale channel at the playhead',
        icon: Icons.zoom_in_rounded,
        onTap: canTransformKeyframes
            ? () => _addSelectedKeyframe(
                TimelineKeyframeProperty.scale,
                targetClip: clip,
              )
            : null,
      ),
      _ActionSpec(
        group: 'Advanced',
        label: 'Position X',
        tooltip: 'Edit only horizontal position at the playhead',
        icon: Icons.swap_horiz_rounded,
        onTap: canTransformKeyframes
            ? () => _addSelectedKeyframe(
                TimelineKeyframeProperty.positionX,
                targetClip: clip,
              )
            : null,
      ),
      _ActionSpec(
        group: 'Advanced',
        label: 'Position Y',
        tooltip: 'Edit only vertical position at the playhead',
        icon: Icons.swap_vert_rounded,
        onTap: canTransformKeyframes
            ? () => _addSelectedKeyframe(
                TimelineKeyframeProperty.positionY,
                targetClip: clip,
              )
            : null,
      ),
      _ActionSpec(
        group: 'Advanced',
        label: 'Rotation',
        tooltip: 'Edit only rotation at the playhead',
        icon: Icons.rotate_right_rounded,
        onTap: canTransformKeyframes
            ? () => _addSelectedKeyframe(
                TimelineKeyframeProperty.rotation,
                targetClip: clip,
              )
            : null,
      ),
      _ActionSpec(
        group: 'Advanced',
        label: 'Volume',
        tooltip: 'Edit only volume at the playhead',
        icon: Icons.volume_up_rounded,
        onTap: hasAudio
            ? () => _addSelectedKeyframe(
                TimelineKeyframeProperty.volume,
                targetClip: clip,
              )
            : null,
      ),
      _ActionSpec(
        group: 'Advanced',
        label: 'Blur',
        tooltip: 'Edit only blur strength at the playhead',
        icon: Icons.blur_on_rounded,
        onTap: clip?.blur.isEnabled == true
            ? () => _addSelectedKeyframe(
                TimelineKeyframeProperty.blurStrength,
                targetClip: clip,
              )
            : null,
      ),
    ];
  }

  List<_ActionSpec> _clipDockActions(
    TimelineClip? clip,
    _SelectionCapabilities capabilities,
  ) {
    final editable = clip != null && capabilities.canEdit;
    final visual = clip != null && capabilities.canVisualEffects;
    return [
      _ActionSpec(
        group: 'Timing',
        label: 'Timing',
        tooltip: 'Trim source, change speed and reverse',
        icon: Icons.av_timer_rounded,
        onTap: editable && clip.supportsSourceTiming
            ? () => _openTimingSheet(clip)
            : null,
      ),
      _ActionSpec(
        key: const ValueKey('dock_tool_speed_ramp'),
        group: 'Timing',
        label: 'Ramp',
        tooltip: 'Speed ramp: fast-slow-fast curves like Montage and Hero',
        icon: Icons.speed_rounded,
        onTap:
            editable &&
                clip.supportsSourceTiming &&
                !clip.freezeFrame &&
                (clip.type == TimelineTrackType.video ||
                    clip.type == TimelineTrackType.audio)
            ? () => _openSpeedRampSheet(clip)
            : null,
      ),
      _ActionSpec(
        key: const ValueKey('dock_tool_split_scenes'),
        group: 'Timing',
        label: 'Scenes',
        tooltip: 'Find the scene changes and split this clip at each one',
        icon: Icons.movie_filter_rounded,
        onTap:
            editable &&
                clip.type == TimelineTrackType.video &&
                !clip.isReversed &&
                !clip.freezeFrame
            ? _openSceneSplit
            : null,
      ),
      _ActionSpec(
        group: 'Timing',
        label: 'Split',
        tooltip: 'Split the selected clip at the playhead',
        icon: Icons.content_cut_rounded,
        onTap: editable ? () => _splitClipAtPlayhead(clip) : null,
      ),
      _ActionSpec(
        group: 'Timing',
        label: clip?.isReversed == true ? 'Forward' : 'Reverse',
        tooltip: 'Reverse the selected media',
        icon: Icons.replay_rounded,
        active: clip?.isReversed == true,
        onTap: editable && clip.supportsReversePlayback
            ? () => _toggleClipReverse(clip)
            : null,
      ),
      _ActionSpec(
        group: 'Timing',
        label: clip?.freezeFrame == true ? 'Unfreeze' : 'Freeze',
        tooltip: 'Hold the selected video or GIF frame',
        icon: Icons.pause_circle_outline_rounded,
        active: clip?.freezeFrame == true,
        onTap: editable ? _toggleSelectedFreezeFrame : null,
      ),
      _ActionSpec(
        group: 'Transform',
        label: 'Inspector',
        tooltip: 'Position, scale, rotation, opacity and layer',
        icon: Icons.tune_rounded,
        onTap: visual ? () => _openClipInspectorSheet(clip) : null,
      ),
      _ActionSpec(
        group: 'Transform',
        label: 'Crop',
        tooltip: 'Crop with presets or free insets',
        icon: Icons.crop_rounded,
        onTap: visual ? () => _openCropSheet(clip) : null,
      ),
      _ActionSpec(
        group: 'Transform',
        label: 'Reframe',
        tooltip: 'Fill a new shape and keep the subject in frame',
        icon: Icons.center_focus_strong_rounded,
        onTap: editable && _canAutoReframe(clip)
            ? () => _openAutoReframeSheet(clip)
            : null,
      ),
      _ActionSpec(
        key: const ValueKey('dock_tool_layouts'),
        group: 'Transform',
        label: 'Layout',
        tooltip: 'Split screen or picture-in-picture for the selected clips',
        icon: Icons.dashboard_outlined,
        onTap: visual ? _openLayoutTemplates : null,
      ),
      _ActionSpec(
        group: 'Transform',
        label: 'Fill',
        tooltip: 'Fill the canvas',
        icon: Icons.fullscreen_rounded,
        active: clip?.fitMode == ClipFitMode.cover,
        onTap: visual ? () => _setClipFit(clip, ClipFitMode.cover) : null,
      ),
      _ActionSpec(
        group: 'Transform',
        label: 'Fit',
        tooltip: 'Fit inside the canvas',
        icon: Icons.fit_screen_rounded,
        active: clip?.fitMode == ClipFitMode.contain,
        onTap: visual ? () => _setClipFit(clip, ClipFitMode.contain) : null,
      ),
      _ActionSpec(
        group: 'Transform',
        label: 'Stretch',
        tooltip: 'Stretch to the canvas',
        icon: Icons.open_in_full_rounded,
        active: clip?.fitMode == ClipFitMode.stretch,
        onTap: visual ? () => _setClipFit(clip, ClipFitMode.stretch) : null,
      ),
      _ActionSpec(
        group: 'Transform',
        label: 'Rotate L',
        tooltip: 'Rotate left 90 degrees',
        icon: Icons.rotate_left_rounded,
        onTap: visual ? () => _rotateClip(clip, -math.pi / 2) : null,
      ),
      _ActionSpec(
        group: 'Transform',
        label: 'Rotate R',
        tooltip: 'Rotate right 90 degrees',
        icon: Icons.rotate_right_rounded,
        onTap: visual ? () => _rotateClip(clip, math.pi / 2) : null,
      ),
      _ActionSpec(
        group: 'Transform',
        label: 'Mirror',
        tooltip: 'Mirror horizontally',
        icon: Icons.flip_rounded,
        active: clip?.transform.flipX == true,
        onTap: visual ? () => _toggleClipFlip(clip, horizontal: true) : null,
      ),
      _ActionSpec(
        group: 'Transform',
        label: 'Flip V',
        tooltip: 'Flip vertically',
        icon: Icons.flip_camera_android_rounded,
        active: clip?.transform.flipY == true,
        onTap: visual ? () => _toggleClipFlip(clip, horizontal: false) : null,
      ),
      _ActionSpec(
        group: 'Transform',
        label: 'Reset',
        tooltip: 'Reset transform and crop',
        icon: Icons.restart_alt_rounded,
        onTap: visual ? () => _resetClipTransform(clip) : null,
      ),
      _ActionSpec(
        group: 'Arrange',
        label: 'Forward',
        tooltip: 'Bring the overlay forward one layer',
        icon: Icons.move_up_rounded,
        onTap: clip != null && capabilities.canChangeLayer
            ? () => _changeClipLayer(clip, 1)
            : null,
      ),
      _ActionSpec(
        group: 'Arrange',
        label: 'Backward',
        tooltip: 'Send the overlay backward one layer',
        icon: Icons.move_down_rounded,
        onTap: clip != null && capabilities.canChangeLayer
            ? () => _changeClipLayer(clip, -1)
            : null,
      ),
      _ActionSpec(
        group: 'Arrange',
        label: 'Duplicate',
        tooltip: 'Duplicate the selected clip',
        icon: Icons.content_copy_rounded,
        onTap: editable && capabilities.canArrange
            ? () => _duplicateClip(clip)
            : null,
      ),
      _ActionSpec(
        group: 'Arrange',
        label: clip?.enabled == false ? 'Enable' : 'Disable',
        tooltip: 'Toggle clip visibility in preview and export',
        icon: clip?.enabled == false
            ? Icons.visibility_rounded
            : Icons.visibility_off_rounded,
        active: clip?.enabled == false,
        onTap: editable && capabilities.canArrange
            ? () => _toggleClipEnabled(clip)
            : null,
      ),
      _ActionSpec(
        group: 'Arrange',
        label: 'Delete',
        tooltip: 'Delete the selected clip',
        icon: Icons.delete_outline_rounded,
        onTap: editable ? () => _deleteClip(clip) : null,
      ),
      _ActionSpec(
        group: 'Attributes',
        label: 'Copy attrs',
        tooltip: 'Copy timing, visual and audio attributes',
        icon: Icons.copy_all_rounded,
        active: clip != null && _clipAttributeClipboard?.id == clip.id,
        onTap: editable ? _copyClipAttributes : null,
      ),
      _ActionSpec(
        group: 'Attributes',
        label: 'Paste attrs',
        tooltip: 'Paste copied attributes to the selection',
        icon: Icons.content_paste_go_rounded,
        active: _clipAttributeClipboard != null,
        onTap: editable && _clipAttributeClipboard != null
            ? _pasteClipAttributes
            : null,
      ),
      _ActionSpec(
        group: 'Attributes',
        label: 'Note',
        tooltip: 'Attach an edit note to the clip',
        icon: Icons.sticky_note_2_outlined,
        active: clip?.notes?.trim().isNotEmpty == true,
        onTap: editable ? _setSelectedClipNote : null,
      ),
      _ActionSpec(
        group: 'Attributes',
        label: 'Color',
        tooltip: 'Cycle the timeline clip color',
        icon: Icons.palette_outlined,
        onTap: editable ? _cycleSelectedClipColor : null,
      ),
      _ActionSpec(
        key: const ValueKey('dock_tool_color_label'),
        group: 'Attributes',
        label: 'Label',
        tooltip: 'Colour-label the selected clips',
        icon: Icons.label_outline_rounded,
        active: clip != null && clip.colorLabel != ClipColorLabel.none,
        onTap: editable ? _openClipColorLabel : null,
      ),
      _ActionSpec(
        group: 'Precision',
        label: 'Frame −',
        tooltip: 'Nudge selection one frame left',
        icon: Icons.keyboard_double_arrow_left_rounded,
        onTap: editable ? () => _nudgeSelectedClips(-1) : null,
      ),
      _ActionSpec(
        group: 'Precision',
        label: 'Frame +',
        tooltip: 'Nudge selection one frame right',
        icon: Icons.keyboard_double_arrow_right_rounded,
        onTap: editable ? () => _nudgeSelectedClips(1) : null,
      ),
    ];
  }

  List<_ActionSpec> _visualDockActions(
    TimelineClip? clip,
    _SelectionCapabilities capabilities,
  ) {
    final visual = clip != null && capabilities.canVisualEffects;
    final filter = clip != null && capabilities.isFilterEffect;
    final blur = clip != null && capabilities.isBlurEffect;
    final hasLut = clip?.colorAdjustments.lutPath?.trim().isNotEmpty == true;
    final canKey =
        clip != null && capabilities.canEdit && clip.supportsChromaKey;
    return [
      _ActionSpec(
        group: 'Stack',
        label: 'Effect Stack',
        tooltip: 'Add, reorder, mask, disable and animate visual effects',
        icon: Icons.auto_awesome_rounded,
        active:
            clip?.effectStack.effects.any(
              (effect) => effect.domain == EditorEffectDomain.visual,
            ) ==
            true,
        onTap: () =>
            _openEffectStackSheet(clip, domain: EditorEffectDomain.visual),
      ),
      _ActionSpec(
        group: 'Stack',
        label: 'Adjustment',
        tooltip: 'Create a timed adjustment layer above the composition',
        icon: Icons.layers_rounded,
        onTap: _createAdjustmentLayerAtPlayhead,
      ),
      _ActionSpec(
        group: 'Keying',
        label: 'Chroma Key',
        tooltip: 'Remove a screen color from an image or video layer',
        icon: Icons.colorize_rounded,
        active: clip?.chromaKeyEnabled == true,
        onTap: canKey ? _openSelectedChromaKeySheet : null,
      ),
      _ActionSpec(
        group: 'Color',
        label: 'Filters',
        tooltip: 'Add or change a filter overlay',
        icon: Icons.tonality_rounded,
        active: filter,
        onTap: () => _openFilterSheet(visual || filter ? clip : null),
      ),
      _ActionSpec(
        group: 'Color',
        label: 'Adjust',
        tooltip: 'Brightness, contrast, saturation and temperature',
        icon: Icons.tune_rounded,
        active: clip?.colorAdjustments.isNeutral == false,
        onTap: visual || filter ? () => _openColorAdjustmentsSheet(clip) : null,
      ),
      _ActionSpec(
        group: 'LUTs',
        label: 'Library',
        tooltip: 'Browse the verified offline LUT pack',
        icon: Icons.grid_view_rounded,
        active: hasLut,
        onTap: visual || filter ? () => _openLutLibrarySheet(clip) : null,
      ),
      _ActionSpec(
        group: 'LUTs',
        label: 'Import',
        tooltip: 'Import a custom CUBE or 3DL file',
        icon: Icons.file_open_outlined,
        onTap: visual || filter ? () => _importLutForSelection(clip) : null,
      ),
      _ActionSpec(
        group: 'LUTs',
        label: 'Strength',
        tooltip: 'Adjust LUT intensity and color controls',
        icon: Icons.tune_rounded,
        onTap: (visual || filter) && hasLut
            ? () => _openColorAdjustmentsSheet(clip)
            : null,
      ),
      _ActionSpec(
        group: 'LUTs',
        label: 'Clear',
        tooltip: 'Remove the LUT from the selected visual clips',
        icon: Icons.layers_clear_outlined,
        onTap: (visual || filter) && hasLut
            ? () => _clearLutFromSelection(clip)
            : null,
      ),
      _ActionSpec(
        group: 'Color',
        label: 'Remove',
        tooltip: 'Remove the selected filter overlay',
        icon: Icons.layers_clear_rounded,
        onTap: filter ? () => _deleteClip(clip) : null,
      ),
      _ActionSpec(
        group: 'Blur',
        label: 'Whole',
        tooltip: 'Add whole-frame blur as an overlay',
        icon: Icons.blur_circular_rounded,
        active: blur && clip.blur.mode == ClipBlurMode.full,
        onTap: blur
            ? () {
                _setBlurMode(clip, ClipBlurMode.full);
                unawaited(_openBlurSheet(clip));
              }
            : () => _addEffectOverlay(
                anchor: visual ? clip : null,
                kind: TimelineEffectKind.blur,
                label: 'Whole blur',
                blur: const ClipBlurSettings(
                  mode: ClipBlurMode.full,
                  strength: 12,
                ),
              ),
      ),
      _ActionSpec(
        group: 'Blur',
        label: 'Region',
        tooltip: 'Add a movable privacy blur region',
        icon: Icons.center_focus_strong_rounded,
        active: blur && clip.blur.mode == ClipBlurMode.region,
        onTap: blur
            ? () {
                _setBlurMode(clip, ClipBlurMode.region);
                unawaited(_openBlurSheet(clip));
              }
            : () => _addEffectOverlay(
                anchor: visual ? clip : null,
                kind: TimelineEffectKind.blur,
                label: 'Region blur',
                blur: const ClipBlurSettings(
                  mode: ClipBlurMode.region,
                  strength: 12,
                ),
              ),
      ),
      _ActionSpec(
        group: 'Blur',
        label: 'Settings',
        tooltip: 'Adjust blur mode, strength and region',
        icon: Icons.tune_rounded,
        onTap: blur ? () => _openBlurSheet(clip) : null,
      ),
      _ActionSpec(
        group: 'Blur',
        label: 'Remove',
        tooltip: 'Remove the selected blur overlay',
        icon: Icons.layers_clear_rounded,
        onTap: blur ? () => _deleteClip(clip) : null,
      ),
      _ActionSpec(
        group: 'Motion',
        label: 'Animate',
        tooltip: 'Apply clip entrance and exit animation',
        icon: Icons.auto_awesome_motion_rounded,
        onTap: clip != null && capabilities.canAnimate
            ? () => _openClipAnimationSheetForSelection(clip)
            : null,
      ),
      _ActionSpec(
        group: 'Motion',
        label: 'Transition',
        tooltip: 'Edit the source-clip transition',
        icon: Icons.join_inner_rounded,
        onTap: clip != null && capabilities.canTransition
            ? () => _openTransitionSheet(clip)
            : null,
      ),
      _ActionSpec(
        group: 'Keyframes',
        label: 'Graph',
        tooltip: 'Edit animation curves, timing, and Bézier handles',
        icon: Icons.show_chart_rounded,
        active: clip?.hasKeyframes == true,
        onTap: visual || blur
            ? () => _openKeyframeGraphEditor(
                clip,
                initialProperty: blur
                    ? TimelineKeyframeProperty.blurStrength
                    : TimelineKeyframeProperty.opacity,
              )
            : null,
      ),
      _ActionSpec(
        group: 'Keyframes',
        label: 'Opacity',
        tooltip: 'Add an opacity keyframe at the playhead',
        icon: Icons.opacity_rounded,
        onTap: visual
            ? () => _addSelectedKeyframe(TimelineKeyframeProperty.opacity)
            : null,
      ),
      _ActionSpec(
        group: 'Keyframes',
        label: 'Scale',
        tooltip: 'Add a scale keyframe at the playhead',
        icon: Icons.zoom_in_rounded,
        onTap: visual
            ? () => _addSelectedKeyframe(TimelineKeyframeProperty.scale)
            : null,
      ),
      _ActionSpec(
        group: 'Keyframes',
        label: 'Move X',
        tooltip: 'Add a horizontal-position keyframe',
        icon: Icons.open_with_rounded,
        onTap: visual
            ? () => _addSelectedKeyframe(TimelineKeyframeProperty.positionX)
            : null,
      ),
      _ActionSpec(
        group: 'Keyframes',
        label: 'Move Y',
        tooltip: 'Add a vertical-position keyframe',
        icon: Icons.height_rounded,
        onTap: visual
            ? () => _addSelectedKeyframe(TimelineKeyframeProperty.positionY)
            : null,
      ),
      _ActionSpec(
        group: 'Keyframes',
        label: 'Rotation',
        tooltip: 'Add a rotation keyframe',
        icon: Icons.rotate_right_rounded,
        onTap: visual
            ? () => _addSelectedKeyframe(TimelineKeyframeProperty.rotation)
            : null,
      ),
      _ActionSpec(
        group: 'Keyframes',
        label: 'Blur',
        tooltip: 'Add a blur-strength keyframe',
        icon: Icons.blur_on_rounded,
        onTap: blur
            ? () => _addSelectedKeyframe(TimelineKeyframeProperty.blurStrength)
            : null,
      ),
      _ActionSpec(
        group: 'Keyframes',
        label: 'Clear visual',
        tooltip: 'Clear visual keyframes from the selected clip',
        icon: Icons.delete_sweep_rounded,
        onTap:
            clip?.keyframes.any(
                  (keyframe) =>
                      keyframe.property != TimelineKeyframeProperty.volume,
                ) ==
                true
            ? () => _clearSelectedKeyframes(const {
                TimelineKeyframeProperty.opacity,
                TimelineKeyframeProperty.scale,
                TimelineKeyframeProperty.rotation,
                TimelineKeyframeProperty.positionX,
                TimelineKeyframeProperty.positionY,
                TimelineKeyframeProperty.blurStrength,
              })
            : null,
      ),
      _ActionSpec(
        group: 'Enhance',
        label: clip?.stabilize == true ? 'Stabilized' : 'Stabilize',
        tooltip: 'Stabilize video during final rendering',
        icon: Icons.vibration_rounded,
        active: clip?.stabilize == true,
        onTap: visual && clip.type == TimelineTrackType.video
            ? () => _toggleSelectedClipFlag(
                (current) => current.copyWith(stabilize: !current.stabilize),
                supports: (candidate, _) =>
                    candidate.type == TimelineTrackType.video,
                unsupportedMessage: 'Stabilization requires a video clip.',
              )
            : null,
      ),
      _ActionSpec(
        group: 'Enhance',
        label: clip?.denoise == true ? 'Denoised' : 'Denoise',
        tooltip: 'Reduce visual noise during final rendering',
        icon: Icons.noise_aware_rounded,
        active: clip?.denoise == true,
        onTap: visual
            ? () => _toggleSelectedClipFlag(
                (current) => current.copyWith(denoise: !current.denoise),
                supports: (candidate, _) =>
                    candidate.type == TimelineTrackType.video,
                unsupportedMessage: 'Visual denoise requires a video clip.',
              )
            : null,
      ),
    ];
  }

  List<_ActionSpec> _audioDockActions(
    TimelineClip? clip,
    _SelectionCapabilities capabilities,
  ) {
    final timeline = ref.read(editorProvider).timeline;
    final owner = clip == null ? null : _audioOwnerForClip(timeline, clip);
    final audioClip = owner?.clip;
    final audio =
        audioClip != null &&
        owner != null &&
        !owner.track.isLocked &&
        timeline.clipHasAudio(audioClip) &&
        (audioClip.id != clip?.id || capabilities.canAdjustAudio);
    return [
      _ActionSpec(
        key: const ValueKey('dock_tool_remove_pauses'),
        group: 'Edit',
        label: 'Remove pauses',
        tooltip: 'Find silent stretches and cut them across every track',
        icon: Icons.content_cut_rounded,
        onTap: audio && !audioClip.isReversed && !audioClip.freezeFrame
            ? () => _openRemovePausesSheet(audioClip)
            : null,
      ),
      _ActionSpec(
        key: const ValueKey('dock_tool_beats'),
        group: 'Edit',
        label: 'Beats',
        tooltip: 'Find the beat: add beat markers or cut clips to the music',
        icon: Icons.music_note_rounded,
        onTap: audio && !audioClip.isReversed && !audioClip.freezeFrame
            ? _openBeatDetection
            : null,
      ),
      _ActionSpec(
        group: 'Mix',
        label: 'Mixer',
        tooltip: 'Volume, pan, fades and normalization',
        icon: Icons.tune_rounded,
        onTap: audio ? () => _openAudioControlsSheet(audioClip) : null,
      ),
      _ActionSpec(
        group: 'Effects',
        label: 'Audio FX',
        tooltip: 'Build a non-destructive audio processing chain',
        icon: Icons.multitrack_audio_rounded,
        active:
            audioClip?.effectStack.effects.any(
              (effect) => effect.domain == EditorEffectDomain.audio,
            ) ==
            true,
        onTap: audio
            ? () => _openEffectStackSheet(
                audioClip,
                domain: EditorEffectDomain.audio,
              )
            : null,
      ),
      _ActionSpec(
        group: 'Mix',
        label: audioClip?.audioMix.muted == true ? 'Unmute' : 'Mute',
        tooltip: 'Toggle selected clip audio',
        icon: audioClip?.audioMix.muted == true
            ? Icons.volume_up_rounded
            : Icons.volume_off_rounded,
        active: audioClip?.audioMix.muted == true,
        onTap: audio ? () => _toggleClipMute(audioClip) : null,
      ),
      _ActionSpec(
        group: 'Fades',
        label: 'Fade In',
        tooltip: 'Toggle a 500ms fade in',
        icon: Icons.trending_up_rounded,
        active: (audioClip?.audioMix.fadeInMs ?? 0) > 0,
        onTap: audio ? () => _toggleQuickFade(audioClip, fadeIn: true) : null,
      ),
      _ActionSpec(
        group: 'Fades',
        label: 'Fade Out',
        tooltip: 'Toggle a 500ms fade out',
        icon: Icons.trending_down_rounded,
        active: (audioClip?.audioMix.fadeOutMs ?? 0) > 0,
        onTap: audio ? () => _toggleQuickFade(audioClip, fadeIn: false) : null,
      ),
      _ActionSpec(
        group: 'Fades',
        label: 'Clear',
        tooltip: 'Clear both audio fades',
        icon: Icons.restart_alt_rounded,
        onTap: audio
            ? () => _updateSelectedClipAudioMix(
                audioClip,
                fadeInMs: 0,
                fadeOutMs: 0,
              )
            : null,
      ),
      _ActionSpec(
        group: 'Enhance',
        label: audioClip?.audioMix.normalize == true
            ? 'Raw Level'
            : 'Normalize',
        tooltip: 'Toggle loudness normalization',
        icon: Icons.hearing_rounded,
        active: audioClip?.audioMix.normalize == true,
        onTap: audio ? () => _toggleClipNormalize(audioClip) : null,
      ),
      _ActionSpec(
        group: 'Enhance',
        label: 'Center Pan',
        tooltip: 'Center the stereo pan',
        icon: Icons.swap_horiz_rounded,
        onTap: audio
            ? () => _updateSelectedClipAudioMix(audioClip, pan: 0)
            : null,
      ),
      _ActionSpec(
        group: 'Enhance',
        label: audioClip?.denoise == true ? 'Denoised' : 'Denoise',
        tooltip: 'Reduce audio noise during export',
        icon: Icons.noise_aware_rounded,
        active: audioClip?.denoise == true,
        onTap: audio
            ? () => _updateTimelineClip(
                audioClip,
                (current) => current.copyWith(denoise: !current.denoise),
              )
            : null,
      ),
      _ActionSpec(
        group: 'Enhance',
        label: audioClip?.autoDuck == true ? 'Ducking On' : 'Auto Duck',
        tooltip: 'Lower this clip beneath captions and voice',
        icon: Icons.record_voice_over_rounded,
        active: audioClip?.autoDuck == true,
        onTap: audio
            ? () => _updateTimelineClip(
                audioClip,
                (current) => current.copyWith(autoDuck: !current.autoDuck),
              )
            : null,
      ),
      _ActionSpec(
        group: 'Enhance',
        label: 'Reset Mix',
        tooltip: 'Reset volume, pan, fades and normalization',
        icon: Icons.restart_alt_rounded,
        onTap: audio
            ? () => _updateSelectedClipAudioMix(
                audioClip,
                muted: false,
                volume: 1,
                fadeInMs: 0,
                fadeOutMs: 0,
                fadeInShape: AudioFadeShape.linear,
                fadeOutShape: AudioFadeShape.linear,
                pan: 0,
                normalize: false,
              )
            : null,
      ),
      _ActionSpec(
        group: 'Automation',
        label: 'Graph',
        tooltip: 'Edit volume automation curves and timing',
        icon: Icons.multiline_chart_rounded,
        active:
            audioClip?.keyframes.any(
              (frame) => frame.property == TimelineKeyframeProperty.volume,
            ) ==
            true,
        onTap: audio
            ? () => _openKeyframeGraphEditor(
                audioClip,
                initialProperty: TimelineKeyframeProperty.volume,
              )
            : null,
      ),
      _ActionSpec(
        group: 'Automation',
        label: 'Volume Key',
        tooltip: 'Add a volume keyframe at the playhead',
        icon: Icons.key_rounded,
        onTap: audio
            ? () => _addSelectedKeyframe(
                TimelineKeyframeProperty.volume,
                targetClip: audioClip,
              )
            : null,
      ),
      _ActionSpec(
        group: 'Automation',
        label: 'Clear volume',
        tooltip: 'Clear volume automation from the selected clip',
        icon: Icons.delete_sweep_rounded,
        onTap:
            audioClip?.keyframes.any(
                  (keyframe) =>
                      keyframe.property == TimelineKeyframeProperty.volume,
                ) ==
                true
            ? () => _clearSelectedKeyframes(const {
                TimelineKeyframeProperty.volume,
              }, targetClip: audioClip)
            : null,
      ),
    ];
  }

  List<_ActionSpec> _textDockActions(
    TimelineClip? clip,
    _SelectionCapabilities capabilities,
  ) {
    final textClip = clip?.type == TimelineTrackType.text;
    return [
      _ActionSpec(
        group: 'Create',
        label: 'Add Text',
        tooltip: 'Add and edit a text object on the canvas',
        icon: Icons.title_rounded,
        onTap: _addTextClipAtPlayhead,
      ),
      _ActionSpec(
        group: 'Create',
        label: 'Subtitles',
        tooltip: 'Generate timed subtitles from a video or audio clip',
        icon: Icons.closed_caption_outlined,
        onTap: _handleGenerateSubtitles,
      ),
      _ActionSpec(
        group: 'Create',
        label: 'Edit Text',
        tooltip: 'Edit the selected text object',
        icon: Icons.edit_rounded,
        onTap: textClip && capabilities.canEdit
            ? () => _editTextClip(clip!)
            : null,
      ),
      _ActionSpec(
        key: const ValueKey('dock_tool_read_aloud'),
        group: 'Create',
        label: 'Read aloud',
        tooltip: 'Turn this text into narration with an AI voice',
        icon: Icons.record_voice_over_rounded,
        onTap: textClip
            ? () => _openTextToSpeechSheet(
                initialText: clip!.text ?? clip.label,
                start: clip.startTime,
              )
            : null,
      ),
      _ActionSpec(
        group: 'Captions',
        label: 'Style',
        tooltip: 'Typography, placement and subtitle animation',
        icon: Icons.palette_outlined,
        onTap: () => _openStylePanelSheet(context),
      ),
      _ActionSpec(
        group: 'Captions',
        label: 'Workshop',
        tooltip: 'Find, retime, clean and quality-check captions',
        icon: Icons.fact_check_outlined,
        onTap: _openSubtitleToolsSheet,
      ),
      _ActionSpec(
        key: const ValueKey('dock_tool_transcript'),
        group: 'Captions',
        label: 'Transcript',
        tooltip: 'Edit the video by deleting words from its transcript',
        icon: Icons.notes_rounded,
        onTap: _openTranscriptEditor,
      ),
      _ActionSpec(
        key: const ValueKey('dock_tool_translate_captions'),
        group: 'Captions',
        label: 'Translate',
        tooltip: 'Translate every caption, keeping its timing',
        icon: Icons.translate_rounded,
        onTap: _openTranslateCaptionsSheet,
      ),
      _ActionSpec(
        group: 'Caption Files',
        label: 'Import',
        tooltip: 'Import an SRT or VTT subtitle file',
        icon: Icons.file_upload_rounded,
        onTap: _importSubtitleFile,
      ),
      _ActionSpec(
        group: 'Caption Files',
        label: 'Export SRT',
        tooltip: 'Export subtitles as SRT',
        icon: Icons.subtitles_rounded,
        onTap: () => _exportCaptionSidecar('srt'),
      ),
      _ActionSpec(
        group: 'Caption Files',
        label: 'Export VTT',
        tooltip: 'Export subtitles as VTT',
        icon: Icons.subtitles_outlined,
        onTap: () => _exportCaptionSidecar('vtt'),
      ),
    ];
  }

  List<_ActionSpec> _timelineDockActions(
    EditorState editorState,
    TimelineClip? clip,
    _SelectionCapabilities capabilities,
  ) {
    final timeline = editorState.timeline;
    final workspace = timeline.workspaceSettings;
    final selectedTrack = timeline.tracks
        .where((track) => track.id == editorState.selectedTrackId)
        .firstOrNull;
    final hasTrack = selectedTrack != null;
    final canReorderTrack = selectedTrack?.isReorderable == true;
    final canDuplicateTrack =
        selectedTrack?.isDuplicable == true && !selectedTrack!.isLocked;
    final selectedClips = timeline.tracks
        .expand((track) => track.clips)
        .where(
          (candidate) => editorState.selectedClipIds.contains(candidate.id),
        )
        .toList();
    final selectedGroupId = selectedClips
        .map((candidate) => candidate.groupId)
        .whereType<String>()
        .firstOrNull;
    final selectedCompoundId = selectedClips
        .map((candidate) => candidate.compoundId)
        .whereType<String>()
        .firstOrNull;
    return [
      _ActionSpec(
        group: 'Selection',
        label: 'Select All',
        tooltip: 'Select every clip',
        icon: Icons.select_all_rounded,
        onTap: _selectAllClips,
      ),
      _ActionSpec(
        group: 'Selection',
        label: 'Clear multi',
        tooltip: 'Clear the current multi-selection',
        icon: Icons.deselect_rounded,
        onTap: editorState.selectedClipIds.isNotEmpty
            ? _clearClipMultiSelection
            : null,
      ),
      _ActionSpec(
        key: const ValueKey('dock_tool_sync_audio'),
        group: 'Selection',
        label: 'Sync audio',
        tooltip: 'Line up the selected clips by their sound (multicam)',
        icon: Icons.graphic_eq_rounded,
        onTap: selectedClips.length >= 2 ? _openSyncByAudio : null,
      ),
      _ActionSpec(
        group: 'Selection',
        label: 'Split All',
        tooltip: 'Split every clip crossing the playhead',
        icon: Icons.call_split_rounded,
        onTap: _splitEveryTrackAtPlayhead,
      ),
      _ActionSpec(
        group: 'Selection',
        label: selectedGroupId == null ? 'Group' : 'Ungroup',
        tooltip: selectedGroupId == null
            ? 'Link selected clips for shared effects'
            : 'Remove the selected clip group',
        icon: selectedGroupId == null
            ? Icons.group_work_outlined
            : Icons.workspaces_outline,
        onTap: selectedGroupId != null
            ? () => _ungroupSelection(selectedGroupId)
            : selectedClips.length >= 2
            ? _groupSelection
            : null,
      ),
      _ActionSpec(
        group: 'Selection',
        label: selectedCompoundId == null ? 'Compound' : 'Dissolve',
        tooltip: selectedCompoundId == null
            ? 'Link selected visual clips for shared processing'
            : 'Dissolve the selected compound',
        icon: selectedCompoundId == null
            ? Icons.layers_outlined
            : Icons.layers_clear_outlined,
        onTap: selectedCompoundId != null
            ? () => _dissolveCompoundSelection(selectedCompoundId)
            : selectedClips.length >= 2 &&
                  selectedClips.every(
                    (candidate) => candidate.type.isVisualMedia,
                  )
            ? _compoundSelection
            : null,
      ),
      _ActionSpec(
        group: 'Tracks',
        label: 'Rename',
        tooltip: 'Rename the selected track',
        icon: Icons.edit_outlined,
        onTap: hasTrack ? _renameSelectedTrack : null,
      ),
      _ActionSpec(
        group: 'Tracks',
        label: 'Duplicate',
        tooltip: 'Duplicate the selected track and its clips',
        icon: Icons.library_add_outlined,
        onTap: canDuplicateTrack ? _duplicateSelectedTrack : null,
      ),
      _ActionSpec(
        group: 'Tracks',
        label: 'Move Up',
        tooltip: 'Move the selected layer up',
        icon: Icons.arrow_upward_rounded,
        onTap: canReorderTrack ? () => _moveSelectedTrack(-1) : null,
      ),
      _ActionSpec(
        group: 'Tracks',
        label: 'Move Down',
        tooltip: 'Move the selected layer down',
        icon: Icons.arrow_downward_rounded,
        onTap: canReorderTrack ? () => _moveSelectedTrack(1) : null,
      ),
      _ActionSpec(
        group: 'Tracks',
        label: 'Collapse',
        tooltip: 'Collapse every track',
        icon: Icons.unfold_less_rounded,
        onTap: () =>
            ref.read(editorProvider.notifier).setAllTracks(collapsed: true),
      ),
      _ActionSpec(
        group: 'Tracks',
        label: 'Expand',
        tooltip: 'Expand every track',
        icon: Icons.unfold_more_rounded,
        onTap: () =>
            ref.read(editorProvider.notifier).setAllTracks(collapsed: false),
      ),
      _ActionSpec(
        group: 'Tracks',
        label: 'Lock All',
        tooltip: 'Lock every editable track',
        icon: Icons.lock_rounded,
        onTap: () =>
            ref.read(editorProvider.notifier).setAllTracks(locked: true),
      ),
      _ActionSpec(
        group: 'Tracks',
        label: 'Unlock All',
        tooltip: 'Unlock every track',
        icon: Icons.lock_open_rounded,
        onTap: () =>
            ref.read(editorProvider.notifier).setAllTracks(locked: false),
      ),
      _ActionSpec(
        group: 'Tracks',
        label: 'Mute All',
        tooltip: 'Mute all audio-capable tracks',
        icon: Icons.volume_off_rounded,
        onTap: () =>
            ref.read(editorProvider.notifier).setAllTracks(muted: true),
      ),
      _ActionSpec(
        group: 'Tracks',
        label: 'Unmute All',
        tooltip: 'Restore track audio',
        icon: Icons.volume_up_rounded,
        onTap: () =>
            ref.read(editorProvider.notifier).setAllTracks(muted: false),
      ),
      _ActionSpec(
        group: 'Markers',
        label: 'Beats',
        tooltip: 'Generate a half-second beat grid',
        icon: Icons.music_note_rounded,
        onTap: _generateBeatMarkers,
      ),
      _ActionSpec(
        group: 'Markers',
        label: 'Chapter',
        tooltip: 'Add a chapter marker at the playhead',
        icon: Icons.bookmark_add_outlined,
        onTap: _addChapterMarker,
      ),
      _ActionSpec(
        group: 'Markers',
        label: 'Clear',
        tooltip: 'Remove every marker, beat and chapter',
        icon: Icons.clear_all_rounded,
        onTap: timeline.markers.isNotEmpty ? _clearAllMarkers : null,
      ),
      _ActionSpec(
        group: 'Workspace',
        label: 'Frame Rate',
        tooltip: 'Choose timeline frame rate and snapping',
        icon: Icons.tune_rounded,
        onTap: _chooseProjectFrameRate,
      ),
      _ActionSpec(
        group: 'Workspace',
        label: 'Preview',
        tooltip: 'Choose original or proxy preview media',
        icon: Icons.hd_outlined,
        active: workspace.previewMediaQuality != PreviewMediaQuality.original,
        onTap: _choosePreviewMediaQuality,
      ),
      _ActionSpec(
        group: 'Workspace',
        label: 'Proxies',
        tooltip: 'Build bounded source-media editing proxies',
        icon: Icons.video_settings_outlined,
        onTap: _generateProjectProxies,
      ),
      _ActionSpec(
        key: const ValueKey('dock_tool_framing_guides'),
        group: 'Workspace',
        label: 'Guides',
        tooltip: 'Rule of thirds, centre, safe areas and social safe zone (G)',
        icon: Icons.grid_on_rounded,
        active: FramingGuides.of(timeline).any,
        onTap: _openFramingGuides,
      ),
      _ActionSpec(
        group: 'Workspace',
        label: 'Timecode',
        tooltip: 'Toggle frame-aware ruler labels',
        icon: Icons.access_time_rounded,
        active: workspace.showTimecode,
        onTap: () => _toggleWorkspace(
          (settings) => settings.copyWith(showTimecode: !settings.showTimecode),
        ),
      ),
      _ActionSpec(
        group: 'Workspace',
        label: 'Labels',
        tooltip: 'Toggle clip labels',
        icon: Icons.text_fields_rounded,
        active: workspace.showClipLabels,
        onTap: () => _toggleWorkspace(
          (settings) =>
              settings.copyWith(showClipLabels: !settings.showClipLabels),
        ),
      ),
      _ActionSpec(
        group: 'Workspace',
        label: 'Thumbnails',
        tooltip: 'Toggle timeline thumbnails',
        icon: Icons.photo_library_outlined,
        active: workspace.showThumbnails,
        onTap: () => _toggleWorkspace(
          (settings) =>
              settings.copyWith(showThumbnails: !settings.showThumbnails),
        ),
      ),
      _ActionSpec(
        group: 'Workspace',
        label: 'Waveforms',
        tooltip: 'Toggle audio waveforms',
        icon: Icons.graphic_eq_rounded,
        active: workspace.showWaveforms,
        onTap: () => _toggleWorkspace(
          (settings) =>
              settings.copyWith(showWaveforms: !settings.showWaveforms),
        ),
      ),
      _ActionSpec(
        group: 'Workspace',
        label: 'Keyframes',
        tooltip: 'Toggle keyframe guides',
        icon: Icons.key_rounded,
        active: workspace.showKeyframes,
        onTap: () => _toggleWorkspace(
          (settings) =>
              settings.copyWith(showKeyframes: !settings.showKeyframes),
        ),
      ),
      _ActionSpec(
        group: 'Workspace',
        label: 'Follow',
        tooltip: 'Keep the playhead centered during playback',
        icon: Icons.follow_the_signs_rounded,
        active: workspace.autoFollowPlayhead,
        onTap: () => _toggleWorkspace(
          (settings) => settings.copyWith(
            autoFollowPlayhead: !settings.autoFollowPlayhead,
          ),
        ),
      ),
    ];
  }
}
