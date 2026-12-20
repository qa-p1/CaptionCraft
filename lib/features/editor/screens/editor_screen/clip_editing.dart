part of '../editor_screen.dart';

/// Clip lookup and the core clip edits behind the dock.
extension _EditorClipEditing on _EditorScreenState {
  TimelineClip? _selectedClipFromState(EditorState editorState) {
    if (editorState.selectedClipId == null) return null;
    for (final track in editorState.timeline.tracks) {
      for (final clip in track.clips) {
        if (clip.id == editorState.selectedClipId) {
          return clip;
        }
      }
    }
    return null;
  }

  TimelineTrack? _trackForClip(TimelineClip? clip, EditorState editorState) {
    if (clip == null) return null;
    for (final track in editorState.timeline.tracks) {
      if (track.clips.any((candidate) => candidate.id == clip.id)) {
        return track;
      }
    }
    return null;
  }

  TimelineClip? _clipById(String clipId, EditorState editorState) {
    for (final track in editorState.timeline.tracks) {
      for (final clip in track.clips) {
        if (clip.id == clipId) {
          return clip;
        }
      }
    }
    return null;
  }

  void _updateTimelineClip(
    TimelineClip target,
    TimelineClip Function(TimelineClip current) mapper, {
    bool recordHistory = true,
  }) {
    final editorState = ref.read(editorProvider);
    final track = _trackForClip(target, editorState);
    if (track == null || track.isLocked) {
      SnackBarHelper.showInfo(context, 'Unlock the track to edit this clip.');
      return;
    }
    final nextTracks = editorState.timeline.tracks.map((timelineTrack) {
      final clips = timelineTrack.clips
          .map((clip) => clip.id == target.id ? mapper(clip) : clip)
          .toList();
      return timelineTrack.copyWith(clips: clips);
    }).toList();
    ref
        .read(editorProvider.notifier)
        .setTimeline(
          editorState.timeline.copyWith(tracks: nextTracks),
          recordHistory: recordHistory,
          gestureUpdate: ref.read(editorProvider).isTimelineGestureEditing,
        );
  }

  void _updateClipPlaybackRate(
    TimelineClip target,
    double playbackRate, {
    bool recordHistory = true,
  }) {
    final editorState = ref.read(editorProvider);
    try {
      final nextTimeline = buildClipPlaybackRateUpdate(
        timeline: editorState.timeline,
        clipId: target.id,
        playbackRate: playbackRate,
      );
      ref
          .read(editorProvider.notifier)
          .setTimeline(
            nextTimeline,
            recordHistory: recordHistory,
            gestureUpdate: ref.read(editorProvider).isTimelineGestureEditing,
          );
      ref
          .read(subtitleProvider.notifier)
          .syncFromTimeline(nextTimeline.subtitleEntries);
    } on StateError catch (error) {
      if (mounted && recordHistory) {
        SnackBarHelper.showInfo(context, error.message.toString());
      }
    }
  }

  bool _isVisualClip(TimelineClip? clip) {
    return clip?.supportsVisualEffects ?? false;
  }

  bool _canReverseClip(TimelineClip? clip) {
    return clip?.supportsReversePlayback ?? false;
  }

  void _toggleClipReverse(TimelineClip clip) {
    if (!_canReverseClip(clip)) return;
    final editorState = ref.read(editorProvider);
    final liveClip = _clipById(clip.id, editorState) ?? clip;
    final track = _trackForClip(liveClip, editorState);
    if (track == null || track.isLocked) return;
    final updatedVideo = liveClip.copyWith(isReversed: !liveClip.isReversed);
    final tracks = editorState.timeline.tracks.map((candidateTrack) {
      return candidateTrack.copyWith(
        clips: candidateTrack.clips.map((candidate) {
          if (candidate.id == liveClip.id) return updatedVideo;
          if (candidate.type == TimelineTrackType.audio &&
              isExactSeparatedAudioTransportMirror(
                video: liveClip,
                audio: candidate,
              )) {
            return syncSeparatedAudioTransport(
              audio: candidate,
              updatedVideo: updatedVideo,
            );
          }
          return candidate;
        }).toList(),
      );
    }).toList();
    ref
        .read(editorProvider.notifier)
        .setTimeline(editorState.timeline.copyWith(tracks: tracks));
  }

  /// Reframing fills the canvas with a main-track video or photo.
  bool _canAutoReframe(TimelineClip? clip) {
    if (clip == null) return false;
    if (clip.type != TimelineTrackType.video &&
        clip.type != TimelineTrackType.image) {
      return false;
    }
    final track = _trackForClip(clip, ref.read(editorProvider));
    return track?.section == TimelineTrackSection.baseVideo;
  }

  void _setClipFit(TimelineClip clip, ClipFitMode fitMode) {
    if (!clip.supportsVisualEffects) return;
    _updateTimelineClip(clip, (current) => current.copyWith(fitMode: fitMode));
  }

  void _rotateClip(TimelineClip clip, double radians) {
    if (!clip.supportsVisualEffects) return;
    ref
        .read(editorProvider.notifier)
        .updateClipTransformAt(
          clipId: clip.id,
          absolutePosition: ref.read(playbackProvider).position,
          mapper: (current) =>
              current.copyWith(rotation: current.rotation + radians),
        );
  }

  void _toggleClipFlip(TimelineClip clip, {required bool horizontal}) {
    if (!clip.supportsVisualEffects) return;
    _updateTimelineClip(
      clip,
      (current) => current.copyWith(
        transform: horizontal
            ? current.transform.copyWith(flipX: !current.transform.flipX)
            : current.transform.copyWith(flipY: !current.transform.flipY),
      ),
    );
  }

  void _changeClipLayer(TimelineClip clip, int delta) {
    final editorState = ref.read(editorProvider);
    final track = _trackForClip(clip, editorState);
    final supportsLayering =
        track != null &&
        !track.isLocked &&
        track.section == TimelineTrackSection.overlay;
    if (!supportsLayering) return;
    final timeline = editorState.timeline;
    final overlayTracks = timeline.tracks
        .where(
          (candidate) =>
              candidate.section == TimelineTrackSection.overlay &&
              !candidate.isLocked &&
              candidate.acceptsClip(clip),
        )
        .toList();
    final sourceIndex = overlayTracks.indexWhere(
      (candidate) => candidate.id == track.id,
    );
    if (sourceIndex < 0) return;
    final step = delta > 0 ? -1 : 1;
    TimelineTrack? target;
    for (
      var index = sourceIndex + step;
      index >= 0 && index < overlayTracks.length;
      index += step
    ) {
      final candidate = overlayTracks[index];
      if (candidate.canPlaceClip(clip.copyWith(trackId: candidate.id))) {
        target = candidate;
        break;
      }
    }
    var tracks = [...timeline.tracks];
    if (target == null) {
      target = TimelineTrack(
        name: timeline.nextTrackNameForSection(TimelineTrackSection.overlay),
        type: TimelineTrackType.video,
        section: TimelineTrackSection.overlay,
      );
      final sourceTimelineIndex = tracks.indexWhere(
        (candidate) => candidate.id == track.id,
      );
      final insertionIndex = delta > 0
          ? sourceTimelineIndex
          : sourceTimelineIndex + 1;
      tracks.insert(insertionIndex.clamp(0, tracks.length), target);
    }
    final moved = clip.copyWith(trackId: target.id, layer: 0);
    tracks = tracks.map((candidate) {
      final clips = candidate.clips
          .where((item) => item.id != clip.id)
          .toList();
      if (candidate.id == target!.id) clips.add(moved);
      clips.sort((a, b) => a.startTime.compareTo(b.startTime));
      return candidate.copyWith(clips: clips);
    }).toList();
    ref.read(editorProvider.notifier)
      ..setTimeline(timeline.copyWith(tracks: tracks))
      ..selectTrack(target.id)
      ..selectClip(clip.id);
  }

  void _toggleClipEnabled(TimelineClip clip) {
    _updateTimelineClip(
      clip,
      (current) => current.copyWith(enabled: !current.enabled),
    );
  }

  void _resetClipTransform(TimelineClip clip) {
    if (!clip.supportsVisualEffects) return;
    _updateTimelineClip(
      clip,
      (current) => current.copyWith(
        transform: const TimelineTransform(),
        crop: const ClipCropSettings(),
        fitMode: current.type == TimelineTrackType.video
            ? ClipFitMode.cover
            : ClipFitMode.contain,
      ),
    );
  }

  void _addEffectOverlay({
    TimelineClip? anchor,
    required TimelineEffectKind kind,
    required String label,
    ClipBlurSettings blur = const ClipBlurSettings(),
    ClipColorAdjustments colorAdjustments = const ClipColorAdjustments(),
  }) {
    final editorState = ref.read(editorProvider);
    final liveAnchor = anchor == null
        ? null
        : _clipById(anchor.id, editorState);
    final anchorTrack = _trackForClip(liveAnchor, editorState);
    final timeline = editorState.timeline;
    final playhead = ref.read(playbackProvider).position;
    final compositionEnd = _currentCompositionDuration(timeline);
    final startTime =
        liveAnchor != null &&
            anchorTrack != null &&
            !anchorTrack.isLocked &&
            liveAnchor.supportsVisualEffects
        ? liveAnchor.startTime
        : playhead;
    final requestedEnd =
        liveAnchor != null &&
            anchorTrack != null &&
            !anchorTrack.isLocked &&
            liveAnchor.supportsVisualEffects
        ? liveAnchor.endTime
        : playhead + const Duration(seconds: 4);
    final endTime = requestedEnd > compositionEnd
        ? compositionEnd
        : requestedEnd;
    if (endTime <= startTime) {
      SnackBarHelper.showInfo(
        context,
        'Move the playhead earlier to add this overlay.',
      );
      return;
    }
    final existingEffectTrack = timeline.tracks
        .where(
          (track) =>
              track.section == TimelineTrackSection.overlay &&
              !track.isLocked &&
              track.acceptsClipType(TimelineTrackType.effect),
        )
        .where(
          (track) => track.canPlaceClip(
            TimelineClip.effect(
              trackId: track.id,
              effectKind: kind,
              label: label,
              startTime: startTime,
              endTime: endTime,
            ),
          ),
        )
        .firstOrNull;
    final effectTrack =
        existingEffectTrack ??
        _createOptionalTrack(
          timeline,
          TimelineTrackSection.overlay,
          TimelineTrackType.effect,
        );
    if (effectTrack == null ||
        !effectTrack.acceptsClipType(TimelineTrackType.effect)) {
      SnackBarHelper.showInfo(
        context,
        'Add or unlock an overlay track before applying this effect.',
      );
      return;
    }
    final effectClip = TimelineClip.effect(
      trackId: effectTrack.id,
      effectKind: kind,
      label: label,
      startTime: startTime,
      endTime: endTime,
      blur: blur,
      colorAdjustments: colorAdjustments,
      layer: effectTrack.clips.length,
    );
    final updatedEffectTrack = effectTrack.copyWith(
      clips: [...effectTrack.clips, effectClip],
    );
    final nextTracks = existingEffectTrack != null
        ? timeline.tracks
              .map(
                (track) =>
                    track.id == effectTrack.id ? updatedEffectTrack : track,
              )
              .toList()
        : timeline.insertTrackUsingEditorRules(updatedEffectTrack).tracks;
    ref
        .read(editorProvider.notifier)
        .setTimeline(timeline.copyWith(tracks: nextTracks));
    ref.read(editorProvider.notifier)
      ..selectTrack(effectTrack.id)
      ..selectClip(effectClip.id);
    if (mounted) {
      SnackBarHelper.showSuccess(
        context,
        '$label added as a movable timeline overlay',
      );
    }
  }

  Future<void> _openEffectStackSheet(
    TimelineClip? selectedClip, {
    required EditorEffectDomain domain,
    EditorEffectScope? preferredScope,
  }) async {
    final editorState = ref.read(editorProvider);
    final timeline = editorState.timeline;
    final liveClip = selectedClip == null
        ? null
        : _clipById(selectedClip.id, editorState);
    final track = liveClip == null
        ? null
        : _trackForClip(liveClip, editorState);
    final targets = <EffectStackTargetOption>[];

    if (liveClip != null && track != null) {
      final supportsDomain = domain == EditorEffectDomain.visual
          ? liveClip.supportsVisualEffects || liveClip.isAdjustmentLayer
          : timeline.clipHasAudio(liveClip);
      if (supportsDomain) {
        targets.add(
          EffectStackTargetOption(
            scope: liveClip.isAdjustmentLayer
                ? EditorEffectScope.adjustmentLayer
                : EditorEffectScope.clip,
            targetId: liveClip.id,
            label: liveClip.isAdjustmentLayer
                ? liveClip.label
                : 'Clip • ${liveClip.label}',
            description: liveClip.isAdjustmentLayer
                ? 'Affects visual layers beneath it'
                : 'Only this timeline clip',
          ),
        );
      }

      final compound = liveClip.compoundId == null
          ? null
          : timeline.compoundClips
                .where((candidate) => candidate.id == liveClip.compoundId)
                .firstOrNull;
      if (compound != null) {
        targets.add(
          EffectStackTargetOption(
            scope: EditorEffectScope.compound,
            targetId: compound.id,
            label: 'Compound • ${compound.name}',
            description: '${compound.clipIds.length} linked visual clips',
          ),
        );
      }

      final group = liveClip.groupId == null
          ? null
          : timeline.groups
                .where((candidate) => candidate.id == liveClip.groupId)
                .firstOrNull;
      if (group != null) {
        targets.add(
          EffectStackTargetOption(
            scope: EditorEffectScope.group,
            targetId: group.id,
            label: 'Group • ${group.name}',
            description: '${group.clipIds.length} linked clips',
          ),
        );
      }

      targets.add(
        EffectStackTargetOption(
          scope: EditorEffectScope.track,
          targetId: track.id,
          label: 'Track • ${track.displayName}',
          description: 'Every compatible clip on this track',
        ),
      );
      if (domain == EditorEffectDomain.audio && track.audioBusId != null) {
        final bus = timeline.audioBuses
            .where((candidate) => candidate.id == track.audioBusId)
            .firstOrNull;
        if (bus != null) {
          targets.add(
            EffectStackTargetOption(
              scope: EditorEffectScope.audioBus,
              targetId: bus.id,
              label: 'Bus • ${bus.name}',
              description: 'Post-mix processing for assigned tracks',
            ),
          );
        }
      }
    }

    targets.add(
      EffectStackTargetOption(
        scope: EditorEffectScope.project,
        targetId: null,
        label: domain == EditorEffectDomain.visual
            ? 'Entire project'
            : 'Master output',
        description: domain == EditorEffectDomain.visual
            ? 'Runs after the complete visual composition'
            : 'Runs after buses and before the master limiter',
      ),
    );

    final initialTarget = preferredScope == null
        ? targets.first
        : targets.firstWhere(
            (target) => target.scope == preferredScope,
            orElse: () => targets.first,
          );
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.58),
      enableDrag: false,
      builder: (context) => ResizableEditorSheet(
        title: 'Effects',
        initialHeightFactor: 0.82,
        showHeader: false,
        scrollable: false,
        contentPadding: EdgeInsets.zero,
        child: EffectStackEditorSheet(
          domain: domain,
          targets: targets,
          initialTargetKey: initialTarget.key,
        ),
      ),
    );
  }

  Future<void> _createAdjustmentLayerAtPlayhead() async {
    final timeline = ref.read(editorProvider).timeline;
    if (timeline.duration <= Duration.zero) {
      SnackBarHelper.showError(context, 'Add visual media first.');
      return;
    }
    final playhead = ref.read(playbackProvider).position;
    final endTime = timeline.duration;
    final preferredStart = playhead < endTime
        ? playhead
        : endTime - const Duration(seconds: 3);
    final startTime = preferredStart.isNegative
        ? Duration.zero
        : preferredStart;
    if (endTime - startTime < const Duration(milliseconds: 100)) {
      SnackBarHelper.showError(context, 'Move the playhead earlier first.');
      return;
    }
    final id = ref
        .read(editorProvider.notifier)
        .createAdjustmentLayer(startTime: startTime, endTime: endTime);
    if (id == null || !mounted) {
      SnackBarHelper.showError(context, 'Could not place an adjustment layer.');
      return;
    }
    final state = ref.read(editorProvider);
    final clip = _clipById(id, state);
    if (clip != null) {
      await _openEffectStackSheet(clip, domain: EditorEffectDomain.visual);
    }
  }

  void _replaceFilterEffect(TimelineClip effectClip, ClipFilterPreset preset) {
    final adjustments = ClipColorAdjustments.forPreset(preset);
    _updateTimelineClip(
      effectClip,
      (current) => current.copyWith(
        label: '${_filterPresetLabel(preset)} filter',
        colorAdjustments: adjustments,
      ),
    );
  }

  void _setBlurMode(TimelineClip clip, ClipBlurMode mode) {
    _updateTimelineClip(
      clip,
      (current) => current.copyWith(
        label: current.isEffect
            ? (mode == ClipBlurMode.region ? 'Region blur' : 'Whole blur')
            : current.label,
        blur: current.blur.copyWith(mode: mode),
      ),
    );
  }

  Future<void> _openBlurSheet(TimelineClip initialClip) async {
    final editorState = ref.read(editorProvider);
    final initialTrack = _trackForClip(initialClip, editorState);
    final isBlurEffect =
        initialClip.isEffect &&
        initialClip.effectKind == TimelineEffectKind.blur;
    if (initialTrack == null ||
        initialTrack.isLocked ||
        (!isBlurEffect && !initialClip.supportsVisualEffects)) {
      return;
    }
    var clip = _clipById(initialClip.id, editorState) ?? initialClip;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
      builder: (_) => StatefulBuilder(
        builder: (context, setSheetState) {
          void update(
            ClipBlurSettings Function(ClipBlurSettings current) mapper, {
            bool recordHistory = true,
          }) {
            _updateTimelineClip(
              clip,
              (current) => current.copyWith(blur: mapper(current.blur)),
              recordHistory: recordHistory,
            );
            final latest = _clipById(clip.id, ref.read(editorProvider));
            if (latest != null) setSheetState(() => clip = latest);
          }

          void updateStrength(double strength, {bool recordHistory = true}) {
            ref
                .read(editorProvider.notifier)
                .updateClipBlurStrengthAt(
                  clipId: clip.id,
                  absolutePosition: ref.read(playbackProvider).position,
                  strength: strength,
                  recordHistory: recordHistory,
                );
            final latest = _clipById(clip.id, ref.read(editorProvider));
            if (latest != null) setSheetState(() => clip = latest);
          }

          final blur = clip.blurAt(ref.read(playbackProvider).position);
          Widget regionSlider({
            required String label,
            required double value,
            required double maximum,
            required ClipBlurSettings Function(double value) mapper,
          }) {
            final safeMaximum = math.max(0.01, maximum);
            return Column(
              children: [
                _sheetSliderHeader(label, '${(value * 100).round()}%'),
                Slider(
                  value: value.clamp(0.0, safeMaximum).toDouble(),
                  min: 0,
                  max: safeMaximum,
                  divisions: math.max(1, (safeMaximum * 100).round()),
                  onChangeStart: (_) => ref
                      .read(editorProvider.notifier)
                      .beginTimelineGestureEdit(),
                  onChanged: (next) =>
                      update((_) => mapper(next), recordHistory: false),
                  onChangeEnd: (_) => ref
                      .read(editorProvider.notifier)
                      .endTimelineGestureEdit(),
                ),
              ],
            );
          }

          return _buildEditorSheet(
            title: 'Blur',
            subtitle: 'Rendered in preview and final export',
            resizable: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sheetSectionTitle('Mode'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Whole frame'),
                      selected: blur.mode == ClipBlurMode.full,
                      onSelected: (_) => update(
                        (current) => current.copyWith(mode: ClipBlurMode.full),
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('Privacy region'),
                      selected: blur.mode == ClipBlurMode.region,
                      onSelected: (_) => update(
                        (current) =>
                            current.copyWith(mode: ClipBlurMode.region),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _sheetSliderHeader(
                  'Strength',
                  blur.safeStrength.toStringAsFixed(1),
                ),
                Slider(
                  value: blur.safeStrength,
                  min: 0.5,
                  max: 30,
                  divisions: 118,
                  label: blur.safeStrength.toStringAsFixed(1),
                  onChangeStart: (_) => ref
                      .read(editorProvider.notifier)
                      .beginTimelineGestureEdit(),
                  onChanged: (value) =>
                      updateStrength(value, recordHistory: false),
                  onChangeEnd: (_) => ref
                      .read(editorProvider.notifier)
                      .endTimelineGestureEdit(),
                ),
                if (blur.mode == ClipBlurMode.region) ...[
                  const SizedBox(height: 14),
                  _sheetSectionTitle('Region'),
                  const SizedBox(height: 6),
                  regionSlider(
                    label: 'Left',
                    value: blur.safeRegionX,
                    maximum: 1 - blur.safeRegionWidth,
                    mapper: (value) => blur.copyWith(regionX: value),
                  ),
                  regionSlider(
                    label: 'Top',
                    value: blur.safeRegionY,
                    maximum: 1 - blur.safeRegionHeight,
                    mapper: (value) => blur.copyWith(regionY: value),
                  ),
                  regionSlider(
                    label: 'Width',
                    value: blur.safeRegionWidth,
                    maximum: 1,
                    mapper: (value) => blur.copyWith(
                      regionWidth: value
                          .clamp(0.08, 1 - blur.safeRegionX)
                          .toDouble(),
                    ),
                  ),
                  regionSlider(
                    label: 'Height',
                    value: blur.safeRegionHeight,
                    maximum: 1,
                    mapper: (value) => blur.copyWith(
                      regionHeight: value
                          .clamp(0.08, 1 - blur.safeRegionY)
                          .toDouble(),
                    ),
                  ),
                  const Text(
                    'You can also drag and resize the privacy region directly on the preview.',
                    style: TextStyle(color: kTextSecondary, fontSize: 11),
                  ),
                ],
                if (clip.keyframes.any(
                  (frame) =>
                      frame.property == TimelineKeyframeProperty.blurStrength,
                )) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Blur strength is animated by keyframes on this clip.',
                    style: TextStyle(color: kAccentSecondary, fontSize: 11),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  void _toggleClipMute(TimelineClip clip) {
    final timeline = ref.read(editorProvider).timeline;
    if (!timeline.clipHasAudio(clip)) return;
    final owner = _audioOwnerForClip(timeline, clip);
    if (owner == null || owner.track.isLocked) return;
    _updateTimelineClip(
      owner.clip,
      (current) => current.copyWith(
        audioMix: current.audioMix.copyWith(muted: !current.audioMix.muted),
      ),
    );
  }

  bool _separateVideoAudio(TimelineClip videoClip) {
    final editorState = ref.read(editorProvider);
    final timeline = editorState.timeline;
    final liveVideo = _clipById(videoClip.id, editorState);
    final videoTrack = _trackForClip(liveVideo, editorState);
    if (liveVideo == null ||
        videoTrack == null ||
        videoTrack.isLocked ||
        liveVideo.type != TimelineTrackType.video ||
        !timeline.clipHasAudio(liveVideo)) {
      return false;
    }

    for (final track in timeline.tracks) {
      final existing = track.clips
          .where(
            (candidate) =>
                candidate.type == TimelineTrackType.audio &&
                candidate.separatedAudioSourceClipId == liveVideo.id,
          )
          .firstOrNull;
      if (existing != null) {
        ref.read(editorProvider.notifier)
          ..selectTrack(track.id)
          ..selectClip(existing.id);
        SnackBarHelper.showInfo(
          context,
          'This video audio is already separate.',
        );
        return false;
      }
    }
    if (liveVideo.embeddedAudioSeparated) {
      SnackBarHelper.showInfo(
        context,
        'This video audio was already separated and is no longer attached.',
      );
      return false;
    }

    final audioProbe = TimelineClip(
      trackId: '',
      type: TimelineTrackType.audio,
      label: '${liveVideo.label} audio',
      assetId: liveVideo.assetId,
      linkedClipId: liveVideo.id,
      separatedFromClipId: liveVideo.id,
      startTime: liveVideo.startTime,
      endTime: liveVideo.endTime,
      sourceStartTime: liveVideo.sourceStartTime,
      sourceDuration: liveVideo.sourceDuration,
      playbackRate: liveVideo.playbackRate,
      isReversed: liveVideo.isReversed,
      // Transfer the current mix exactly. A video that the user muted before
      // separating should not unexpectedly become audible again.
      audioMix: liveVideo.audioMix,
      effectStack: EditorEffectStack(
        effects: liveVideo.effectStack.effects
            .where((effect) => effect.type.domain == EditorEffectDomain.audio)
            .toList(),
      ),
      autoDuck: liveVideo.autoDuck,
      duckAmount: liveVideo.duckAmount,
      duckAttackMs: liveVideo.duckAttackMs,
      duckReleaseMs: liveVideo.duckReleaseMs,
      duckSidechainTrackIds: liveVideo.duckSidechainTrackIds,
      denoise: liveVideo.denoise,
    );
    var audioTrack = timeline.tracks
        .where(
          (track) =>
              track.section == TimelineTrackSection.audio &&
              track.role == TimelineTrackRole.regular &&
              !track.isLocked &&
              track.acceptsClipType(TimelineTrackType.audio) &&
              track.canPlaceClip(audioProbe.copyWith(trackId: track.id)),
        )
        .firstOrNull;
    audioTrack ??= TimelineTrack(
      name: timeline.nextTrackNameForSection(TimelineTrackSection.audio),
      type: TimelineTrackType.audio,
      section: TimelineTrackSection.audio,
    );

    var workingTimeline = timeline;
    if (!timeline.tracks.any((track) => track.id == audioTrack!.id)) {
      workingTimeline = timeline.insertTrackUsingEditorRules(audioTrack);
    }
    final separatedAudio = audioProbe.copyWith(trackId: audioTrack.id);
    final nextTracks = workingTimeline.tracks.map((track) {
      if (track.id == liveVideo.trackId) {
        return track.copyWith(
          clips: track.clips
              .map(
                (candidate) => candidate.id == liveVideo.id
                    ? candidate.copyWith(
                        embeddedAudioSeparated: true,
                        audioMix: candidate.audioMix.copyWith(muted: true),
                        effectStack: EditorEffectStack(
                          effects: candidate.effectStack.effects
                              .where(
                                (effect) =>
                                    effect.type.domain ==
                                    EditorEffectDomain.visual,
                              )
                              .toList(),
                        ),
                      )
                    : candidate,
              )
              .toList(),
        );
      }
      if (track.id == audioTrack!.id) {
        final clips = [...track.clips, separatedAudio]
          ..sort((a, b) => a.startTime.compareTo(b.startTime));
        return track.copyWith(clips: clips);
      }
      return track;
    }).toList();
    ref
        .read(editorProvider.notifier)
        .setTimeline(workingTimeline.copyWith(tracks: nextTracks));
    ref.read(editorProvider.notifier)
      ..selectTrack(audioTrack.id)
      ..selectClip(separatedAudio.id);
    SnackBarHelper.showSuccess(
      context,
      'Video audio moved to a separate track.',
    );
    return true;
  }

  void _toggleClipNormalize(TimelineClip clip) {
    final timeline = ref.read(editorProvider).timeline;
    if (!timeline.clipHasAudio(clip)) return;
    final owner = _audioOwnerForClip(timeline, clip);
    if (owner == null || owner.track.isLocked) return;
    _updateTimelineClip(
      owner.clip,
      (current) => current.copyWith(
        audioMix: current.audioMix.copyWith(
          normalize: !current.audioMix.normalize,
        ),
      ),
    );
  }

  void _toggleQuickFade(TimelineClip clip, {required bool fadeIn}) {
    final timeline = ref.read(editorProvider).timeline;
    if (!timeline.clipHasAudio(clip)) return;
    final owner = _audioOwnerForClip(timeline, clip);
    if (owner == null || owner.track.isLocked) return;
    _updateTimelineClip(owner.clip, (current) {
      final mix = current.audioMix;
      return current.copyWith(
        audioMix: fadeIn
            ? mix.copyWith(fadeInMs: mix.fadeInMs == 0 ? 500 : 0)
            : mix.copyWith(fadeOutMs: mix.fadeOutMs == 0 ? 500 : 0),
      );
    });
  }

  void _duplicateClip(TimelineClip clip) {
    final editorState = ref.read(editorProvider);
    final track = _trackForClip(clip, editorState);
    if (track == null || track.isLocked) {
      SnackBarHelper.showInfo(context, 'Unlock the track to duplicate clips.');
      return;
    }
    final timeline = editorState.timeline;
    final desiredStart = track.section == TimelineTrackSection.baseVideo
        ? track.clips.fold<Duration>(
            Duration.zero,
            (latest, candidate) =>
                candidate.endTime > latest ? candidate.endTime : latest,
          )
        : clip.endTime;
    final newStart = track.closestAvailableStart(
      desiredStart: desiredStart,
      duration: clip.duration,
    );
    final separatedAudio = clip.type == TimelineTrackType.video
        ? _separatedAudioForVideo(timeline, clip.id)
        : null;
    var duplicate = clip.copyWith(
      id: const Uuid().v4(),
      startTime: newStart,
      endTime: newStart + clip.duration,
      clearLinkedClipId: true,
      clearSeparatedFromClipId: true,
      embeddedAudioSeparated: false,
      effectStack: clip.effectStack.cloneWithNewIds(),
      clearGroupId: true,
      clearCompoundId: true,
    );
    if (separatedAudio != null) {
      // A duplicate starts with attached audio again; it must not become
      // mysteriously silent just because the original owns a separated lane.
      duplicate = restoreAttachedAudioForDuplicate(
        duplicateVideo: duplicate,
        separatedAudio: separatedAudio.clip,
      );
    }
    final nextTracks = timeline.tracks.map((candidate) {
      if (candidate.id != track.id) return candidate;
      final clips = [...candidate.clips, duplicate]
        ..sort((a, b) => a.startTime.compareTo(b.startTime));
      return candidate.copyWith(clips: clips);
    }).toList();
    final notifier = ref.read(editorProvider.notifier);
    final nextTimeline = timeline.copyWith(tracks: nextTracks);
    if (clip.type == TimelineTrackType.subtitle) {
      // The timeline mirror omits word timings, confidence and per-cue style.
      // Duplicate the authoritative cue so the copy keeps them.
      final subtitleState = ref.read(subtitleProvider);
      final original =
          subtitleState.entries
              .where((entry) => entry.id == clip.id)
              .firstOrNull ??
          clip.toSubtitleEntry()!;
      final shift = duplicate.startTime - original.startTime;
      final duplicateEntry = original.copyWith(
        id: duplicate.id,
        startTime: duplicate.startTime,
        endTime: duplicate.endTime,
        words: original.words
            ?.map(
              (word) => WordTiming(
                word: word.word,
                startTime: word.startTime + shift,
                endTime: word.endTime + shift,
              ),
            )
            .toList(),
      );
      notifier.replaceTimelineAndSubtitleEntries(
        timeline: nextTimeline,
        entries: [...subtitleState.entries, duplicateEntry],
      );
    } else {
      notifier.setTimeline(nextTimeline);
    }
    ref.read(editorProvider.notifier)
      ..selectTrack(track.id)
      ..selectClip(duplicate.id);
  }

  Future<void> _deleteClip(TimelineClip clip) async {
    final editorState = ref.read(editorProvider);
    final track = _trackForClip(clip, editorState);
    if (track == null || track.isLocked) {
      SnackBarHelper.showInfo(context, 'Unlock the track to delete clips.');
      return;
    }
    final timeline = editorState.timeline;
    if (clip.type.isVisualMedia &&
        !timeline.wouldRetainVisualContentAfterRemoving([clip.id])) {
      final action = await showDialog<_LastVisualAction>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Keep one visual'),
          content: const Text(
            'A project needs at least one image, GIF, sticker, or video. '
            'Replace this clip before removing it.',
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, _LastVisualAction.cancel),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: () =>
                  Navigator.pop(dialogContext, _LastVisualAction.replace),
              icon: const Icon(Icons.swap_horiz_rounded),
              label: const Text('Replace'),
            ),
          ],
        ),
      );
      if (action == _LastVisualAction.replace && mounted) {
        await _replaceClipMedia(clip);
      }
      return;
    }
    final nextTracks = timeline.tracks.map((candidate) {
      if (candidate.id != track.id && candidate.isLocked) {
        final dependentClips = candidate.clips
            .where(
              (item) =>
                  item.linkedClipId != clip.id &&
                  item.separatedAudioSourceClipId != clip.id,
            )
            .toList();
        return dependentClips.length == candidate.clips.length
            ? candidate
            : candidate.copyWith(clips: dependentClips);
      }
      final clips = candidate.clips
          .where(
            (item) =>
                item.id != clip.id &&
                (item.linkedClipId == null || item.linkedClipId != clip.id) &&
                item.separatedAudioSourceClipId != clip.id,
          )
          .toList();
      return candidate.copyWith(clips: clips);
    }).toList();
    final remainingClipIds = nextTracks
        .expand((candidate) => candidate.clips)
        .map((candidate) => candidate.id)
        .toSet();
    final nextGroups = timeline.groups
        .map(
          (group) => group.copyWith(
            clipIds: group.clipIds.where(remainingClipIds.contains),
          ),
        )
        .where((group) => group.clipIds.isNotEmpty)
        .toList();
    final nextCompounds = timeline.compoundClips
        .map(
          (compound) => compound.copyWith(
            clipIds: compound.clipIds.where(remainingClipIds.contains),
          ),
        )
        .where((compound) => compound.clipIds.isNotEmpty)
        .toList();
    final validGroupIds = nextGroups.map((group) => group.id).toSet();
    final validCompoundIds = nextCompounds
        .map((compound) => compound.id)
        .toSet();
    final nextTimeline = timeline.copyWith(
      tracks: nextTracks,
      groups: nextGroups,
      compoundClips: nextCompounds,
      effectContainers: timeline.effectContainers.where((container) {
        return switch (container.scope) {
          EditorEffectScope.clip || EditorEffectScope.adjustmentLayer =>
            remainingClipIds.contains(container.targetId),
          EditorEffectScope.group => validGroupIds.contains(container.targetId),
          EditorEffectScope.compound => validCompoundIds.contains(
            container.targetId,
          ),
          _ => true,
        };
      }).toList(),
    );
    ref.read(editorProvider.notifier)
      ..setTimeline(nextTimeline)
      ..selectClip(null);
    ref
        .read(subtitleProvider.notifier)
        .syncFromTimeline(nextTimeline.subtitleEntries);
  }

  bool _splitClipAtPlayhead(TimelineClip clip) {
    final changed = _timelineCommandController.splitClip(
      clip.id,
      ref.read(playbackProvider).position,
    );
    if (changed) {
      final rightId = ref
          .read(editorProvider)
          .selectedClipIds
          .where((id) => id != clip.id)
          .firstOrNull;
      if (rightId != null) {
        ref.read(editorProvider.notifier).selectClip(rightId);
      }
    }
    return changed;
  }

  int _assetDurationMs(EditorTimeline timeline, TimelineClip clip) {
    final asset = timeline.assetForClip(clip);
    final metadataDuration = (asset?.metadata['durationMs'] as num?)?.toInt();
    if (metadataDuration != null && metadataDuration > 0) {
      return metadataDuration;
    }
    return math.max(
      100,
      clip.sourceStartTime.inMilliseconds +
          math.max(clip.sourceDuration.inMilliseconds, 100),
    );
  }

  void _applySourceTrim(
    TimelineClip target, {
    required int sourceStartMs,
    required int sourceEndMs,
  }) {
    final editorState = ref.read(editorProvider);
    final timeline = editorState.timeline;
    final track = _trackForClip(target, editorState);
    if (track == null || track.isLocked) {
      SnackBarHelper.showInfo(context, 'Unlock the track to trim this clip.');
      return;
    }
    final liveTarget = track.clips
        .where((clip) => clip.id == target.id)
        .firstOrNull;
    if (liveTarget == null) return;
    target = liveTarget;
    final assetDurationMs = _assetDurationMs(timeline, target);
    final minimumSpanMs = math.min(100, assetDurationMs);
    final safeStart = sourceStartMs
        .clamp(0, assetDurationMs - minimumSpanMs)
        .toInt();
    final safeEnd = sourceEndMs
        .clamp(safeStart + minimumSpanMs, assetDurationMs)
        .toInt();
    final sourceDuration = Duration(milliseconds: safeEnd - safeStart);
    final nextDuration = Duration(
      milliseconds: math.max(
        100,
        (sourceDuration.inMilliseconds / target.playbackRate).round(),
      ),
    );
    final nextEnd = target.startTime + nextDuration;
    final oldEnd = target.endTime;
    final rippleDelta = nextEnd - oldEnd;
    final isBase = track.section == TimelineTrackSection.baseVideo;
    final affectsLockedTrack = timeline.tracks.any(
      (candidate) =>
          candidate.isLocked &&
          candidate.clips.any(
            (clip) =>
                (clip.type == TimelineTrackType.subtitle &&
                    clip.linkedClipId == target.id) ||
                isExactSeparatedAudioTransportMirror(
                  video: target,
                  audio: clip,
                ) ||
                (isBase &&
                    rippleDelta != Duration.zero &&
                    clip.startTime >= oldEnd),
          ),
    );
    if (affectsLockedTrack) {
      SnackBarHelper.showInfo(
        context,
        'Unlock the affected tracks before trimming this clip.',
      );
      return;
    }
    final updatedTarget = target.copyWith(
      sourceStartTime: Duration(milliseconds: safeStart),
      sourceDuration: sourceDuration,
      endTime: nextEnd,
      keyframes: TimelineKeyframeEditing.forNewEnd(target, nextEnd),
      effectStack: target.effectStack.trimmedToDuration(nextDuration),
    );

    // Linked captions follow the source range they describe: cues outside
    // the kept range are dropped, boundary cues are clipped, and words move
    // with source offset, speed and direction.
    final subtitleState = ref.read(subtitleProvider);
    final entriesById = {
      for (final entry in subtitleState.entries) entry.id: entry,
    };
    final linkedCaptions = timeline.tracks
        .where((lane) => lane.type == TimelineTrackType.subtitle)
        .expand((lane) => lane.clips)
        .where((cue) => cue.linkedClipId == target.id)
        .toList();
    final remappedById = {
      for (final entry in target.remapSubtitlesForSourceRange(
        updatedClip: updatedTarget,
        entries: linkedCaptions.map(
          (cue) => entriesById[cue.id] ?? cue.toSubtitleEntry()!,
        ),
      ))
        entry.id: entry,
    };

    final nextTracks = timeline.tracks.map((candidateTrack) {
      final clips =
          candidateTrack.clips
              .map<TimelineClip?>((clip) {
                if (clip.id == target.id) {
                  return updatedTarget;
                }
                if (clip.type == TimelineTrackType.audio &&
                    clip.linkedClipId == target.id) {
                  return isExactSeparatedAudioTransportMirror(
                        video: target,
                        audio: clip,
                      )
                      ? syncSeparatedAudioTransport(
                          audio: clip,
                          updatedVideo: updatedTarget,
                        )
                      : clip;
                }
                if (candidateTrack.type == TimelineTrackType.subtitle &&
                    clip.linkedClipId == target.id) {
                  final entry = remappedById[clip.id];
                  if (entry == null) return null;
                  return clip.copyWith(
                    startTime: entry.startTime,
                    endTime: entry.endTime,
                  );
                }
                if (isBase && clip.startTime >= oldEnd) {
                  return clip.copyWith(
                    startTime: clip.startTime + rippleDelta,
                    endTime: clip.endTime + rippleDelta,
                  );
                }
                return clip;
              })
              .whereType<TimelineClip>()
              .toList()
            ..sort((a, b) => a.startTime.compareTo(b.startTime));
      return candidateTrack.copyWith(clips: clips);
    }).toList();
    final markers = timeline.markers.map((marker) {
      if (isBase && marker.position >= oldEnd) {
        return marker.copyWith(position: marker.position + rippleDelta);
      }
      return marker;
    }).toList();
    final nextTimeline = timeline.copyWith(
      tracks: nextTracks,
      markers: markers,
    );
    if (nextTimeline.hasTrackOverlaps) {
      SnackBarHelper.showInfo(
        context,
        'That trim would overlap another clip on this track.',
      );
      return;
    }
    final nextEntries = nextTimeline.subtitleEntries.map((cue) {
      final remapped = remappedById[cue.id];
      if (remapped != null) return remapped;
      final original = entriesById[cue.id];
      if (original == null) return cue;
      final shift = cue.startTime - original.startTime;
      return original.copyWith(
        startTime: cue.startTime,
        endTime: cue.endTime,
        words: original.words
            ?.map(
              (word) => WordTiming(
                word: word.word,
                startTime: word.startTime + shift,
                endTime: word.endTime + shift,
              ),
            )
            .toList(),
      );
    }).toList();
    // Timeline and caption documents change together as one undo step.
    ref
        .read(editorProvider.notifier)
        .replaceTimelineAndSubtitleEntries(
          timeline: nextTimeline,
          entries: nextEntries,
        );
  }

  void _updateCanvasSettings(
    CanvasSettings Function(CanvasSettings current) mapper, {
    bool recordHistory = true,
  }) {
    final editorState = ref.read(editorProvider);
    ref
        .read(editorProvider.notifier)
        .setTimeline(
          editorState.timeline.copyWith(
            canvasSettings: mapper(editorState.timeline.canvasSettings),
          ),
          recordHistory: recordHistory,
          gestureUpdate: ref.read(editorProvider).isTimelineGestureEditing,
        );
  }
}
