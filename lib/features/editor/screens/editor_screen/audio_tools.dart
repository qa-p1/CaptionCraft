part of '../editor_screen.dart';

/// Audio mix, pause removal, crossfades, separated audio and ducking.
extension _EditorAudioTools on _EditorScreenState {
  void _updateSelectedClipAudioMix(
    TimelineClip clip, {
    bool? muted,
    double? volume,
    int? fadeInMs,
    int? fadeOutMs,
    double? pan,
    bool? normalize,
    AudioFadeShape? fadeInShape,
    AudioFadeShape? fadeOutShape,
    EditorAudioChannelMode? channelMode,
    int? sourceStreamIndex,
    int? sourceLeftChannel,
    int? sourceRightChannel,
    double? leftGain,
    double? rightGain,
    double? targetLufs,
    double? peakLimitDb,
    double? pitchSemitones,
    double? timeStretch,
    bool? preservePitch,
    AudioLoudnessAnalysis? loudnessAnalysis,
    bool clearLoudnessAnalysis = false,
  }) {
    final editorState = ref.read(editorProvider);
    if (!editorState.timeline.clipHasAudio(clip)) {
      return;
    }
    final owner = _audioOwnerForClip(editorState.timeline, clip);
    if (owner == null || owner.track.isLocked) return;
    final notifier = ref.read(editorProvider.notifier);
    final hasMixUpdate =
        muted != null ||
        fadeInMs != null ||
        fadeOutMs != null ||
        pan != null ||
        normalize != null ||
        fadeInShape != null ||
        fadeOutShape != null ||
        channelMode != null ||
        sourceStreamIndex != null ||
        sourceLeftChannel != null ||
        sourceRightChannel != null ||
        leftGain != null ||
        rightGain != null ||
        targetLufs != null ||
        peakLimitDb != null ||
        pitchSemitones != null ||
        timeStretch != null ||
        preservePitch != null ||
        loudnessAnalysis != null ||
        clearLoudnessAnalysis;
    final invalidatesAnalysis =
        fadeInMs != null ||
        fadeOutMs != null ||
        pan != null ||
        fadeInShape != null ||
        fadeOutShape != null ||
        channelMode != null ||
        sourceStreamIndex != null ||
        sourceLeftChannel != null ||
        sourceRightChannel != null ||
        leftGain != null ||
        rightGain != null ||
        targetLufs != null ||
        peakLimitDb != null ||
        pitchSemitones != null ||
        timeStretch != null ||
        preservePitch != null;
    final ownsGesture =
        volume != null && hasMixUpdate && !editorState.isTimelineGestureEditing;
    if (ownsGesture) notifier.beginTimelineGestureEdit();
    try {
      if (volume != null) {
        notifier.updateClipVolumeAt(
          clipId: owner.clip.id,
          absolutePosition: ref.read(playbackProvider).position,
          volume: volume,
        );
      }
      if (hasMixUpdate) {
        notifier.updateClip(
          owner.clip.id,
          (candidate) => candidate.copyWith(
            audioMix: candidate.audioMix.copyWith(
              muted: muted ?? candidate.audioMix.muted,
              fadeInMs: fadeInMs ?? candidate.audioMix.fadeInMs,
              fadeOutMs: fadeOutMs ?? candidate.audioMix.fadeOutMs,
              pan: pan ?? candidate.audioMix.pan,
              normalize: normalize ?? candidate.audioMix.normalize,
              fadeInShape: fadeInShape ?? candidate.audioMix.fadeInShape,
              fadeOutShape: fadeOutShape ?? candidate.audioMix.fadeOutShape,
              channelMode: channelMode ?? candidate.audioMix.channelMode,
              sourceStreamIndex:
                  sourceStreamIndex ?? candidate.audioMix.sourceStreamIndex,
              sourceLeftChannel:
                  sourceLeftChannel ?? candidate.audioMix.sourceLeftChannel,
              sourceRightChannel:
                  sourceRightChannel ?? candidate.audioMix.sourceRightChannel,
              leftGain: leftGain ?? candidate.audioMix.leftGain,
              rightGain: rightGain ?? candidate.audioMix.rightGain,
              targetLufs: targetLufs ?? candidate.audioMix.targetLufs,
              peakLimitDb: peakLimitDb ?? candidate.audioMix.peakLimitDb,
              pitchSemitones:
                  pitchSemitones ?? candidate.audioMix.pitchSemitones,
              timeStretch: timeStretch ?? candidate.audioMix.timeStretch,
              preservePitch: preservePitch ?? candidate.audioMix.preservePitch,
              loudnessAnalysis: loudnessAnalysis,
              clearLoudnessAnalysis:
                  clearLoudnessAnalysis ||
                  (loudnessAnalysis == null && invalidatesAnalysis),
            ),
          ),
        );
      }
    } finally {
      if (ownsGesture) notifier.endTimelineGestureEdit();
    }
  }

  Future<void> _openRemovePausesSheet(TimelineClip clip) async {
    ref
        .read(playbackProvider.notifier)
        .requestTransport(PlaybackTransportCommand.pause);
    final sourcePath = await _existingAudioSourcePath(
      clip,
      ref.read(editorProvider),
    );
    if (!mounted) return;
    if (sourcePath == null) {
      SnackBarHelper.showError(context, 'The audio source is unavailable.');
      return;
    }
    final spans = await showModalBottomSheet<List<TimelineSpan>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.3),
      builder: (_) => RemovePausesSheet(
        clipLabel: clip.label,
        detect: (settings) => SilenceDetectionService.detect(
          clip: clip,
          sourcePath: sourcePath,
          settings: settings,
        ),
      ),
    );
    if (!mounted || spans == null || spans.isEmpty) return;
    final result = _timelineCommandController.removeTimeRanges(spans);
    if (!mounted) return;
    if (result.succeeded) {
      final seconds = (result.removed.inMilliseconds / 1000).toStringAsFixed(1);
      SnackBarHelper.showSuccess(
        context,
        'Removed ${spans.length} '
        '${spans.length == 1 ? 'pause' : 'pauses'} · ${seconds}s shorter',
      );
    } else {
      SnackBarHelper.showError(context, result.error ?? 'Nothing was cut.');
    }
  }

  /// The on-disk media whose audio [clip] plays, following separated audio
  /// back to its video and legacy single-video projects to their source.
  Future<String?> _existingAudioSourcePath(
    TimelineClip clip,
    EditorState editorState,
  ) async {
    final timeline = editorState.timeline;
    var sourcePath = timeline.assetForClip(clip)?.sourcePath?.trim() ?? '';
    final linkedVideoId = clip.linkedClipId;
    if (sourcePath.isEmpty && linkedVideoId != null) {
      final sourceVideo = _clipById(linkedVideoId, editorState);
      sourcePath = sourceVideo == null
          ? ''
          : timeline.assetForClip(sourceVideo)?.sourcePath?.trim() ?? '';
    }
    if (sourcePath.isEmpty && clip.type == TimelineTrackType.video) {
      sourcePath = resolveCaptionMediaPath(
        timeline: timeline,
        sourceClip: clip,
        legacyBaseVideoPath: widget.project.videoPath,
      );
    }
    if (sourcePath.isEmpty || !await File(sourcePath).exists()) return null;
    return sourcePath;
  }

  Future<void> _analyzeAudioClip(TimelineClip clip) async {
    final editorState = ref.read(editorProvider);
    final timeline = editorState.timeline;
    final owner = _audioOwnerForClip(timeline, clip);
    if (owner == null || owner.track.isLocked) return;
    final asset = timeline.assetForClip(owner.clip);
    final sourcePath = await _existingAudioSourcePath(owner.clip, editorState);
    if (sourcePath == null) {
      if (mounted) {
        SnackBarHelper.showError(context, 'The audio source is unavailable.');
      }
      return;
    }
    _rebuild(() => _analyzingAudioClipId = owner.clip.id);
    try {
      final analysis = await AudioMeterService.analyzeClip(
        timeline: timeline,
        track: owner.track,
        clip: owner.clip,
        asset: asset,
        sourcePath: sourcePath,
      );
      if (!mounted) return;
      final current = _clipById(owner.clip.id, ref.read(editorProvider));
      if (current == null) return;
      _updateSelectedClipAudioMix(
        current,
        normalize: true,
        loudnessAnalysis: analysis,
      );
      SnackBarHelper.showSuccess(
        context,
        'Measured ${analysis.integratedLufs.toStringAsFixed(1)} LUFS.',
      );
    } catch (error) {
      if (mounted) {
        SnackBarHelper.showError(context, 'Audio analysis failed: $error');
      }
    } finally {
      if (mounted) _rebuild(() => _analyzingAudioClipId = null);
    }
  }

  Future<void> _crossfadeSelectedAudioClips() async {
    final editorState = ref.read(editorProvider);
    final selectedIds = <String>{
      ...editorState.selectedClipIds,
      if (editorState.selectedClipId != null) editorState.selectedClipId!,
    };
    final clips = <TimelineClip>[];
    for (final track in editorState.timeline.tracks) {
      for (final clip in track.clips) {
        if (selectedIds.contains(clip.id) &&
            clip.type == TimelineTrackType.audio) {
          clips.add(clip);
        }
      }
    }
    clips.sort((a, b) => a.startTime.compareTo(b.startTime));
    if (clips.length != 2) {
      SnackBarHelper.showInfo(
        context,
        'Select exactly two independent audio clips to crossfade.',
      );
      return;
    }
    final maximumMs = math.min(
      clips.first.duration.inMilliseconds ~/ 2,
      clips.last.duration.inMilliseconds ~/ 2,
    );
    final defaultMs = math.min(1000, maximumMs);
    final controller = TextEditingController(
      text: (defaultMs / 1000).toStringAsFixed(2),
    );
    final durationMs = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Create music crossfade'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Crossfade duration (seconds)',
            helperText: 'Maximum ${(maximumMs / 1000).toStringAsFixed(2)} s',
          ),
          onSubmitted: (value) {
            final seconds = double.tryParse(value);
            if (seconds != null) {
              Navigator.of(dialogContext).pop((seconds * 1000).round());
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final seconds = double.tryParse(controller.text);
              if (seconds != null) {
                Navigator.of(dialogContext).pop((seconds * 1000).round());
              }
            },
            child: const Text('Crossfade'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (durationMs == null || !mounted) return;
    try {
      final next = applyAudioCrossfadeForTesting(
        timeline: ref.read(editorProvider).timeline,
        firstClipId: clips.first.id,
        secondClipId: clips.last.id,
        duration: Duration(milliseconds: durationMs),
      );
      ref.read(editorProvider.notifier).setTimeline(next);
      SnackBarHelper.showSuccess(context, 'Music crossfade created.');
    } catch (error) {
      SnackBarHelper.showError(context, '$error');
    }
  }

  Future<void> _fitAudioClipToTarget(TimelineClip clip) async {
    final sourceSpan = clip.sourceDuration > Duration.zero
        ? clip.sourceDuration
        : Duration(
            microseconds: (clip.duration.inMicroseconds * clip.playbackRate)
                .round(),
          );
    final controller = TextEditingController(
      text: (clip.duration.inMilliseconds / 1000).toStringAsFixed(2),
    );
    final durationMs = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Fit music to duration'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Target duration (seconds)',
            helperText:
                'Selected source: ${(sourceSpan.inMilliseconds / 1000).toStringAsFixed(2)} s',
          ),
          onSubmitted: (value) {
            final seconds = double.tryParse(value);
            if (seconds != null) {
              Navigator.of(dialogContext).pop((seconds * 1000).round());
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final seconds = double.tryParse(controller.text);
              if (seconds != null) {
                Navigator.of(dialogContext).pop((seconds * 1000).round());
              }
            },
            child: const Text('Fit'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (durationMs == null || durationMs <= 0 || !mounted) return;
    try {
      final next = fitAudioClipToDurationForTesting(
        timeline: ref.read(editorProvider).timeline,
        clipId: clip.id,
        targetDuration: Duration(milliseconds: durationMs),
      );
      ref.read(editorProvider.notifier).setTimeline(next);
      SnackBarHelper.showSuccess(context, 'Music fitted with pitch preserved.');
    } catch (error) {
      SnackBarHelper.showError(context, '$error');
    }
  }

  void _unlinkSeparatedAudio(TimelineClip audio) {
    final timeline = ref.read(editorProvider).timeline;
    final next = unlinkSeparatedAudioForTesting(
      timeline: timeline,
      audioClipId: audio.id,
    );
    ref.read(editorProvider.notifier).setTimeline(next);
    SnackBarHelper.showSuccess(
      context,
      'Audio unlinked and can now move independently.',
    );
  }

  Future<void> _relinkSeparatedAudio(TimelineClip audio) async {
    final timeline = ref.read(editorProvider).timeline;
    final sourceVideoId = audio.separatedAudioSourceClipId;
    final candidates = <TimelineClip>[];
    for (final track in timeline.tracks) {
      for (final clip in track.clips) {
        if (clip.type == TimelineTrackType.video &&
            clip.assetId != null &&
            clip.assetId == audio.assetId &&
            (sourceVideoId == null || clip.id == sourceVideoId) &&
            !timeline.tracks.any(
              (candidateTrack) => candidateTrack.clips.any(
                (candidate) =>
                    candidate.id != audio.id &&
                    candidate.type == TimelineTrackType.audio &&
                    candidate.separatedAudioSourceClipId == clip.id,
              ),
            )) {
          candidates.add(clip);
        }
      }
    }
    if (candidates.isEmpty) {
      SnackBarHelper.showInfo(
        context,
        'No available source video uses this audio asset.',
      );
      return;
    }
    TimelineClip? target = candidates.singleOrNull;
    target ??= await showDialog<TimelineClip>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Relink to source video'),
        children: [
          for (final candidate in candidates)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(candidate),
              child: Text(
                '${candidate.label} • ${SubtitleEntry.formatDisplayTime(candidate.startTime)}',
              ),
            ),
        ],
      ),
    );
    if (target == null || !mounted) return;
    try {
      final next = relinkSeparatedAudioForTesting(
        timeline: ref.read(editorProvider).timeline,
        audioClipId: audio.id,
        videoClipId: target.id,
      );
      ref.read(editorProvider.notifier).setTimeline(next);
      SnackBarHelper.showSuccess(context, 'Audio relinked to source video.');
    } catch (error) {
      SnackBarHelper.showError(context, '$error');
    }
  }

  void _reattachSeparatedAudio(TimelineClip audio) {
    final linkedVideoId = audio.separatedAudioSourceClipId;
    try {
      final next = reattachSeparatedAudioForTesting(
        timeline: ref.read(editorProvider).timeline,
        audioClipId: audio.id,
      );
      ref.read(editorProvider.notifier).setTimeline(next);
      if (linkedVideoId != null) {
        ref.read(editorProvider.notifier).selectClip(linkedVideoId);
      }
      SnackBarHelper.showSuccess(context, 'Audio reattached to the video.');
    } catch (error) {
      SnackBarHelper.showError(context, '$error');
    }
  }

  Future<void> _editClipVolumeDb(
    TimelineClip clip,
    double currentDecibels,
  ) async {
    final controller = TextEditingController(
      text: currentDecibels.toStringAsFixed(1),
    );
    final value = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clip volume'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(
            signed: true,
            decimal: true,
          ),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'^-?\d{0,2}(\.\d?)?')),
          ],
          decoration: const InputDecoration(
            labelText: 'Gain in dB',
            helperText: 'Range: −60.0 dB to +6.0 dB',
            suffixText: 'dB',
          ),
          onSubmitted: (text) => Navigator.of(
            context,
          ).pop(double.tryParse(text)?.clamp(-60.0, 6.0).toDouble()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(
              double.tryParse(controller.text)?.clamp(-60.0, 6.0).toDouble(),
            ),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || !mounted) return;
    _updateSelectedClipAudioMix(
      clip,
      volume: _dbToLinearGain(value),
      muted: value <= -60,
    );
  }

  void _updateTrackAudioMix(String trackId, {double? gain, double? pan}) {
    ref
        .read(editorProvider.notifier)
        .updateTrack(
          trackId,
          (track) => track.copyWith(
            audioGain: gain ?? track.audioGain,
            audioPan: pan ?? track.audioPan,
          ),
        );
  }

  void _updateSelectedClipDucking(
    TimelineClip clip, {
    bool? enabled,
    double? amount,
    int? attackMs,
    int? releaseMs,
    List<String>? sidechainTrackIds,
  }) {
    ref
        .read(editorProvider.notifier)
        .updateClip(
          clip.id,
          (current) => current.copyWith(
            autoDuck: enabled ?? current.autoDuck,
            duckAmount: amount ?? current.duckAmount,
            duckAttackMs: attackMs ?? current.duckAttackMs,
            duckReleaseMs: releaseMs ?? current.duckReleaseMs,
            duckSidechainTrackIds:
                sidechainTrackIds ?? current.duckSidechainTrackIds,
          ),
        );
  }

  Future<void> _chooseDuckingSidechains(TimelineClip clip) async {
    final timeline = ref.read(editorProvider).timeline;
    final candidates = timeline.tracks
        .where(
          (track) =>
              track.id != clip.trackId &&
              (track.type == TimelineTrackType.audio ||
                  track.type == TimelineTrackType.video ||
                  track.type == TimelineTrackType.text ||
                  track.type == TimelineTrackType.subtitle),
        )
        .toList();
    var selected = clip.duckSidechainTrackIds.toSet();
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Ducking sidechains'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('All dialogue and audible tracks'),
                  value: selected.isEmpty,
                  onChanged: (_) => setDialogState(() => selected = {}),
                ),
                for (final track in candidates)
                  CheckboxListTile(
                    key: ValueKey('duck_sidechain_${track.id}'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(track.displayName),
                    subtitle: Text(track.type.name),
                    value: selected.contains(track.id),
                    onChanged: (enabled) {
                      setDialogState(() {
                        selected = {...selected};
                        if (enabled == true) {
                          selected.add(track.id);
                        } else {
                          selected.remove(track.id);
                        }
                      });
                    },
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, selected),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    _updateSelectedClipDucking(
      clip,
      sidechainTrackIds: result.toList()..sort(),
    );
  }

  TimelineTrack? _createOptionalTrack(
    EditorTimeline timeline,
    TimelineTrackSection section,
    TimelineTrackType clipType,
  ) {
    final isCompatibleType = switch (section) {
      TimelineTrackSection.overlay =>
        clipType.isVisualMedia || clipType == TimelineTrackType.effect,
      TimelineTrackSection.textSubtitle =>
        clipType == TimelineTrackType.text ||
            clipType == TimelineTrackType.subtitle,
      TimelineTrackSection.audio => clipType == TimelineTrackType.audio,
      TimelineTrackSection.baseVideo => clipType.isVisualMedia,
    };
    if (!isCompatibleType) return null;

    final name = switch (clipType) {
      TimelineTrackType.effect => timeline.nextTrackNameForSection(
        TimelineTrackSection.overlay,
      ),
      TimelineTrackType.subtitle =>
        'Subtitles ${timeline.tracks.where((track) => track.type == clipType).length + 1}',
      TimelineTrackType.video ||
      TimelineTrackType.image ||
      TimelineTrackType.gif ||
      TimelineTrackType.sticker
          when section == TimelineTrackSection.baseVideo =>
        'Base layer',
      _ => timeline.nextTrackNameForSection(section),
    };
    return TimelineTrack(
      name: name,
      type: clipType == TimelineTrackType.effect
          ? TimelineTrackType.video
          : clipType,
      section: section,
    );
  }
}
