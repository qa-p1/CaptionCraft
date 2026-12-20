part of '../editor_screen.dart';

/// Freeze, chroma key, keyframes, notes and clip attributes.
extension _EditorClipTools on _EditorScreenState {
  bool _toggleSelectedClipFlag(
    TimelineClip Function(TimelineClip) mapper, {
    bool Function(TimelineClip clip, EditorTimeline timeline)? supports,
    String unsupportedMessage = 'This tool does not support the selected clip.',
  }) {
    final clip = _toolSelectedClip();
    if (clip == null) {
      SnackBarHelper.showInfo(context, 'Select a clip first.');
      return false;
    }
    final timeline = ref.read(editorProvider).timeline;
    if (supports != null && !supports(clip, timeline)) {
      SnackBarHelper.showInfo(context, unsupportedMessage);
      return false;
    }
    final changed = ref
        .read(editorProvider.notifier)
        .updateClip(clip.id, mapper);
    if (!changed) {
      SnackBarHelper.showInfo(context, 'Unlock the selected track first.');
    }
    return changed;
  }

  void _toggleSelectedFreezeFrame() {
    final clip = _toolSelectedClip();
    if (clip == null) {
      SnackBarHelper.showInfo(context, 'Select a video clip first.');
      return;
    }
    if (clip.type != TimelineTrackType.video &&
        clip.type != TimelineTrackType.gif) {
      SnackBarHelper.showInfo(
        context,
        'Freeze frame requires a video or animated GIF clip.',
      );
      return;
    }
    if (clip.freezeFrame) {
      _toggleSelectedClipFlag(
        (current) => current.copyWith(
          freezeFrame: false,
          clearFreezeFrameSourceTime: true,
        ),
      );
      return;
    }

    final position = ref.read(playbackProvider).position;
    if (position < clip.startTime || position > clip.endTime) {
      SnackBarHelper.showInfo(
        context,
        'Move the playhead inside the selected clip first.',
      );
      return;
    }
    final elapsedMs = (position - clip.startTime).inMilliseconds.clamp(
      0,
      clip.duration.inMilliseconds,
    );
    final forwardOffsetMs = (elapsedMs * clip.playbackRate).round();
    final declaredSpanMs = clip.sourceDuration.inMilliseconds;
    final spanMs = declaredSpanMs > 0
        ? declaredSpanMs
        : math.max(
            1,
            (clip.duration.inMilliseconds * clip.playbackRate).round(),
          );
    final sourceOffsetMs = clip.isReversed
        ? (spanMs - forwardOffsetMs - 1).clamp(0, math.max(0, spanMs - 1))
        : forwardOffsetMs.clamp(0, math.max(0, spanMs - 1));
    final sourceTime =
        clip.sourceStartTime + Duration(milliseconds: sourceOffsetMs.toInt());
    final changed = _toggleSelectedClipFlag(
      (current) => current.copyWith(
        freezeFrame: true,
        freezeFrameSourceTime: sourceTime,
      ),
      supports: (candidate, _) =>
          candidate.type == TimelineTrackType.video ||
          candidate.type == TimelineTrackType.gif,
      unsupportedMessage: 'Freeze frame requires video or animated GIF media.',
    );
    if (changed) {
      SnackBarHelper.showSuccess(
        context,
        'Frame held at ${_formatEditorDuration(sourceTime)}.',
      );
    }
  }

  Future<void> _openSelectedChromaKeySheet() async {
    final clip = _toolSelectedClip();
    if (clip == null || !clip.supportsChromaKey) {
      SnackBarHelper.showInfo(
        context,
        'Select an image, GIF, or video layer first.',
      );
      return;
    }
    final track = _trackForClip(clip, ref.read(editorProvider));
    if (track == null || track.isLocked) {
      SnackBarHelper.showInfo(context, 'Unlock the selected track first.');
      return;
    }
    var liveClip = clip;
    const keyColors = [
      Color(0xFF00FF00),
      Color(0xFF00A651),
      Color(0xFF0000FF),
      Color(0xFFFF00FF),
      Color(0xFFFFFFFF),
      Color(0xFF000000),
    ];
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
      builder: (_) => StatefulBuilder(
        builder: (context, setSheetState) {
          void update(
            TimelineClip Function(TimelineClip current) mapper, {
            bool recordHistory = true,
          }) {
            _updateTimelineClip(liveClip, mapper, recordHistory: recordHistory);
            final latest = _clipById(liveClip.id, ref.read(editorProvider));
            if (latest != null) setSheetState(() => liveClip = latest);
          }

          return _buildEditorSheet(
            title: 'Chroma key',
            subtitle:
                'Live key preview; export uses the same colour with precise RGB-distance removal',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Remove screen colour'),
                  subtitle: const Text(
                    'Makes pixels close to the key colour transparent',
                  ),
                  value: liveClip.chromaKeyEnabled,
                  onChanged: (value) => update(
                    (current) => current.copyWith(chromaKeyEnabled: value),
                  ),
                ),
                const SizedBox(height: 12),
                _sheetSectionTitle('Key colour'),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: keyColors.map((color) {
                    final selected =
                        color.toARGB32() == liveClip.chromaKeyColor.toARGB32();
                    return Semantics(
                      label: 'Use ${_hexColor(color)} as chroma key',
                      button: true,
                      selected: selected,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => update(
                          (current) => current.copyWith(
                            chromaKeyEnabled: true,
                            chromaKeyColor: color,
                          ),
                        ),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: selected ? kAccent : kBorder,
                              width: selected ? 3 : 1,
                            ),
                          ),
                          child: selected
                              ? Icon(
                                  Icons.check_rounded,
                                  size: 20,
                                  color: color.computeLuminance() > 0.5
                                      ? Colors.black
                                      : Colors.white,
                                )
                              : null,
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    var draftColor = liveClip.chromaKeyColor;
                    final picked = await showDialog<Color>(
                      context: context,
                      builder: (dialogContext) => AlertDialog(
                        title: const Text('Custom key color'),
                        content: SingleChildScrollView(
                          child: ColorPicker(
                            pickerColor: draftColor,
                            enableAlpha: false,
                            hexInputBar: true,
                            onColorChanged: (color) => draftColor = color,
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(dialogContext),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () =>
                                Navigator.pop(dialogContext, draftColor),
                            child: const Text('Use color'),
                          ),
                        ],
                      ),
                    );
                    if (picked == null) return;
                    update(
                      (current) => current.copyWith(
                        chromaKeyEnabled: true,
                        chromaKeyColor: picked,
                      ),
                    );
                  },
                  icon: const Icon(Icons.color_lens_outlined),
                  label: const Text('Choose custom color'),
                ),
                const SizedBox(height: 18),
                _sheetSliderHeader(
                  'Similarity',
                  '${(liveClip.chromaKeySimilarity * 100).round()}%',
                ),
                Slider(
                  value: liveClip.chromaKeySimilarity.clamp(0.01, 1.0),
                  min: 0.01,
                  max: 1,
                  divisions: 99,
                  label: '${(liveClip.chromaKeySimilarity * 100).round()}%',
                  onChangeStart: (_) => ref
                      .read(editorProvider.notifier)
                      .beginTimelineGestureEdit(),
                  onChanged: (value) => update(
                    (current) => current.copyWith(
                      chromaKeyEnabled: true,
                      chromaKeySimilarity: value,
                    ),
                    recordHistory: false,
                  ),
                  onChangeEnd: (_) => ref
                      .read(editorProvider.notifier)
                      .endTimelineGestureEdit(),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _hexColor(Color color) {
    final value = color.toARGB32() & 0xFFFFFF;
    return '#${value.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  Future<void> _addSelectedKeyframe(
    TimelineKeyframeProperty property, {
    TimelineClip? targetClip,
  }) async {
    final clip = targetClip ?? _toolSelectedClip();
    if (clip == null) {
      SnackBarHelper.showInfo(context, 'Select a clip first.');
      return;
    }
    final timeline = ref.read(editorProvider).timeline;
    final isVolume = property == TimelineKeyframeProperty.volume;
    final isBlur = property == TimelineKeyframeProperty.blurStrength;
    if (isVolume && !timeline.clipHasAudio(clip)) {
      SnackBarHelper.showInfo(context, 'Volume keyframes require audio media.');
      return;
    }
    if (isBlur && !clip.blur.isEnabled) {
      SnackBarHelper.showInfo(context, 'Enable blur on this clip first.');
      return;
    }
    if (!isVolume && !isBlur && !clip.supportsTransformKeyframes) {
      SnackBarHelper.showInfo(
        context,
        'Transform keyframes require visual media.',
      );
      return;
    }
    final position = ref.read(playbackProvider).position;
    if (position < clip.startTime || position > clip.endTime) {
      SnackBarHelper.showInfo(
        context,
        'Move the playhead inside the selected clip.',
      );
      return;
    }
    final transform = clip.transformAt(position);
    final initialValue = switch (property) {
      TimelineKeyframeProperty.opacity => transform.opacity,
      TimelineKeyframeProperty.scale => transform.scale,
      TimelineKeyframeProperty.rotation => transform.rotation,
      TimelineKeyframeProperty.positionX => transform.offsetX,
      TimelineKeyframeProperty.positionY => transform.offsetY,
      TimelineKeyframeProperty.volume => clip.volumeAt(position),
      TimelineKeyframeProperty.blurStrength =>
        clip.blurAt(position).safeStrength,
    };
    final (minimum, maximum, divisions) = switch (property) {
      TimelineKeyframeProperty.opacity => (0.0, 1.0, 100),
      TimelineKeyframeProperty.scale => (0.2, 4.0, 190),
      TimelineKeyframeProperty.rotation => (-math.pi * 2, math.pi * 2, 144),
      TimelineKeyframeProperty.positionX => (
        -kTimelineDesignWidth / 2,
        kTimelineDesignWidth / 2,
        156,
      ),
      TimelineKeyframeProperty.positionY => (
        -kTimelineDesignHeight / 2,
        kTimelineDesignHeight / 2,
        144,
      ),
      TimelineKeyframeProperty.volume => (0.0, 2.0, 100),
      TimelineKeyframeProperty.blurStrength => (0.0, 30.0, 120),
    };
    var value = initialValue.clamp(minimum, maximum).toDouble();
    String formattedValue(double candidate) => switch (property) {
      TimelineKeyframeProperty.opacity ||
      TimelineKeyframeProperty.volume => '${(candidate * 100).round()}%',
      TimelineKeyframeProperty.scale => '${candidate.toStringAsFixed(2)}×',
      TimelineKeyframeProperty.rotation =>
        '${(candidate * 180 / math.pi).round()}°',
      TimelineKeyframeProperty.positionX ||
      TimelineKeyframeProperty.positionY => candidate.round().toString(),
      TimelineKeyframeProperty.blurStrength => candidate.toStringAsFixed(1),
    };
    final selectedValue = await showDialog<double>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('${property.name} keyframe'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Value at ${_formatEditorDuration(position)}',
                  style: const TextStyle(color: kTextSecondary, fontSize: 12),
                ),
                const SizedBox(height: 12),
                Text(
                  formattedValue(value),
                  style: const TextStyle(
                    color: kTextPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Slider(
                  value: value,
                  min: minimum,
                  max: maximum,
                  divisions: divisions,
                  label: formattedValue(value),
                  onChanged: (next) => setDialogState(() => value = next),
                ),
                if (property == TimelineKeyframeProperty.volume)
                  const Text(
                    'Device preview monitors up to 100%; gain above 100% is applied in the export mix.',
                    style: TextStyle(color: kTextSecondary, fontSize: 11),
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
              onPressed: () => Navigator.pop(dialogContext, value),
              child: const Text('Set keyframe'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || selectedValue == null) return;
    final ok = ref
        .read(editorProvider.notifier)
        .upsertKeyframe(
          clipId: clip.id,
          property: property,
          time: position - clip.startTime,
          value: selectedValue,
        );
    if (ok) {
      SnackBarHelper.showSuccess(context, '${property.name} keyframe added.');
    } else {
      SnackBarHelper.showInfo(context, 'Unlock the selected track first.');
    }
  }

  Duration? _snappedKeyframeTimeAtPlayhead(TimelineClip clip) {
    final position = ref.read(playbackProvider).position;
    if (position < clip.startTime || position > clip.endTime) return null;
    final frameRate = ref
        .read(editorProvider)
        .timeline
        .workspaceSettings
        .frameRate
        .clamp(1, 120);
    final frameUs = Duration.microsecondsPerSecond / frameRate;
    final relativeUs = (position - clip.startTime).inMicroseconds.clamp(
      0,
      math.max(0, clip.duration.inMicroseconds),
    );
    final snappedUs = (relativeUs / frameUs).round() * frameUs;
    return Duration(
      microseconds: snappedUs
          .round()
          .clamp(0, math.max(0, clip.duration.inMicroseconds))
          .toInt(),
    );
  }

  bool _clipCanUseStateKeyframes(EditorTimeline timeline, TimelineClip? clip) {
    if (clip == null) return false;
    return clip.supportsTransformKeyframes ||
        clip.blur.isEnabled ||
        timeline.clipHasAudio(clip);
  }

  void _addSelectedKeyframeState({TimelineClip? targetClip}) {
    final clip = targetClip ?? _toolSelectedClip();
    if (clip == null) {
      SnackBarHelper.showInfo(context, 'Select a clip first.');
      return;
    }
    final timeline = ref.read(editorProvider).timeline;
    if (!_clipCanUseStateKeyframes(timeline, clip)) {
      SnackBarHelper.showInfo(
        context,
        'This clip has no properties that can be animated.',
      );
      return;
    }
    if (_snappedKeyframeTimeAtPlayhead(clip) == null) {
      SnackBarHelper.showInfo(
        context,
        'Move the playhead inside the selected clip.',
      );
      return;
    }
    final ok = ref
        .read(editorProvider.notifier)
        .upsertKeyframeState(
          clipId: clip.id,
          absolutePosition: ref.read(playbackProvider).position,
        );
    if (ok) {
      SnackBarHelper.showSuccess(
        context,
        'State keyframe added. Later changes now animate automatically.',
      );
    } else {
      SnackBarHelper.showInfo(context, 'Unlock the selected track first.');
    }
  }

  void _deleteSelectedKeyframeState() {
    final clip = _toolSelectedClip();
    if (clip == null) return;
    final time = _snappedKeyframeTimeAtPlayhead(clip);
    if (time == null || !clip.hasKeyframeStateAt(time)) {
      SnackBarHelper.showInfo(context, 'There is no keyframe at the playhead.');
      return;
    }
    final ok = ref
        .read(editorProvider.notifier)
        .removeKeyframeState(
          clipId: clip.id,
          absolutePosition: ref.read(playbackProvider).position,
        );
    if (ok) {
      SnackBarHelper.showSuccess(context, 'Keyframe state deleted.');
    }
  }

  void _seekSelectedKeyframe({required bool previous}) {
    final clip = _toolSelectedClip();
    if (clip == null) return;
    final relative =
        (ref.read(playbackProvider).position - clip.startTime).inMicroseconds;
    final candidates = previous
        ? clip.keyframeStateTimes
              .where((time) => time.inMicroseconds < relative)
              .toList()
        : clip.keyframeStateTimes
              .where((time) => time.inMicroseconds > relative)
              .toList();
    if (candidates.isEmpty) {
      SnackBarHelper.showInfo(
        context,
        previous ? 'No previous keyframe.' : 'No next keyframe.',
      );
      return;
    }
    final target = previous ? candidates.last : candidates.first;
    ref.read(playbackProvider.notifier).requestSeek(clip.startTime + target);
  }

  Future<void> _openStateCurvePicker(TimelineClip initialClip) async {
    final liveClip = _clipById(initialClip.id, ref.read(editorProvider));
    if (liveClip == null) return;
    final localPosition =
        ref.read(playbackProvider).position - liveClip.startTime;
    final time = liveClip.keyframeStateTimes
        .where((t) => t <= localPosition)
        .lastOrNull;
    if (time == null || !liveClip.keyframeStateTimes.any((t) => t > time)) {
      SnackBarHelper.showInfo(
        context,
        'Move between two keyframes to choose their curve.',
      );
      return;
    }
    final selectedFrame = liveClip.keyframes.firstWhere(
      (keyframe) => keyframe.time.inMilliseconds == time.inMilliseconds,
    );
    final selectedPreset = timelineCurvePresets
        .where((preset) => preset.matches(selectedFrame))
        .firstOrNull;
    var openCustomGraph = false;
    final preset = await showModalBottomSheet<TimelineCurvePreset>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
      builder: (sheetContext) => ResizableEditorSheet(
        title: 'Curve to next state',
        subtitle: 'Timing between two keyframes',
        icon: Icons.show_chart_rounded,
        initialHeightFactor: 0.62,
        scrollable: false,
        contentPadding: EdgeInsets.zero,
        onClose: () => Navigator.pop(sheetContext),
        child: Column(
          children: [
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  childAspectRatio: 3.2,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                itemCount: timelineCurvePresets.length,
                itemBuilder: (context, index) {
                  final candidate = timelineCurvePresets[index];
                  return OutlinedButton.icon(
                    key: ValueKey('state_curve_${candidate.id}'),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: selectedPreset?.id == candidate.id
                          ? kAccent.withValues(alpha: 0.1)
                          : kSurfaceElevated,
                      side: BorderSide(
                        color: selectedPreset?.id == candidate.id
                            ? kAccent
                            : kBorder,
                      ),
                    ),
                    onPressed: () => Navigator.pop(sheetContext, candidate),
                    icon: Icon(
                      selectedPreset?.id == candidate.id
                          ? Icons.check_circle_rounded
                          : Icons.show_chart_rounded,
                      size: 17,
                    ),
                    label: Text(candidate.label),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    openCustomGraph = true;
                    Navigator.pop(sheetContext);
                  },
                  icon: const Icon(Icons.multiline_chart_rounded),
                  label: const Text('Open custom curve editor'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (preset == null && openCustomGraph) {
      final properties = _graphPropertiesForClip(
        ref.read(editorProvider).timeline,
        liveClip,
      );
      if (properties.isNotEmpty) {
        await _openKeyframeGraphEditor(
          liveClip,
          initialProperty: properties.first,
        );
      }
      return;
    }
    if (preset == null) return;
    ref
        .read(editorProvider.notifier)
        .setKeyframeStateCurve(
          clipId: liveClip.id,
          absolutePosition: liveClip.startTime + time,
          interpolation: preset.interpolation,
          curve: preset.curve,
        );
    if (mounted) {
      SnackBarHelper.showSuccess(
        context,
        '${preset.label} applied to the outgoing state.',
      );
    }
  }

  void _clearSelectedKeyframes(
    Set<TimelineKeyframeProperty> properties, {
    TimelineClip? targetClip,
  }) {
    final clip = targetClip ?? _toolSelectedClip();
    if (clip == null) return;
    ref
        .read(editorProvider.notifier)
        .updateClip(
          clip.id,
          (current) => current.copyWith(
            keyframes: current.keyframes
                .where((keyframe) => !properties.contains(keyframe.property))
                .toList(),
          ),
        );
  }

  List<TimelineKeyframeProperty> _graphPropertiesForClip(
    EditorTimeline timeline,
    TimelineClip clip,
  ) {
    final properties = <TimelineKeyframeProperty>[
      if (clip.supportsTransformKeyframes) ...const [
        TimelineKeyframeProperty.opacity,
        TimelineKeyframeProperty.scale,
        TimelineKeyframeProperty.rotation,
        TimelineKeyframeProperty.positionX,
        TimelineKeyframeProperty.positionY,
      ],
      if (clip.blur.isEnabled) TimelineKeyframeProperty.blurStrength,
      if (timeline.clipHasAudio(clip)) TimelineKeyframeProperty.volume,
    ];
    for (final keyframe in clip.keyframes) {
      final supported = switch (keyframe.property) {
        TimelineKeyframeProperty.volume => timeline.clipHasAudio(clip),
        TimelineKeyframeProperty.blurStrength => clip.blur.isEnabled,
        _ => clip.supportsTransformKeyframes,
      };
      if (supported && !properties.contains(keyframe.property)) {
        properties.add(keyframe.property);
      }
    }
    return properties;
  }

  Future<void> _openKeyframeGraphEditor(
    TimelineClip clip, {
    required TimelineKeyframeProperty initialProperty,
  }) async {
    final editorState = ref.read(editorProvider);
    final liveClip = _clipById(clip.id, editorState);
    final track = _trackForClip(liveClip, editorState);
    if (liveClip == null || track == null) return;
    if (track.isLocked) {
      SnackBarHelper.showInfo(context, 'Unlock the selected track first.');
      return;
    }
    final properties = _graphPropertiesForClip(editorState.timeline, liveClip);
    if (properties.isEmpty) {
      SnackBarHelper.showInfo(
        context,
        'This clip has no properties that can be animated.',
      );
      return;
    }
    // Open on a channel that is already animated rather than an empty one.
    final animated = {for (final frame in liveClip.keyframes) frame.property};
    final resolvedInitial =
        properties.contains(initialProperty) &&
            (animated.isEmpty || animated.contains(initialProperty))
        ? initialProperty
        : properties.firstWhere(
            animated.contains,
            orElse: () => properties.first,
          );

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: false,
      backgroundColor: Colors.transparent,
      enableDrag: false,
      builder: (sheetContext) => Consumer(
        builder: (context, sheetRef, _) {
          final state = sheetRef.watch(editorProvider);
          TimelineClip? currentClip;
          for (final candidateTrack in state.timeline.tracks) {
            for (final candidate in candidateTrack.clips) {
              if (candidate.id == liveClip.id) {
                currentClip = candidate;
                break;
              }
            }
            if (currentClip != null) break;
          }
          if (currentClip == null) {
            return ResizableEditorSheet(
              title: 'Keyframe graph',
              subtitle: 'The clip was removed from the timeline.',
              icon: Icons.multiline_chart_rounded,
              initialHeightFactor: 0.78,
              minHeightFactor: 0.52,
              maxHeightFactor: 0.94,
              scrollable: false,
              onClose: () => Navigator.pop(sheetContext),
              child: const Center(
                child: Text(
                  'Select another clip to continue.',
                  style: TextStyle(color: kTextSecondary),
                ),
              ),
            );
          }
          final currentProperties = _graphPropertiesForClip(
            state.timeline,
            currentClip,
          );
          final playback = sheetRef.watch(playbackProvider);
          return ResizableEditorSheet(
            title: 'Keyframe graph',
            subtitle: currentClip.label,
            icon: Icons.multiline_chart_rounded,
            initialHeightFactor: 0.78,
            minHeightFactor: 0.52,
            maxHeightFactor: 0.94,
            scrollable: false,
            contentPadding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
            onClose: () => Navigator.pop(sheetContext),
            child: KeyframeGraphEditor(
              clip: currentClip,
              properties: currentProperties,
              initialProperty: resolvedInitial,
              playhead: playback.position,
              frameRate: state.timeline.workspaceSettings.frameRate,
              onChanged: (keyframes, recordHistory) {
                sheetRef
                    .read(editorProvider.notifier)
                    .updateClip(
                      currentClip!.id,
                      (candidate) => candidate.copyWith(keyframes: keyframes),
                      recordHistory: recordHistory,
                    );
              },
              onSeek: (position) => sheetRef
                  .read(playbackProvider.notifier)
                  .requestSeek(position),
              onEditStart: () => sheetRef
                  .read(editorProvider.notifier)
                  .beginTimelineGestureEdit(),
              onEditEnd: () => sheetRef
                  .read(editorProvider.notifier)
                  .endTimelineGestureEdit(),
            ),
          );
        },
      ),
    );
  }

  Future<void> _setSelectedClipNote() async {
    final clip = _toolSelectedClip();
    if (clip == null) return;
    final controller = TextEditingController(text: clip.notes ?? '');
    final note = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clip note'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 4,
          decoration: const InputDecoration(
            hintText: 'What should you remember about this clip?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Save note'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || note == null) return;
    ref
        .read(editorProvider.notifier)
        .updateClip(
          clip.id,
          (current) => note.trim().isEmpty
              ? current.copyWith(clearNotes: true)
              : current.copyWith(notes: note.trim()),
        );
  }

  void _cycleSelectedClipColor() {
    final clip = _toolSelectedClip();
    if (clip == null) return;
    const colors = [
      Color(0x00000000),
      Color(0xFF4F8CFF),
      Color(0xFF9B6DFF),
      Color(0xFFEF7187),
      Color(0xFFF4B942),
      Color(0xFF44C38A),
    ];
    final current = colors.indexWhere(
      (color) => color.toARGB32() == clip.timelineColor.toARGB32(),
    );
    final next = colors[(current + 1) % colors.length];
    ref
        .read(editorProvider.notifier)
        .updateClip(
          clip.id,
          (currentClip) => currentClip.copyWith(timelineColor: next),
        );
  }

  void _copyClipAttributes() {
    final clip = _toolSelectedClip();
    if (clip == null) return;
    _rebuild(() => _clipAttributeClipboard = clip);
  }

  void _pasteClipAttributes() {
    final source = _clipAttributeClipboard;
    final editorState = ref.read(editorProvider);
    if (source == null || editorState.selectedClipIds.isEmpty) {
      SnackBarHelper.showInfo(
        context,
        'Copy clip attributes first, then select clips.',
      );
      return;
    }
    final selected = editorState.selectedClipIds;
    final timeline = editorState.timeline;
    final sourceHasAudio = timeline.clipHasAudio(source);
    final sourceIsFilterEffect =
        source.isEffect && source.effectKind == TimelineEffectKind.filter;
    final sourceIsBlurEffect =
        source.isEffect && source.effectKind == TimelineEffectKind.blur;
    final tracks = editorState.timeline.tracks.map((track) {
      if (track.isLocked) return track;
      return track.copyWith(
        clips: track.clips.map((clip) {
          if (!selected.contains(clip.id)) return clip;

          final targetHasAudio = timeline.clipHasAudio(clip);
          final targetIsFilterEffect =
              clip.isEffect && clip.effectKind == TimelineEffectKind.filter;
          final targetIsBlurEffect =
              clip.isEffect && clip.effectKind == TimelineEffectKind.blur;
          final copyFullTransform =
              source.supportsVisualEffects && clip.supportsVisualEffects;
          final copyBasicTransform =
              source.supportsTransform && clip.supportsTransform;
          final copyVisualSettings = copyFullTransform;
          final copyColor =
              (source.supportsVisualEffects || sourceIsFilterEffect) &&
              (clip.supportsVisualEffects || targetIsFilterEffect);
          final copyBlur =
              (source.supportsVisualEffects || sourceIsBlurEffect) &&
              (clip.supportsVisualEffects || targetIsBlurEffect);
          final copyAudio = sourceHasAudio && targetHasAudio;
          final ownsAudioOnLinkedLane =
              clip.type == TimelineTrackType.video &&
              _separatedAudioForVideo(timeline, clip.id) != null;
          final copySourceTiming =
              source.supportsSourceTiming && clip.supportsSourceTiming;
          final copyTransitions =
              source.supportsClipAnimation && clip.supportsClipAnimation;
          final copyFreeze =
              (source.type == TimelineTrackType.video ||
                  source.type == TimelineTrackType.gif) &&
              (clip.type == TimelineTrackType.video ||
                  clip.type == TimelineTrackType.gif);
          final copyDenoise =
              (source.type == TimelineTrackType.video || sourceHasAudio) &&
              (clip.type == TimelineTrackType.video || targetHasAudio);

          final copyTransformKeyframes =
              source.supportsTransformKeyframes &&
              clip.supportsTransformKeyframes;
          final copiedKeyframeProperties = <TimelineKeyframeProperty>{
            if (copyTransformKeyframes) ...[
              TimelineKeyframeProperty.opacity,
              TimelineKeyframeProperty.scale,
              TimelineKeyframeProperty.rotation,
              TimelineKeyframeProperty.positionX,
              TimelineKeyframeProperty.positionY,
            ],
            if (copyAudio) TimelineKeyframeProperty.volume,
            if (copyBlur) TimelineKeyframeProperty.blurStrength,
          };
          final nextKeyframes = clip.keyframes
              .where(
                (keyframe) =>
                    !copiedKeyframeProperties.contains(keyframe.property),
              )
              .toList();
          final copiedFramesByPropertyAndTime = <String, TimelineKeyframe>{};
          for (final keyframe in source.keyframes) {
            if (!copiedKeyframeProperties.contains(keyframe.property)) {
              continue;
            }
            final timeMs = keyframe.time.inMilliseconds
                .clamp(0, math.max(0, clip.duration.inMilliseconds))
                .toInt();
            copiedFramesByPropertyAndTime['${keyframe.property.name}:$timeMs'] =
                TimelineKeyframe(
                  time: Duration(milliseconds: timeMs),
                  property: keyframe.property,
                  value: keyframe.value,
                  interpolation: keyframe.interpolation,
                  curve: keyframe.curve,
                );
          }
          nextKeyframes.addAll(copiedFramesByPropertyAndTime.values);
          nextKeyframes.sort((a, b) => a.time.compareTo(b.time));

          var nextTransform = clip.transform;
          if (copyFullTransform) {
            nextTransform = source.transform;
          } else if (copyBasicTransform) {
            nextTransform = clip.transform.copyWith(
              offsetX: source.transform.offsetX,
              offsetY: source.transform.offsetY,
              scale: source.transform.scale,
            );
          }

          Duration? nextFreezeSourceTime = clip.freezeFrameSourceTime;
          if (copyFreeze) {
            if (!source.freezeFrame) {
              nextFreezeSourceTime = null;
            } else {
              final sourceSpanMs = math.max(
                1,
                source.sourceDuration.inMilliseconds > 0
                    ? source.sourceDuration.inMilliseconds
                    : (source.duration.inMilliseconds * source.playbackRate)
                          .round(),
              );
              final sourceOffsetMs =
                  (source.effectiveFreezeFrameSourceTime -
                          source.sourceStartTime)
                      .inMilliseconds
                      .clamp(0, sourceSpanMs - 1);
              final relativeOffset = sourceOffsetMs / sourceSpanMs;
              final targetSpanMs = math.max(
                1,
                clip.sourceDuration.inMilliseconds > 0
                    ? clip.sourceDuration.inMilliseconds
                    : (clip.duration.inMilliseconds * clip.playbackRate)
                          .round(),
              );
              nextFreezeSourceTime =
                  clip.sourceStartTime +
                  Duration(
                    milliseconds: (relativeOffset * (targetSpanMs - 1)).round(),
                  );
            }
          }

          return clip.copyWith(
            transform: nextTransform,
            audioMix: (copyAudio ? source.audioMix : clip.audioMix).copyWith(
              // Attribute paste must not reactivate the embedded stream after
              // ownership has moved to a separated audio clip.
              muted: ownsAudioOnLinkedLane
                  ? true
                  : (copyAudio ? source.audioMix.muted : clip.audioMix.muted),
            ),
            fitMode: copyVisualSettings ? source.fitMode : clip.fitMode,
            playbackRate: copySourceTiming
                ? source.playbackRate
                : clip.playbackRate,
            isReversed: copySourceTiming && clip.supportsReversePlayback
                ? source.isReversed
                : clip.isReversed,
            crop: copyVisualSettings ? source.crop : clip.crop,
            blur: copyBlur ? source.blur : clip.blur,
            colorAdjustments: copyColor
                ? source.colorAdjustments
                : clip.colorAdjustments,
            introTransition: copyTransitions
                ? source.introTransition
                : clip.introTransition,
            outroTransition: copyTransitions
                ? source.outroTransition
                : clip.outroTransition,
            keyframes: nextKeyframes,
            freezeFrame: copyFreeze ? source.freezeFrame : clip.freezeFrame,
            freezeFrameSourceTime: nextFreezeSourceTime,
            clearFreezeFrameSourceTime:
                copyFreeze && nextFreezeSourceTime == null,
            stabilize:
                source.type == TimelineTrackType.video &&
                    clip.type == TimelineTrackType.video
                ? source.stabilize
                : clip.stabilize,
            denoise: copyDenoise ? source.denoise : clip.denoise,
            chromaKeyEnabled: copyVisualSettings
                ? source.chromaKeyEnabled
                : clip.chromaKeyEnabled,
            chromaKeyColor: copyVisualSettings
                ? source.chromaKeyColor
                : clip.chromaKeyColor,
            chromaKeySimilarity: copyVisualSettings
                ? source.chromaKeySimilarity
                : clip.chromaKeySimilarity,
            timelineColor: source.timelineColor,
            autoDuck: copyAudio ? source.autoDuck : clip.autoDuck,
            duckAmount: copyAudio ? source.duckAmount : clip.duckAmount,
            duckAttackMs: copyAudio ? source.duckAttackMs : clip.duckAttackMs,
            duckReleaseMs: copyAudio
                ? source.duckReleaseMs
                : clip.duckReleaseMs,
            duckSidechainTrackIds: copyAudio
                ? source.duckSidechainTrackIds
                : clip.duckSidechainTrackIds,
            blendMode: copyVisualSettings ? source.blendMode : clip.blendMode,
          );
        }).toList(),
      );
    }).toList();
    ref
        .read(editorProvider.notifier)
        .setTimeline(editorState.timeline.copyWith(tracks: tracks));
  }
}
