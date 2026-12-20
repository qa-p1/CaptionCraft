part of '../editor_screen.dart';

/// The guides that G hid, per editor, so the next G brings them back.
final _hiddenFramingGuides = Expando<FramingGuides>('hiddenFramingGuides');

/// Studio tools: split-screen and picture-in-picture layouts, framing guides
/// over the preview, and colour labels for clips.
extension _EditorStudioLayoutsGuides on _EditorScreenState {
  /// Arranges the selected visual clips (2 to 4, playing at the same time)
  /// in a split-screen or picture-in-picture layout, as one undoable edit.
  Future<void> _openLayoutTemplates() async {
    final editorState = ref.read(editorProvider);
    final selectedIds = {
      ...editorState.selectedClipIds,
      ?editorState.selectedClipId,
    };
    final timeline = editorState.timeline;
    final clips = LayoutTemplates.slotOrder(timeline, selectedIds);
    if (clips.length < 2) {
      SnackBarHelper.showError(
        context,
        'Select 2 to 4 video or photo clips that play at the same time.',
      );
      return;
    }
    final nonVisual = clips.where((clip) => !clip.type.isVisualMedia);
    if (nonVisual.isNotEmpty) {
      SnackBarHelper.showError(
        context,
        'Layouts arrange video, photo, GIF and sticker clips. '
        'Deselect "${nonVisual.first.label}".',
      );
      return;
    }
    ref
        .read(playbackProvider.notifier)
        .requestTransport(PlaybackTransportCommand.pause);
    final canvasAspect = await _layoutCanvasAspect(timeline);
    final sourceAspects = <String, double>{};
    for (final clip in clips) {
      final aspect = await _layoutSourceAspect(timeline, clip);
      if (aspect != null) sourceAspects[clip.id] = aspect;
    }
    if (!mounted) return;
    final unknown = clips.where((clip) => !sourceAspects.containsKey(clip.id));
    if (unknown.isNotEmpty) {
      SnackBarHelper.showError(
        context,
        'The size of "${unknown.first.label}" could not be read. '
        'Relink its media and try again.',
      );
      return;
    }
    final clipIds = [for (final clip in clips) clip.id];
    final applied = await showModalBottomSheet<LayoutTemplate>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.3),
      builder: (_) => LayoutTemplatesSheet(
        clipLabels: [for (final clip in clips) clip.label],
        canvasAspect: canvasAspect,
        onApply: (template, gap, reverseOrder) {
          final result = LayoutTemplates.apply(
            ref.read(editorProvider).timeline,
            clipIds: clipIds,
            template: template,
            gap: gap,
            canvasAspect: canvasAspect,
            sourceAspects: sourceAspects,
            reverseOrder: reverseOrder,
          );
          final next = result.timeline;
          if (next == null) return result.error ?? 'Nothing was arranged.';
          ref.read(editorProvider.notifier).setTimeline(next);
          return null;
        },
      ),
    );
    if (!mounted || applied == null) return;
    SnackBarHelper.showSuccess(context, 'Arranged as ${applied.label}');
  }

  /// The project canvas shape (width / height), as export resolves it.
  Future<double> _layoutCanvasAspect(EditorTimeline timeline) async {
    final canvas = timeline.canvasSettings;
    final customWidth = canvas.customWidth;
    final customHeight = canvas.customHeight;
    if (customWidth != null &&
        customHeight != null &&
        customWidth > 0 &&
        customHeight > 0) {
      return customWidth / customHeight;
    }
    switch (canvas.aspectRatioPreset) {
      case CanvasAspectRatioPreset.ratio16x9:
        return 16 / 9;
      case CanvasAspectRatioPreset.ratio9x16:
        return 9 / 16;
      case CanvasAspectRatioPreset.ratio1x1:
        return 1;
      case CanvasAspectRatioPreset.ratio4x5:
        return 4 / 5;
      case CanvasAspectRatioPreset.original:
        // Export sizes an "Original" canvas from the earliest visible
        // visual clip.
        final first = timeline.tracks
            .where((track) => track.isVisualLayer && !track.isHidden)
            .expand((track) => track.clips)
            .where(
              (clip) =>
                  clip.enabled &&
                  clip.type.isVisualMedia &&
                  clip.endTime > clip.startTime,
            )
            .fold<TimelineClip?>(
              null,
              (best, clip) =>
                  best == null || clip.startTime < best.startTime ? clip : best,
            );
        if (first != null) {
          final aspect = await _layoutSourceAspect(timeline, first);
          if (aspect != null) return aspect;
        }
        return 16 / 9;
    }
  }

  /// Width / height of a clip's media, from its metadata or a probe.
  Future<double?> _layoutSourceAspect(
    EditorTimeline timeline,
    TimelineClip clip,
  ) async {
    final asset = timeline.assetForClip(clip);
    var width = (asset?.metadata['width'] as num?)?.toDouble() ?? 0;
    var height = (asset?.metadata['height'] as num?)?.toDouble() ?? 0;
    if (width > 0 && height > 0) return width / height;
    final sourcePath = asset?.sourcePath?.trim();
    if (sourcePath == null ||
        sourcePath.isEmpty ||
        !await File(sourcePath).exists()) {
      return null;
    }
    try {
      final info = await FFmpegService.getMediaInfo(sourcePath);
      width = (info['width'] as num?)?.toDouble() ?? 0;
      height = (info['height'] as num?)?.toDouble() ?? 0;
    } catch (_) {
      return null;
    }
    return width > 0 && height > 0 ? width / height : null;
  }

  /// Opens the guides picker: rule of thirds, centre cross, title/action
  /// safe and the social safe zone. Changes show live in the preview.
  Future<void> _openFramingGuides() async {
    final timeline = ref.read(editorProvider).timeline;
    final canvasAspect = await _layoutCanvasAspect(timeline);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.2),
      builder: (_) => FramingGuidesSheet(
        initial: FramingGuides.of(ref.read(editorProvider).timeline),
        canvasAspect: canvasAspect,
        onChanged: (guides) {
          _hiddenFramingGuides[this] = null;
          _setFramingGuides(guides);
        },
      ),
    );
  }

  /// Hides every guide, or brings back the ones it hid (thirds and safe
  /// areas the first time).
  void _toggleFramingGuides() {
    final current = FramingGuides.of(ref.read(editorProvider).timeline);
    if (current.any) {
      _hiddenFramingGuides[this] = current;
      _setFramingGuides(const FramingGuides());
      return;
    }
    final restored =
        _hiddenFramingGuides[this] ??
        const FramingGuides(grid: true, gridDivisions: 3, safeAreas: true);
    _hiddenFramingGuides[this] = null;
    _setFramingGuides(restored);
  }

  /// Guides are a view setting: they do not take an undo step.
  void _setFramingGuides(FramingGuides guides) {
    final timeline = ref.read(editorProvider).timeline;
    ref
        .read(editorProvider.notifier)
        .setTimeline(
          timeline.copyWith(
            canvasSettings: timeline.canvasSettings.copyWith(
              showGrid: guides.grid,
              gridDivisions: guides.gridDivisions,
              showSafeAreas: guides.safeAreas,
            ),
            workspaceSettings: timeline.workspaceSettings.copyWith(
              showCenterCross: guides.centerCross,
              showSocialSafeZone: guides.socialSafeZone,
            ),
          ),
          recordHistory: false,
        );
  }

  /// Sets a colour label on the selected clips (all of them, as one
  /// undoable edit). Clips on locked tracks keep theirs.
  Future<void> _openClipColorLabel() async {
    final editorState = ref.read(editorProvider);
    final clipIds = {
      ...editorState.selectedClipIds,
      ?editorState.selectedClipId,
    };
    if (clipIds.isEmpty) {
      SnackBarHelper.showError(context, 'Select the clips to label first.');
      return;
    }
    final label = await showModalBottomSheet<ClipColorLabel>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.3),
      builder: (_) => ClipColorLabelSheet(
        clipCount: clipIds.length,
        current: ClipColorLabels.commonLabel(editorState.timeline, clipIds),
      ),
    );
    if (!mounted || label == null) return;
    final result = ClipColorLabels.apply(
      ref.read(editorProvider).timeline,
      clipIds: clipIds,
      label: label,
    );
    if (result.changed == 0) {
      if (result.locked > 0) {
        SnackBarHelper.showError(
          context,
          'Unlock the track to change this label.',
        );
      }
      return;
    }
    ref.read(editorProvider.notifier).setTimeline(result.timeline);
    if (result.locked > 0) {
      SnackBarHelper.showInfo(
        context,
        '${result.locked} on locked tracks left unchanged',
      );
    }
  }
}
