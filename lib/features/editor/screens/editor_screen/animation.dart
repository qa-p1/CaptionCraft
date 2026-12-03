part of '../editor_screen.dart';

/// Transition and in/out animation sheets.
extension _EditorAnimation on _EditorScreenState {
  Future<void> _openTransitionSheet(TimelineClip clip) async {
    final editorState = ref.read(editorProvider);
    final track = _trackForClip(clip, editorState);
    if (track == null ||
        track.isLocked ||
        track.section != TimelineTrackSection.baseVideo ||
        clip.type != TimelineTrackType.video) {
      return;
    }
    await showResizableEditorSheet<void>(
      context: context,
      title: 'Transition',
      subtitle: 'Control how this clip moves into the next edit',
      icon: Icons.compare_arrows_rounded,
      initialHeightFactor: 0.56,
      minHeightFactor: 0.38,
      maxHeightFactor: 0.84,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (_) => Consumer(
        builder: (context, ref, _) {
          final editorState = ref.watch(editorProvider);
          final liveClip = _clipById(clip.id, editorState) ?? clip;
          return _buildTransitionEditor(liveClip);
        },
      ),
    );
  }

  Future<void> _openClipAnimationSheet(
    TimelineClip clip,
    TimelineTrack track,
  ) async {
    if (track.isLocked || !clip.supportsClipAnimation) return;
    await showResizableEditorSheet<void>(
      context: context,
      title: track.section == TimelineTrackSection.audio
          ? 'Audio fades'
          : 'Clip animation',
      subtitle: track.section == TimelineTrackSection.audio
          ? 'Shape the entrance and exit of this audio clip'
          : 'Set polished in and out motion for this layer',
      icon: track.section == TimelineTrackSection.audio
          ? Icons.multiline_chart_rounded
          : Icons.animation_rounded,
      initialHeightFactor: 0.62,
      minHeightFactor: 0.42,
      maxHeightFactor: 0.9,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (_) => Consumer(
        builder: (context, ref, _) {
          final editorState = ref.watch(editorProvider);
          final liveClip = _clipById(clip.id, editorState) ?? clip;
          final liveTrack = _trackForClip(liveClip, editorState) ?? track;
          return _buildClipAnimationSheet(liveClip, liveTrack);
        },
      ),
    );
  }

  Widget _buildTransitionEditor(TimelineClip clip) {
    final isCut =
        clip.outroTransition.type == TransitionType.none ||
        clip.outroTransition.type == TransitionType.cut;
    const transitionOptions = [
      (TransitionType.cut, 'Cut'),
      (TransitionType.fade, 'Fade'),
      (TransitionType.dissolve, 'Soft fade'),
      (TransitionType.slideLeft, 'Left'),
      (TransitionType.slideRight, 'Right'),
      (TransitionType.slideUp, 'Up'),
      (TransitionType.slideDown, 'Down'),
      (TransitionType.zoom, 'Zoom'),
      (TransitionType.zoomOut, 'Zoom out'),
      (TransitionType.pop, 'Pop'),
      (TransitionType.spin, 'Spin'),
      (TransitionType.slideUpLeft, 'Up-left'),
      (TransitionType.slideUpRight, 'Up-right'),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: 'From ${clip.label}',
          description: 'Choose the outgoing transition style',
          icon: Icons.movie_filter_outlined,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: transitionOptions.map((option) {
            final isSelected =
                clip.outroTransition.type == option.$1 ||
                (clip.outroTransition.type == TransitionType.none &&
                    option.$1 == TransitionType.cut);
            return ChoiceChip(
              label: Text(option.$2),
              selected: isSelected,
              selectedColor: kAccent.withValues(alpha: 0.18),
              backgroundColor: kSurfaceElevated,
              side: BorderSide(color: isSelected ? kAccent : kBorder),
              labelStyle: TextStyle(
                color: isSelected ? kAccent : kTextSecondary,
                fontSize: 12,
              ),
              onSelected: (_) => _updateSelectedClipTransition(
                clip: clip,
                type: option.$1,
                durationMs: option.$1 == TransitionType.cut
                    ? 0
                    : (clip.outroTransition.durationMs == 0
                          ? 450
                          : clip.outroTransition.durationMs),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 10),
        Text('Duration', style: TextStyle(color: kTextSecondary, fontSize: 12)),
        SliderTheme(
          data: SliderThemeData(
            activeTrackColor: kAccent,
            inactiveTrackColor: kBorder,
            thumbColor: kAccent,
            overlayColor: kAccent.withValues(alpha: 0.14),
          ),
          child: Slider(
            value: isCut
                ? 0
                : clip.outroTransition.durationMs.toDouble().clamp(100, 2000),
            min: 0,
            max: 2000,
            divisions: 20,
            label: '${isCut ? 0 : clip.outroTransition.durationMs}ms',
            onChangeStart: isCut
                ? null
                : (_) => ref
                      .read(editorProvider.notifier)
                      .beginTimelineGestureEdit(),
            onChanged: isCut
                ? null
                : (value) => _updateSelectedClipTransition(
                    clip: clip,
                    durationMs: value.round(),
                  ),
            onChangeEnd: isCut
                ? null
                : (_) => ref
                      .read(editorProvider.notifier)
                      .endTimelineGestureEdit(),
          ),
        ),
      ],
    );
  }

  Widget _buildClipAnimationSheet(TimelineClip clip, TimelineTrack track) {
    final isAudioTrack = track.section == TimelineTrackSection.audio;
    final maximumFadeMs = math.max(1, clip.duration.inMilliseconds ~/ 2);
    final fadeDivisions = math.max(1, math.min(200, maximumFadeMs ~/ 50));
    final sliderTheme = SliderThemeData(
      activeTrackColor: kAccent,
      inactiveTrackColor: kBorder,
      thumbColor: kAccent,
      overlayColor: kAccent.withValues(alpha: 0.14),
      showValueIndicator: ShowValueIndicator.never,
    );

    if (isAudioTrack) {
      Widget fade(String label, String key, int value, bool fadeIn) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipAnimationLabel(
            label,
            value: value == 0 ? 'Off' : formatAnimationLength(value),
          ),
          SliderTheme(
            data: sliderTheme,
            child: Slider(
              key: ValueKey(key),
              value: value.toDouble().clamp(0, maximumFadeMs).toDouble(),
              min: 0,
              max: maximumFadeMs.toDouble(),
              divisions: fadeDivisions,
              semanticFormatterCallback: (value) =>
                  formatAnimationLength(value.round()),
              onChangeStart: (_) =>
                  ref.read(editorProvider.notifier).beginTimelineGestureEdit(),
              onChanged: (value) => fadeIn
                  ? _updateSelectedClipAudioMix(clip, fadeInMs: value.round())
                  : _updateSelectedClipAudioMix(clip, fadeOutMs: value.round()),
              onChangeEnd: (_) =>
                  ref.read(editorProvider.notifier).endTimelineGestureEdit(),
            ),
          ),
        ],
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          fade('Fade in', 'clip_audio_fade_in', clip.audioMix.fadeInMs, true),
          const SizedBox(height: 8),
          fade(
            'Fade out',
            'clip_audio_fade_out',
            clip.audioMix.fadeOutMs,
            false,
          ),
        ],
      );
    }

    final hasInOut =
        clip.introTransition.type != TransitionType.none ||
        clip.outroTransition.type != TransitionType.none;
    final lengthMs =
        (clip.introTransition.type != TransitionType.none
                ? clip.introTransition.durationMs
                : clip.outroTransition.durationMs)
            .clamp(150, 2000);

    void pick(TransitionType type, {required bool intro}) {
      final current = intro ? clip.introTransition : clip.outroTransition;
      _updateSelectedClipTransition(
        clip: clip,
        updateIntro: intro,
        updateOutro: !intro,
        type: type,
        durationMs: type == TransitionType.none
            ? 0
            : math.max(350, current.durationMs),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ClipAnimationLabel('Motion recipes'),
        const Text(
          'Movement across the whole clip. Fine-tune it later with keyframes.',
          style: TextStyle(color: kTextSecondary, fontSize: 12.5, height: 1.35),
        ),
        const SizedBox(height: 10),
        MotionPresetGallery(
          selected: ClipMotionPreset.appliedTo(clip),
          onSelected: (preset) {
            final live = _clipById(clip.id, ref.read(editorProvider));
            if (live == null) return;
            ref
                .read(editorProvider.notifier)
                .updateClip(clip.id, (current) => preset.apply(current));
          },
        ),
        const SizedBox(height: 22),
        const ClipAnimationLabel('In'),
        ClipAnimationStrip(
          keyPrefix: 'clip_animation_in',
          selected: clip.introTransition.type,
          onSelected: (type) => pick(type, intro: true),
        ),
        const SizedBox(height: 18),
        const ClipAnimationLabel('Out'),
        ClipAnimationStrip(
          keyPrefix: 'clip_animation_out',
          selected: clip.outroTransition.type,
          onSelected: (type) => pick(type, intro: false),
        ),
        const SizedBox(height: 18),
        ClipAnimationLabel(
          'Length',
          value: hasInOut ? formatAnimationLength(lengthMs) : null,
        ),
        if (!hasInOut)
          const Text(
            'Pick an in or out animation to set its length.',
            style: TextStyle(color: kTextTertiary, fontSize: 12.5),
          )
        else
          SliderTheme(
            data: sliderTheme,
            child: Slider(
              key: const ValueKey('clip_animation_length'),
              value: lengthMs.toDouble(),
              min: 150,
              max: 2000,
              divisions: 37,
              semanticFormatterCallback: (value) =>
                  formatAnimationLength(value.round()),
              onChangeStart: (_) =>
                  ref.read(editorProvider.notifier).beginTimelineGestureEdit(),
              onChanged: (value) {
                final rounded = value.round();
                _updateSelectedClipTransition(
                  clip: clip,
                  updateIntro: clip.introTransition.type != TransitionType.none,
                  updateOutro: clip.outroTransition.type != TransitionType.none,
                  durationMs: rounded,
                );
              },
              onChangeEnd: (_) =>
                  ref.read(editorProvider.notifier).endTimelineGestureEdit(),
            ),
          ),
      ],
    );
  }

  void _openStylePanelSheet(BuildContext context) {
    final state = ref.read(editorProvider);
    final selected = _selectedClipFromState(state);
    final track = _trackForClip(selected, state);
    final entryIds = track?.clips
        .where((c) => c.type == TimelineTrackType.subtitle)
        .map((c) => c.id)
        .toSet();
    if (track?.isLocked == true) {
      SnackBarHelper.showInfo(
        context,
        'Unlock this caption track to edit its style.',
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      barrierColor: Colors.black.withValues(alpha: 0.2),
      backgroundColor: Colors.transparent,
      enableDrag: false,
      builder: (sheetContext) => ResizableEditorSheet(
        title: 'Caption style',
        subtitle: entryIds?.isNotEmpty == true ? track!.name : 'All captions',
        icon: Icons.palette_outlined,
        initialHeightFactor: 0.64,
        minHeightFactor: 0.24,
        maxHeightFactor: 0.88,
        scrollable: false,
        contentPadding: EdgeInsets.zero,
        onClose: () => Navigator.pop(sheetContext),
        child: SubtitleStylePanel(
          entryIds: entryIds?.isNotEmpty == true ? entryIds : null,
        ),
      ),
    );
  }
}
