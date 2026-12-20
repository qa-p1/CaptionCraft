part of '../editor_screen.dart';

/// The bottom dock: categories and their tools.
extension _EditorDock on _EditorScreenState {
  _SelectionCapabilities _selectionCapabilitiesFor(
    EditorState editorState,
    TimelineClip? selectedClip,
  ) {
    final selectedTrack = _trackForClip(selectedClip, editorState);
    final canEdit =
        selectedClip != null &&
        selectedTrack != null &&
        !selectedTrack.isLocked;
    final canVisualEffects = canEdit && selectedClip.supportsVisualEffects;
    final canAnimate = canEdit && selectedClip.supportsClipAnimation;
    final canTransition =
        canEdit &&
        selectedTrack.section == TimelineTrackSection.baseVideo &&
        selectedClip.type == TimelineTrackType.video;
    final canAdjustAudio =
        canEdit && editorState.timeline.clipHasAudio(selectedClip);
    final canChangeLayer =
        canEdit && selectedTrack.section == TimelineTrackSection.overlay;
    final canArrange =
        canEdit && selectedClip.type != TimelineTrackType.subtitle;
    final isFilterEffect =
        canEdit &&
        selectedClip.type == TimelineTrackType.effect &&
        selectedClip.effectKind == TimelineEffectKind.filter;
    final isBlurEffect =
        canEdit &&
        selectedClip.type == TimelineTrackType.effect &&
        selectedClip.effectKind == TimelineEffectKind.blur;

    return _SelectionCapabilities(
      canEdit: canEdit,
      canAdjustAudio: canAdjustAudio,
      canVisualEffects: canVisualEffects,
      canAnimate: canAnimate,
      canTransition: canTransition,
      canArrange: canArrange,
      canChangeLayer: canChangeLayer,
      isFilterEffect: isFilterEffect,
      isBlurEffect: isBlurEffect,
    );
  }

  Widget _buildBottomQuickActions(
    BuildContext context,
    TimelineClip? selectedClip,
  ) {
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final editorState = ref.read(editorProvider);
    final capabilities = _selectionCapabilitiesFor(editorState, selectedClip);
    if (_dockSelectionId != selectedClip?.id) {
      _dockSelectionId = selectedClip?.id;
      _dockCategory = null;
    }
    final category = _dockCategory;
    final actions = category == null
        ? _primaryDockActions(editorState, selectedClip, capabilities)
        : <_ActionSpec>[
            _ActionSpec(
              key: const ValueKey('dock_back'),
              group: category,
              label: 'Back',
              tooltip: 'Back to editing tools',
              icon: Icons.arrow_back_rounded,
              onTap: () => _rebuild(() => _dockCategory = null),
            ),
            ..._categoryActions(
              category,
              editorState,
              selectedClip,
              capabilities,
            ),
          ];

    return Container(
      key: const ValueKey('editor_tool_dock'),
      height: _EditorScreenState._editorDockContentHeight + bottomInset,
      padding: EdgeInsets.fromLTRB(8, 7, 8, 7 + bottomInset),
      decoration: BoxDecoration(
        color: kSurface,
        border: const Border(top: BorderSide(color: kBorder)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 14,
            offset: const Offset(0, -5),
          ),
        ],
      ),
      child: Row(
        children: [
          if (category != null) ...[
            _buildQuickActionButton(
              key: const ValueKey('dock_back'),
              width: 56,
              tooltip: 'Back to editing tools',
              icon: Icons.arrow_back_rounded,
              label: 'Back',
              onTap: () => _rebuild(
                () => _dockCategory =
                    const {
                      'Selection',
                      'Tracks',
                      'Markers',
                      'Workspace',
                    }.contains(category)
                    ? 'Timeline'
                    : const {'Color', 'LUTs', 'Blur'}.contains(category)
                    ? 'Visual'
                    : category == 'Fades'
                    ? 'Audio'
                    : null,
              ),
            ),
            const VerticalDivider(width: 12, color: kBorder),
          ],
          Expanded(
            child: _buildActionScroller(
              key: ValueKey('editor_tools_${category ?? 'root'}'),
              actions: category == null ? actions : actions.skip(1).toList(),
            ),
          ),
        ],
      ),
    );
  }

  _ActionSpec _category(String name, IconData icon, {String? key}) =>
      _ActionSpec(
        key: ValueKey('dock_primary_${key ?? name.toLowerCase()}'),
        group: name,
        label: name,
        tooltip: 'Open $name tools',
        icon: icon,
        onTap: () => _rebuild(() => _dockCategory = name),
      );

  List<_ActionSpec> _primaryDockActions(
    EditorState state,
    TimelineClip? clip,
    _SelectionCapabilities capabilities,
  ) {
    final clipActions = _clipDockActions(clip, capabilities);
    final visual = _visualDockActions(clip, capabilities);
    _ActionSpec pick(List<_ActionSpec> actions, String label, String key) =>
        actions
            .firstWhere((a) => a.label == label)
            .copyWith(key: ValueKey('dock_primary_$key'));
    final captions = _ActionSpec(
      key: const ValueKey('dock_primary_subtitles'),
      group: 'Captions',
      label: 'Captions',
      tooltip: 'Generate or style captions for a source',
      icon: Icons.closed_caption_outlined,
      onTap: _openCaptionsWorkflow,
    );
    final studio = _ActionSpec(
      key: const ValueKey('dock_primary_studio_tools'),
      group: 'Studio',
      label: 'Studio',
      tooltip: 'Pro tools: transcript, beats, scenes, layouts, sync',
      icon: Icons.auto_awesome_motion_rounded,
      onTap: _openStudioTools,
    );
    final timeline = _category('Timeline', Icons.view_timeline_rounded);
    if (clip == null) {
      return [
        _ActionSpec(
          key: const ValueKey('dock_primary_media'),
          group: 'Media',
          label: 'Media',
          tooltip: 'Add videos, photos, stickers or web media',
          icon: Icons.add_photo_alternate_outlined,
          onTap: _openMediaAddSheet,
        ),
        studio,
        _ActionSpec(
          key: const ValueKey('dock_primary_add_audio'),
          group: 'Audio',
          label: 'Audio',
          tooltip: 'Add music, sound effects or a voiceover',
          icon: Icons.music_note_rounded,
          onTap: _openAudioAddSheet,
        ),
        pick(
          _textDockActions(clip, capabilities),
          'Add Text',
          'add_text',
        ).copyWith(label: 'Text'),
        captions,
        _ActionSpec(
          key: const ValueKey('dock_primary_elements'),
          group: 'Media',
          label: 'Stickers',
          tooltip: 'GIFs, stickers and stock media',
          icon: Icons.emoji_emotions_outlined,
          onTap: _openElementsLibrarySheet,
        ),
        _category(
          'Visual',
          Icons.auto_fix_high_rounded,
        ).copyWith(label: 'Effects'),
        _ActionSpec(
          key: const ValueKey('dock_primary_studio'),
          group: 'Studio',
          label: 'Caption Lab',
          tooltip: 'Clean up, retime and polish captions',
          icon: Icons.auto_awesome_rounded,
          onTap: _openCreatorLab,
        ),
        _ActionSpec(
          key: const ValueKey('dock_primary_canvas_root'),
          group: 'Canvas',
          label: 'Canvas',
          tooltip: 'Aspect ratio and background',
          icon: Icons.crop_rounded,
          onTap: _openCanvasSettingsSheet,
        ),
        timeline,
      ];
    }
    if (clip.type == TimelineTrackType.subtitle) {
      final entry = clip.toSubtitleEntry();
      return [
        // Fixing a word is the most common caption edit, so it leads.
        _ActionSpec(
          key: const ValueKey('dock_primary_edit_caption'),
          group: 'Captions',
          label: 'Edit text',
          tooltip: 'Fix the words of this caption',
          icon: Icons.edit_note_rounded,
          onTap: entry == null ? null : () => _openSubtitleTextEditor(entry),
        ),
        captions.copyWith(
          label: 'Style',
          tooltip: 'Font, colour and animation for this caption track',
          icon: Icons.palette_outlined,
        ),
        pick(clipActions, 'Split', 'split'),
        _category('Arrange', Icons.layers_outlined),
        pick(clipActions, 'Delete', 'delete'),
        studio,
        timeline,
      ];
    }
    return [
      pick(clipActions, 'Split', 'split'),
      if (clip.type == TimelineTrackType.text)
        pick(_textDockActions(clip, capabilities), 'Edit Text', 'edit_text'),
      if (clip.supportsSourceTiming)
        _category('Timing', Icons.av_timer_rounded),
      if (clip.supportsVisualEffects) ...[
        _category('Transform', Icons.open_with_rounded),
        _category('Visual', Icons.auto_fix_high_rounded),
        pick(visual, 'Chroma Key', 'chroma'),
        pick(visual, 'Animate', 'animation'),
      ],
      if (capabilities.canAdjustAudio)
        _category('Audio', Icons.graphic_eq_rounded),
      if (_clipCanUseStateKeyframes(state.timeline, clip))
        _category('Keyframe', Icons.diamond_outlined, key: 'keyframe'),
      if (state.timeline.clipHasAudio(clip)) captions,
      _category('Arrange', Icons.layers_outlined),
      pick(clipActions, 'Delete', 'delete'),
      studio,
      timeline,
    ];
  }

  List<_ActionSpec> _categoryActions(
    String category,
    EditorState state,
    TimelineClip? clip,
    _SelectionCapabilities capabilities,
  ) {
    final clips = _clipDockActions(clip, capabilities);
    final visual = _visualDockActions(clip, capabilities);
    return switch (category) {
      'Keyframe' => _keyframeDockActions(state, clip, capabilities),
      'Timing' =>
        clips
            .where(
              (a) =>
                  (a.group == 'Timing' || a.group == 'Precision') &&
                  a.label != 'Split',
            )
            .toList(),
      'Transform' => clips.where((a) => a.group == 'Transform').toList(),
      'Arrange' =>
        clips
            .where(
              (a) =>
                  (a.group == 'Arrange' || a.group == 'Attributes') &&
                  a.label != 'Delete',
            )
            .toList(),
      'Visual' => [
        ...visual.where((a) => a.group == 'Stack'),
        _category('Color', Icons.palette_outlined),
        _category('LUTs', Icons.filter_frames_rounded),
        _category('Blur', Icons.blur_on_rounded),
        ...visual.where((a) => a.label == 'Transition' || a.group == 'Enhance'),
      ],
      'Color' ||
      'LUTs' ||
      'Blur' => visual.where((a) => a.group == category).toList(),
      'Audio' =>
        _audioDockActions(clip, capabilities)
            .where(
              (a) =>
                  a.label == 'Beats' ||
                  a.label == 'Mixer' ||
                  a.label == 'Audio FX' ||
                  a.label == 'Denoise' ||
                  a.label == 'Denoised',
            )
            .toList(),
      'Caption tools' =>
        _textDockActions(clip, capabilities)
            .where(
              (a) =>
                  a.label != 'Add Text' &&
                  a.label != 'Edit Text' &&
                  a.label != 'Subtitles',
            )
            .toList(),
      'Timeline' => [
        _category('Selection', Icons.select_all_rounded),
        _category('Tracks', Icons.layers_outlined),
        _category('Markers', Icons.bookmark_border_rounded),
        _category('Workspace', Icons.tune_rounded),
      ],
      _ =>
        _timelineDockActions(state, clip, capabilities)
            .where(
              (a) =>
                  a.group == category &&
                  !(category == 'Workspace' &&
                      const {
                        'Thumbnails',
                        'Waveforms',
                        'Keyframes',
                        'Follow',
                      }.contains(a.label)),
            )
            .toList(),
    };
  }

  double _editorDockHeightFor(BuildContext context) {
    return _EditorScreenState._editorDockContentHeight +
        MediaQuery.viewPaddingOf(context).bottom;
  }

  void _clearClipMultiSelection() {
    final primaryClipId = ref.read(editorProvider).selectedClipId;
    final notifier = ref.read(editorProvider.notifier);
    notifier.clearClipSelection();
    if (primaryClipId != null) notifier.selectClip(primaryClipId);
  }

  void _groupSelection() {
    final ids = ref.read(editorProvider).selectedClipIds;
    final groupId = ref.read(editorProvider.notifier).createGroup(ids);
    if (groupId == null) {
      SnackBarHelper.showError(
        context,
        'Select at least two editable clips to create a group.',
      );
      return;
    }
    SnackBarHelper.showSuccess(context, 'Clip group created');
  }

  void _ungroupSelection(String groupId) {
    final removed = ref.read(editorProvider.notifier).ungroup(groupId);
    if (removed) SnackBarHelper.showSuccess(context, 'Clip group removed');
  }

  void _compoundSelection() {
    final ids = ref.read(editorProvider).selectedClipIds;
    final compoundId = ref
        .read(editorProvider.notifier)
        .createCompoundClip(ids);
    if (compoundId == null) {
      SnackBarHelper.showError(
        context,
        'Select at least two editable visual clips.',
      );
      return;
    }
    SnackBarHelper.showSuccess(context, 'Compound selection created');
  }

  void _dissolveCompoundSelection(String compoundId) {
    final removed = ref
        .read(editorProvider.notifier)
        .dissolveCompoundClip(compoundId);
    if (removed) SnackBarHelper.showSuccess(context, 'Compound dissolved');
  }

  Future<void> _exportCaptionSidecar(String format) async {
    if (ref.read(subtitleProvider).entries.isEmpty) {
      SnackBarHelper.showInfo(context, 'No subtitles to export');
      return;
    }
    await _exportSubtitleFile(format);
  }

  Widget _buildActionScroller({
    required Key key,
    required List<_ActionSpec> actions,
    bool spread = false,
  }) {
    return LayoutBuilder(
      key: key,
      builder: (context, constraints) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: Row(
              mainAxisAlignment: spread
                  ? MainAxisAlignment.spaceAround
                  : MainAxisAlignment.start,
              children: [
                for (var index = 0; index < actions.length; index++) ...[
                  _buildQuickActionButton(
                    key: actions[index].key ?? _dockToolKey(actions, index),
                    width: actions[index].width ?? 64,
                    tooltip: actions[index].tooltip,
                    icon: actions[index].icon,
                    label: actions[index].label,
                    active: actions[index].active,
                    destructive: actions[index].destructive,
                    onTap: actions[index].onTap,
                  ),
                  if (!spread && index != actions.length - 1)
                    const SizedBox(width: 4),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  ValueKey<String> _dockToolKey(List<_ActionSpec> actions, int index) {
    final action = actions[index];
    final normalizedLabel = action.label.toLowerCase().replaceAll(' ', '_');
    final duplicateLabel =
        actions.where((candidate) => candidate.label == action.label).length >
        1;
    final qualifier = duplicateLabel
        ? '${action.group.toLowerCase().replaceAll(' ', '_')}_'
        : '';
    return ValueKey('dock_tool_$qualifier$normalizedLabel');
  }
}
