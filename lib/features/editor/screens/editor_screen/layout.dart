part of '../editor_screen.dart';

/// Phone, landscape, desktop and fullscreen layouts.
extension _EditorLayout on _EditorScreenState {
  Widget _buildDesktopWorkspace(
    BuildContext context,
    TimelineClip? selectedClip,
  ) {
    final editorState = ref.watch(editorProvider);
    final timeline = editorState.timeline;
    return DesktopWorkspace(
      key: const ValueKey('editor_desktop_workspace'),
      mediaPanel: DesktopMediaPanel(
        key: const ValueKey('editor_desktop_media_panel'),
        timeline: timeline,
        fallbackVideoPath: widget.project.videoPath,
        selectedClip: selectedClip,
        onSelectClip: (clip) =>
            ref.read(editorProvider.notifier).selectClip(clip.id),
        onImport: _importingPool ? null : _importMediaPool,
        importStatus: _mediaImportStatus,
        onInsertAsset: (asset) => _insertPoolAsset(asset),
        onAppendAsset: (asset) => _insertPoolAsset(asset, append: true),
        onRelinkAsset: _relinkPoolAsset,
        onRemoveAsset: _removePoolAsset,
        onReviewAsset: _reviewPoolAsset,
        onDiscover: _openDiscoverSheet,
        onOpenEffects: () {
          final clip = _selectedClipFromState(ref.read(editorProvider));
          if (clip == null) return;
          final domain = clip.supportsVisualEffects
              ? EditorEffectDomain.visual
              : EditorEffectDomain.audio;
          unawaited(_openEffectStackSheet(clip, domain: domain));
        },
        onOpenCaptions: _openCaptionsWorkflow,
        onOpenStudio: _openStudioTools,
      ),
      viewer: _buildVideoPreview(desktopMode: true),
      inspectorPanel: _buildDesktopInspector(selectedClip),
      timeline: _buildTimelinePanel(desktopMode: true),
      statusFooter: _buildDesktopStatusFooter(selectedClip),
      preferencesStore: DesktopWorkspacePreferencesStore(),
    );
  }

  Widget _buildDesktopStatusFooter(TimelineClip? selectedClip) {
    final position = ref.watch(
      playbackProvider.select((state) => state.position),
    );
    final timeline = ref.watch(editorProvider).timeline;
    final stateLabel = _localSaveError != null
        ? 'Save failed'
        : _isSavingProject
        ? 'Saving locally…'
        : _hasUnsavedLocalChanges
        ? 'Unsaved changes'
        : 'Saved locally';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: const BoxDecoration(
        color: kSurface,
        border: Border(top: BorderSide(color: kBorder)),
      ),
      child: Row(
        children: [
          Icon(
            _localSaveError != null
                ? Icons.error_outline_rounded
                : Icons.circle,
            size: 10,
            color: _localSaveError != null ? kError : kSuccess,
          ),
          const SizedBox(width: 6),
          Text(
            stateLabel,
            style: const TextStyle(
              color: kTextSecondary,
              fontSize: 9,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Spacer(),
          if (selectedClip != null)
            Flexible(
              child: Text(
                selectedClip.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: const TextStyle(color: kTextTertiary, fontSize: 9),
              ),
            ),
          const SizedBox(width: 14),
          Text(
            '${_formatDesktopTime(position, timeline.workspaceSettings.frameRate)} / ${_formatDesktopTime(timeline.duration, timeline.workspaceSettings.frameRate)}',
            style: const TextStyle(
              color: kTextSecondary,
              fontSize: 9,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  String _formatDesktopTime(Duration value, int frameRate) {
    final minutes = value.inMinutes;
    final seconds = value.inSeconds % 60;
    final safeFrameRate = frameRate.clamp(1, 120);
    final frames =
        ((value.inMicroseconds % Duration.microsecondsPerSecond) *
                safeFrameRate /
                Duration.microsecondsPerSecond)
            .floor();
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}:${frames.toString().padLeft(2, '0')}';
  }

  Widget _buildDesktopInspector(TimelineClip? selectedClip) {
    final editorState = ref.watch(editorProvider);
    final position = ref.watch(
      playbackProvider.select((state) => state.position),
    );
    final track = _trackForClip(selectedClip, editorState);
    final capabilities = _selectionCapabilitiesFor(editorState, selectedClip);
    final canEdit = capabilities.canEdit;
    final canVisual = capabilities.canVisualEffects;
    final canAudio = capabilities.canAdjustAudio;
    return DesktopInspectorPanel(
      key: ValueKey('editor_desktop_inspector_${selectedClip?.id ?? 'none'}'),
      clip: selectedClip,
      track: track,
      playheadPosition: position,
      canEdit: canEdit,
      canAdjustAudio: canAudio,
      canOpenEffects: canVisual || canAudio,
      canAnimate: capabilities.canAnimate,
      canOpenTiming: selectedClip?.supportsSourceTiming == true,
      canEditCaptions: selectedClip?.type == TimelineTrackType.subtitle,
      onTransformChanged: selectedClip == null
          ? null
          : (mapper, recordHistory) => _updateDesktopTransform(
              selectedClip,
              mapper,
              recordHistory: recordHistory,
            ),
      onTransformGestureStart: canEdit
          ? () => ref.read(editorProvider.notifier).beginTimelineGestureEdit()
          : null,
      onTransformGestureEnd: canEdit
          ? () => ref.read(editorProvider.notifier).endTimelineGestureEdit()
          : null,
      onVolumeChanged: selectedClip == null || !canAudio
          ? null
          : (volume, recordHistory) =>
                _updateDesktopVolume(selectedClip, volume, recordHistory),
      onVolumeGestureStart: canAudio
          ? () => ref.read(editorProvider.notifier).beginTimelineGestureEdit()
          : null,
      onVolumeGestureEnd: canAudio
          ? () => ref.read(editorProvider.notifier).endTimelineGestureEdit()
          : null,
      onFitModeChanged: selectedClip != null && canEdit
          ? (fit) => _setClipFit(selectedClip, fit)
          : null,
      onToggleFlipX: selectedClip != null && canEdit
          ? () => _updateDesktopTransform(
              selectedClip,
              (current) => current.copyWith(flipX: !current.flipX),
            )
          : null,
      onToggleFlipY: selectedClip != null && canEdit
          ? () => _updateDesktopTransform(
              selectedClip,
              (current) => current.copyWith(flipY: !current.flipY),
            )
          : null,
      onResetTransform: selectedClip != null && canEdit
          ? () => _resetDesktopTransform(selectedClip)
          : null,
      onOpenEffects: selectedClip == null
          ? null
          : () => unawaited(
              _openEffectStackSheet(
                selectedClip,
                domain: canVisual
                    ? EditorEffectDomain.visual
                    : EditorEffectDomain.audio,
              ),
            ),
      onOpenAnimation: selectedClip == null
          ? null
          : () => unawaited(_openClipAnimationSheetForSelection(selectedClip)),
      onOpenTiming: selectedClip == null
          ? null
          : () => unawaited(_openTimingSheet(selectedClip)),
      onOpenAudio: selectedClip == null
          ? null
          : () => unawaited(_openAudioControlsSheet(selectedClip)),
      onOpenCaptions: _openCaptionsWorkflow,
      onEditText: selectedClip == null
          ? null
          : () => unawaited(_editTextClip(selectedClip)),
      onToggleMute: selectedClip == null
          ? null
          : () => _toggleClipMute(selectedClip),
      onToggleEnabled: selectedClip == null
          ? null
          : (value) => _updateTimelineClip(
              selectedClip,
              (current) => current.copyWith(enabled: value),
            ),
      onDuplicate: selectedClip == null
          ? null
          : () => _duplicateClip(selectedClip),
      onDelete: selectedClip == null
          ? null
          : () => unawaited(_deleteClip(selectedClip)),
      onSetNote: selectedClip == null
          ? null
          : () => unawaited(_setSelectedClipNote()),
      onBlendModeChanged: selectedClip == null || !canEdit
          ? null
          : (mode) => _updateTimelineClip(
              selectedClip,
              (current) => current.copyWith(blendMode: mode),
            ),
    );
  }

  void _updateDesktopTransform(
    TimelineClip clip,
    TimelineTransform Function(TimelineTransform current) mapper, {
    bool recordHistory = true,
  }) {
    final liveClip = _clipById(clip.id, ref.read(editorProvider));
    if (liveClip == null) return;
    ref
        .read(editorProvider.notifier)
        .updateClipTransformAt(
          clipId: liveClip.id,
          absolutePosition: ref.read(playbackProvider).position,
          mapper: mapper,
          recordHistory: recordHistory,
        );
  }

  void _updateDesktopVolume(
    TimelineClip clip,
    double volume,
    bool recordHistory,
  ) {
    final editorState = ref.read(editorProvider);
    final liveClip = _clipById(clip.id, editorState) ?? clip;
    final owner = _audioOwnerForClip(editorState.timeline, liveClip);
    if (owner == null || owner.track.isLocked) return;
    ref
        .read(editorProvider.notifier)
        .updateClipVolumeAt(
          clipId: owner.clip.id,
          absolutePosition: ref.read(playbackProvider).position,
          volume: volume,
          recordHistory: recordHistory,
        );
  }

  void _resetDesktopTransform(TimelineClip clip) {
    _updateDesktopTransform(clip, (_) => const TimelineTransform());
    _updateTimelineClip(
      clip,
      (current) => current.copyWith(
        crop: const ClipCropSettings(),
        fitMode: current.type == TimelineTrackType.video
            ? ClipFitMode.cover
            : ClipFitMode.contain,
      ),
    );
  }

  Widget _buildPortrait(BuildContext context, TimelineClip? selectedClip) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final actionBarHeight = _editorDockHeightFor(context);
        final workspaceHeight = math.max(
          0.0,
          constraints.maxHeight - actionBarHeight,
        );
        final minimumTimelineHeight = math.min(230.0, workspaceHeight * 0.55);
        final availablePreviewHeight = math.max(
          0.0,
          workspaceHeight - minimumTimelineHeight,
        );
        final minimumPreviewHeight = math.min(190.0, availablePreviewHeight);
        final maximumPreviewHeight = math.min(420.0, availablePreviewHeight);
        final previewHeight = (workspaceHeight * 0.43)
            .clamp(minimumPreviewHeight, maximumPreviewHeight)
            .toDouble();

        return Column(
          children: [
            SizedBox(height: previewHeight, child: _buildVideoPreview()),
            Expanded(child: _buildTimelinePanel()),
            _buildBottomQuickActions(context, selectedClip),
          ],
        );
      },
    );
  }

  Widget _buildLandscape(BuildContext context, TimelineClip? selectedClip) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final actionBarHeight = _editorDockHeightFor(context);
        final workspaceHeight = math.max(
          0.0,
          constraints.maxHeight - actionBarHeight,
        );
        final useSideBySideWorkspace = constraints.maxHeight < 560;

        final workspace = useSideBySideWorkspace
            ? Row(
                children: [
                  Expanded(flex: 5, child: _buildVideoPreview()),
                  const VerticalDivider(width: 1, thickness: 1, color: kBorder),
                  Expanded(flex: 6, child: _buildTimelinePanel()),
                ],
              )
            : _buildTallLandscapeWorkspace(workspaceHeight);

        return Column(
          children: [
            Expanded(child: workspace),
            _buildBottomQuickActions(context, selectedClip),
          ],
        );
      },
    );
  }

  Widget _buildTallLandscapeWorkspace(double workspaceHeight) {
    final minimumTimelineHeight = math.min(300.0, workspaceHeight * 0.48);
    final availablePreviewHeight = math.max(
      0.0,
      workspaceHeight - minimumTimelineHeight,
    );
    final minimumPreviewHeight = math.min(230.0, availablePreviewHeight);
    final maximumPreviewHeight = math.min(420.0, availablePreviewHeight);
    final previewHeight = (workspaceHeight * 0.48)
        .clamp(minimumPreviewHeight, maximumPreviewHeight)
        .toDouble();

    return Column(
      children: [
        SizedBox(height: previewHeight, child: _buildVideoPreview()),
        Expanded(child: _buildTimelinePanel()),
      ],
    );
  }

  Widget _buildVideoPreview({bool desktopMode = false}) {
    return VideoPreviewPanel(
      key: _previewKey,
      videoPath: widget.project.videoPath,
      targetAspectRatio: _selectedAspectRatioValue,
      desktopMode: desktopMode,
      onFullscreenToggle: () => _setPreviewFullscreen(true),
      onRelinkRequested: _relinkClipSource,
    );
  }

  Widget _buildTimelinePanel({bool desktopMode = false}) {
    return TimelinePanel(
      desktopMode: desktopMode,
      controller: _timelineCommandController,
      onEditRequested: _openSubtitleTextEditor,
      onTextClipEditRequested: _editTextClip,
      onTransitionRequested: _openTransitionSheet,
      onOverlayAddRequested: _openOverlayAddSheet,
      onTextAddRequested: _openTextAddSheet,
      onAudioAddRequested: _openAudioAddSheet,
      onMainVideoAddRequested: _pickBaseMedia,
      onReplaceMediaRequested: _replaceClipMedia,
    );
  }

  Widget _buildFullscreenPreview() {
    return ColoredBox(
      color: Colors.black,
      child: SafeArea(
        child: VideoPreviewPanel(
          key: _previewKey,
          videoPath: widget.project.videoPath,
          targetAspectRatio: _selectedAspectRatioValue,
          isFullscreen: true,
          desktopMode: isDesktopPlatform,
          onFullscreenToggle: () => _setPreviewFullscreen(false),
          onRelinkRequested: _relinkClipSource,
        ),
      ),
    );
  }

  void _setPreviewFullscreen(bool fullscreen) {
    if (_isPreviewFullscreen == fullscreen || !mounted) return;
    _rebuild(() => _isPreviewFullscreen = fullscreen);
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        fullscreen ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      ),
    );
  }

  _CanvasAspectRatio _canvasAspectRatioFromPreset(
    CanvasAspectRatioPreset preset,
  ) {
    return switch (preset) {
      CanvasAspectRatioPreset.original => _CanvasAspectRatio.original,
      CanvasAspectRatioPreset.ratio16x9 => _CanvasAspectRatio.ratio16x9,
      CanvasAspectRatioPreset.ratio9x16 => _CanvasAspectRatio.ratio9x16,
      CanvasAspectRatioPreset.ratio1x1 => _CanvasAspectRatio.ratio1x1,
      CanvasAspectRatioPreset.ratio4x5 => _CanvasAspectRatio.ratio4x5,
    };
  }

  double? get _selectedAspectRatioValue {
    switch (_canvasAspectRatio) {
      case _CanvasAspectRatio.original:
        return null;
      case _CanvasAspectRatio.ratio16x9:
        return 16 / 9;
      case _CanvasAspectRatio.ratio9x16:
        return 9 / 16;
      case _CanvasAspectRatio.ratio1x1:
        return 1;
      case _CanvasAspectRatio.ratio4x5:
        return 4 / 5;
    }
  }

  String get _selectedAspectRatioLabel => switch (_canvasAspectRatio) {
    _CanvasAspectRatio.original => 'Original',
    _CanvasAspectRatio.ratio16x9 => '16:9',
    _CanvasAspectRatio.ratio9x16 => '9:16',
    _CanvasAspectRatio.ratio1x1 => '1:1',
    _CanvasAspectRatio.ratio4x5 => '4:5',
  };
}
