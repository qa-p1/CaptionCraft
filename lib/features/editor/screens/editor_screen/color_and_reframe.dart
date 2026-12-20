part of '../editor_screen.dart';

/// Color correction, tracking, auto reframe and color management.
extension _EditorColorAndReframe on _EditorScreenState {
  Future<void> _openColorAdjustmentsSheet(TimelineClip initialClip) async {
    final initialState = ref.read(editorProvider);
    final initialTrack = _trackForClip(initialClip, initialState);
    final isFilterEffect =
        initialClip.isEffect &&
        initialClip.effectKind == TimelineEffectKind.filter;
    if (initialTrack == null ||
        initialTrack.isLocked ||
        (!isFilterEffect && !initialClip.supportsVisualEffects)) {
      return;
    }
    var clip = _clipById(initialClip.id, initialState) ?? initialClip;
    var showScopes = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
      builder: (_) => StatefulBuilder(
        builder: (context, setSheetState) {
          void update(
            ClipColorAdjustments Function(ClipColorAdjustments current)
            mapper, {
            bool recordHistory = true,
          }) {
            _updateTimelineClip(
              clip,
              (current) => current.copyWith(
                colorAdjustments: mapper(current.colorAdjustments),
              ),
              recordHistory: recordHistory,
            );
            final latest = _clipById(clip.id, ref.read(editorProvider));
            if (latest != null) setSheetState(() => clip = latest);
          }

          final adjustments = clip.colorAdjustments;
          final currentTimeline = ref.read(editorProvider).timeline;
          final sourcePath = currentTimeline.assetForClip(clip)?.sourcePath;
          final lutLibrary = [...currentTimeline.colorManagement.luts]
            ..sort((first, second) {
              final byFavorite = (second.favorite ? 1 : 0).compareTo(
                first.favorite ? 1 : 0,
              );
              if (byFavorite != 0) return byFavorite;
              final byFolder = first.folder.toLowerCase().compareTo(
                second.folder.toLowerCase(),
              );
              return byFolder != 0
                  ? byFolder
                  : first.name.toLowerCase().compareTo(
                      second.name.toLowerCase(),
                    );
            });
          final appliedLut = lutLibrary
              .where((lut) => lut.path == adjustments.lutPath)
              .firstOrNull;
          Widget adjustmentSlider({
            required String label,
            required double value,
            required double minimum,
            required double maximum,
            required ClipColorAdjustments Function(double value) mapper,
            String Function(double value)? formatter,
            double neutral = 0,
          }) {
            final format =
                formatter ?? (candidate) => '${(candidate * 100).round()}%';
            final changed = (value - neutral).abs() > 0.0005;
            return Column(
              children: [
                _sheetSliderHeader(
                  label,
                  format(value),
                  onReset: changed
                      ? () => update((_) => mapper(neutral))
                      : null,
                ),
                SliderTheme(
                  data: neutralOriginSliderTheme(
                    context,
                    neutral: neutral,
                    minimum: minimum,
                    maximum: maximum,
                  ),
                  child: Slider(
                    value: value.clamp(minimum, maximum).toDouble(),
                    min: minimum,
                    max: maximum,
                    divisions: 100,
                    label: format(value),
                    semanticFormatterCallback: format,
                    onChangeStart: (_) => ref
                        .read(editorProvider.notifier)
                        .beginTimelineGestureEdit(),
                    onChanged: (next) =>
                        update((_) => mapper(next), recordHistory: false),
                    onChangeEnd: (_) => ref
                        .read(editorProvider.notifier)
                        .endTimelineGestureEdit(),
                  ),
                ),
              ],
            );
          }

          return _buildEditorSheet(
            title: 'Color correction',
            subtitle: 'Light and color for this clip',
            resizable: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Scopes analyse frames continuously, so they stay closed
                // until asked for and the sliders come first.
                if (sourcePath?.trim().isNotEmpty == true) ...[
                  InkWell(
                    key: const ValueKey('color_scopes_toggle'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setSheetState(() => showScopes = !showScopes),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.ssid_chart_rounded,
                            size: 18,
                            color: kTextSecondary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(child: _sheetSectionTitle('Video scopes')),
                          Text(
                            showScopes ? 'Hide' : 'Show',
                            style: const TextStyle(
                              color: kAccent,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Icon(
                            showScopes
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            color: kAccent,
                            size: 20,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (showScopes) ...[
                    const SizedBox(height: 6),
                    VideoScopesPanel(
                      key: ValueKey('scopes_${clip.id}'),
                      clip: clip,
                      sourcePath: sourcePath!.trim(),
                    ),
                  ],
                  const SizedBox(height: 10),
                ],
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey('project_color_management'),
                    onPressed: _openColorManagementSheet,
                    icon: const Icon(Icons.hdr_on_rounded),
                    label: const Text(
                      'Project color & HDR settings',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                _sheetSectionTitle('Light'),
                adjustmentSlider(
                  label: 'Exposure',
                  value: adjustments.exposure,
                  minimum: -4,
                  maximum: 4,
                  formatter: (value) => '${value.toStringAsFixed(2)} EV',
                  mapper: (value) => adjustments.copyWith(exposure: value),
                ),
                adjustmentSlider(
                  label: 'Brightness',
                  value: adjustments.brightness,
                  minimum: -1,
                  maximum: 1,
                  mapper: (value) => adjustments.copyWith(brightness: value),
                ),
                adjustmentSlider(
                  label: 'Contrast',
                  value: adjustments.contrast,
                  minimum: 0.1,
                  maximum: 3,
                  formatter: (value) => '${value.toStringAsFixed(2)}×',
                  neutral: 1,
                  mapper: (value) => adjustments.copyWith(contrast: value),
                ),
                const SizedBox(height: 8),
                _sheetSectionTitle('Tone'),
                adjustmentSlider(
                  label: 'Highlights',
                  value: adjustments.highlights,
                  minimum: -1,
                  maximum: 1,
                  mapper: (value) => adjustments.copyWith(highlights: value),
                ),
                adjustmentSlider(
                  label: 'Shadows',
                  value: adjustments.shadows,
                  minimum: -1,
                  maximum: 1,
                  mapper: (value) => adjustments.copyWith(shadows: value),
                ),
                adjustmentSlider(
                  label: 'Whites',
                  value: adjustments.whites,
                  minimum: -1,
                  maximum: 1,
                  mapper: (value) => adjustments.copyWith(whites: value),
                ),
                adjustmentSlider(
                  label: 'Blacks',
                  value: adjustments.blacks,
                  minimum: -1,
                  maximum: 1,
                  mapper: (value) => adjustments.copyWith(blacks: value),
                ),
                const SizedBox(height: 8),
                _sheetSectionTitle('Color'),
                adjustmentSlider(
                  label: 'Saturation',
                  value: adjustments.saturation,
                  minimum: 0,
                  maximum: 3,
                  formatter: (value) => '${value.toStringAsFixed(2)}×',
                  neutral: 1,
                  mapper: (value) => adjustments.copyWith(saturation: value),
                ),
                adjustmentSlider(
                  label: 'Vibrance',
                  value: adjustments.vibrance,
                  minimum: -1,
                  maximum: 1,
                  mapper: (value) => adjustments.copyWith(vibrance: value),
                ),
                adjustmentSlider(
                  label: 'Temperature',
                  value: adjustments.temperature,
                  minimum: -1,
                  maximum: 1,
                  mapper: (value) => adjustments.copyWith(temperature: value),
                ),
                adjustmentSlider(
                  label: 'Tint',
                  value: adjustments.tint,
                  minimum: -1,
                  maximum: 1,
                  mapper: (value) => adjustments.copyWith(tint: value),
                ),
                adjustmentSlider(
                  label: 'Hue',
                  value: adjustments.hue,
                  minimum: -180,
                  maximum: 180,
                  formatter: (value) => '${value.round()}°',
                  mapper: (value) => adjustments.copyWith(hue: value),
                ),
                adjustmentSlider(
                  label: 'Gamma',
                  value: adjustments.gamma,
                  minimum: 0.1,
                  maximum: 4,
                  formatter: (value) => value.toStringAsFixed(2),
                  neutral: 1,
                  mapper: (value) => adjustments.copyWith(gamma: value),
                ),
                const SizedBox(height: 8),
                _sheetSectionTitle('RGB channels'),
                adjustmentSlider(
                  label: 'Red gain',
                  value: adjustments.redGain,
                  minimum: 0,
                  maximum: 3,
                  formatter: (value) => '${value.toStringAsFixed(2)}×',
                  neutral: 1,
                  mapper: (value) => adjustments.copyWith(redGain: value),
                ),
                adjustmentSlider(
                  label: 'Green gain',
                  value: adjustments.greenGain,
                  minimum: 0,
                  maximum: 3,
                  formatter: (value) => '${value.toStringAsFixed(2)}×',
                  neutral: 1,
                  mapper: (value) => adjustments.copyWith(greenGain: value),
                ),
                adjustmentSlider(
                  label: 'Blue gain',
                  value: adjustments.blueGain,
                  minimum: 0,
                  maximum: 3,
                  formatter: (value) => '${value.toStringAsFixed(2)}×',
                  neutral: 1,
                  mapper: (value) => adjustments.copyWith(blueGain: value),
                ),
                const SizedBox(height: 12),
                AdvancedColorControls(
                  adjustments: adjustments,
                  onChanged: (value, {required recordHistory}) =>
                      update((_) => value, recordHistory: recordHistory),
                  onGestureStart: () => ref
                      .read(editorProvider.notifier)
                      .beginTimelineGestureEdit(),
                  onGestureEnd: () => ref
                      .read(editorProvider.notifier)
                      .endTimelineGestureEdit(),
                  onPickNeutralReference: () async {
                    if (sourcePath?.trim().isNotEmpty != true) {
                      SnackBarHelper.showWarning(
                        context,
                        'The source media is unavailable.',
                      );
                      return;
                    }
                    try {
                      final playback = ref.read(playbackProvider).position;
                      final sampled = await pickNeutralReferenceColor(
                        context: context,
                        sourcePath: sourcePath!.trim(),
                        sourcePosition: _sourcePositionForTimelineClip(
                          clip,
                          playback,
                        ),
                      );
                      if (sampled == null || !context.mounted) return;
                      final red = sampled.r;
                      final green = sampled.g;
                      final blue = sampled.b;
                      final temperatureCorrection = ((blue - red) * 1.65)
                          .clamp(-1.0, 1.0)
                          .toDouble();
                      final tintCorrection = ((green - (red + blue) / 2) * 1.65)
                          .clamp(-1.0, 1.0)
                          .toDouble();
                      update(
                        (current) => current.copyWith(
                          temperature:
                              (current.temperature + temperatureCorrection)
                                  .clamp(-1.0, 1.0)
                                  .toDouble(),
                          tint: (current.tint + tintCorrection)
                              .clamp(-1.0, 1.0)
                              .toDouble(),
                        ),
                      );
                    } catch (error) {
                      if (context.mounted) {
                        SnackBarHelper.showError(
                          context,
                          error.toString().replaceFirst('Exception: ', ''),
                        );
                      }
                    }
                  },
                  onPickQualifierReference:
                      sourcePath?.trim().isNotEmpty != true
                      ? null
                      : () async {
                          try {
                            final playback = ref
                                .read(playbackProvider)
                                .position;
                            final sampled = await pickFrameReferenceColor(
                              context: context,
                              sourcePath: sourcePath!.trim(),
                              sourcePosition: _sourcePositionForTimelineClip(
                                clip,
                                playback,
                              ),
                              title: 'Qualifier eyedropper',
                              instruction:
                                  'Tap the color you want to isolate and correct.',
                              actionLabel: 'Use sampled color',
                            );
                            if (sampled == null || !context.mounted) return;
                            update(
                              (current) => current.copyWith(
                                qualifier: current.qualifier.copyWith(
                                  enabled: true,
                                  skinTone: false,
                                  color: sampled.toARGB32(),
                                ),
                              ),
                            );
                          } catch (error) {
                            if (context.mounted) {
                              SnackBarHelper.showError(
                                context,
                                error.toString().replaceFirst(
                                  'Exception: ',
                                  '',
                                ),
                              );
                            }
                          }
                        },
                  onTrackQualifierMask:
                      adjustments.qualifier.spatialMask == null ||
                          sourcePath?.trim().isNotEmpty != true
                      ? null
                      : () async {
                          final tracked = await _trackColorQualifierMask(
                            clip,
                            adjustments.qualifier.spatialMask!,
                          );
                          if (tracked != null && context.mounted) {
                            update(
                              (current) => current.copyWith(
                                qualifier: current.qualifier.copyWith(
                                  spatialMask: tracked,
                                ),
                              ),
                            );
                          }
                        },
                ),
                const SizedBox(height: 8),
                _sheetSectionTitle('LUT'),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  key: ValueKey('clip_lut_${appliedLut?.id ?? 'none'}'),
                  initialValue: appliedLut?.id ?? '__none__',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Project LUT library',
                    prefixIcon: Icon(Icons.color_lens_outlined),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '__none__',
                      child: Text('No LUT'),
                    ),
                    for (final lut in lutLibrary)
                      DropdownMenuItem(
                        value: lut.id,
                        child: Text(
                          '${lut.favorite ? '★ ' : ''}${lut.folder} / ${lut.name}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    ref
                        .read(editorProvider.notifier)
                        .applyLutToClip(
                          clip.id,
                          value == '__none__' ? null : value,
                        );
                    final latest = _clipById(clip.id, ref.read(editorProvider));
                    if (latest != null) setSheetState(() => clip = latest);
                  },
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () async {
                        final result = await FilePicker.platform.pickFiles(
                          type: FileType.custom,
                          allowedExtensions: const ['cube', '3dl'],
                          allowMultiple: false,
                        );
                        final selectedPath = result?.files.single.path;
                        if (selectedPath == null || !mounted) return;
                        try {
                          await validateLutFile(selectedPath);
                          final durablePath =
                              await MediaImportService.persistFile(
                                selectedPath,
                                originalFileName: path.basename(selectedPath),
                                forceCopy: true,
                              );
                          ref
                              .read(editorProvider.notifier)
                              .importAndApplyLutToClip(
                                clipId: clip.id,
                                sourcePath: durablePath,
                                name: path.basenameWithoutExtension(
                                  selectedPath,
                                ),
                              );
                        } catch (error) {
                          if (context.mounted) {
                            SnackBarHelper.showError(
                              context,
                              'Could not import LUT: $error',
                            );
                          }
                          return;
                        }
                        final latest = _clipById(
                          clip.id,
                          ref.read(editorProvider),
                        );
                        if (latest != null && context.mounted) {
                          setSheetState(() => clip = latest);
                        }
                      },
                      icon: const Icon(Icons.file_open_outlined),
                      label: const Text('Import LUT'),
                    ),
                    if (appliedLut != null)
                      OutlinedButton.icon(
                        onPressed: () {
                          ref
                              .read(editorProvider.notifier)
                              .updateLutAsset(
                                appliedLut.id,
                                (lut) => lut.copyWith(favorite: !lut.favorite),
                              );
                          setSheetState(() {});
                        },
                        icon: Icon(
                          appliedLut.favorite
                              ? Icons.star_rounded
                              : Icons.star_border_rounded,
                        ),
                        label: Text(
                          appliedLut.favorite ? 'Favorited' : 'Favorite',
                        ),
                      ),
                    if (appliedLut != null)
                      OutlinedButton.icon(
                        key: const ValueKey('organize_applied_lut'),
                        onPressed: () async {
                          final organization = await _editLutOrganization(
                            appliedLut,
                          );
                          if (organization == null || !context.mounted) return;
                          ref
                              .read(editorProvider.notifier)
                              .updateLutAsset(
                                appliedLut.id,
                                (lut) => lut.copyWith(
                                  name: organization.name,
                                  folder: organization.folder,
                                  favorite: organization.favorite,
                                ),
                              );
                          setSheetState(() {});
                        },
                        icon: const Icon(Icons.folder_outlined),
                        label: const Text('Organize'),
                      ),
                  ],
                ),
                if (adjustments.lutPath?.trim().isNotEmpty == true)
                  adjustmentSlider(
                    label: 'LUT intensity',
                    value: adjustments.lutIntensity,
                    minimum: 0,
                    maximum: 1,
                    mapper: (value) =>
                        adjustments.copyWith(lutIntensity: value),
                  ),
                const SizedBox(height: 8),
                _sheetSectionTitle('Finish'),
                adjustmentSlider(
                  label: 'Fade',
                  value: adjustments.fade,
                  minimum: 0,
                  maximum: 1,
                  mapper: (value) => adjustments.copyWith(fade: value),
                ),
                adjustmentSlider(
                  label: 'Vignette',
                  value: adjustments.vignette,
                  minimum: 0,
                  maximum: 1,
                  mapper: (value) => adjustments.copyWith(vignette: value),
                ),
                adjustmentSlider(
                  label: 'Sharpen',
                  value: adjustments.sharpen,
                  minimum: 0,
                  maximum: 1,
                  mapper: (value) => adjustments.copyWith(sharpen: value),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => update((_) => const ClipColorAdjustments()),
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: const Text('Reset color correction'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Tracks [initialMask] from [relativeUs] into [clip] to its end, mapping
  /// the timeline span onto the source with the clip's speed and direction.
  Future<MaskTrackingResult> _trackClipForward(
    TimelineClip clip, {
    required String sourcePath,
    required int relativeUs,
    required EditorEffectMask initialMask,
    void Function(double progress)? onProgress,
  }) {
    final remainingUs = clip.duration.inMicroseconds - relativeUs;
    final rate = clip.playbackRate.clamp(0.25, 4).toDouble();
    final declaredSpanUs = clip.sourceDuration.inMicroseconds > 0
        ? clip.sourceDuration.inMicroseconds
        : (clip.duration.inMicroseconds * rate).round();
    final remainingSourceUs = math.min(
      (remainingUs * rate).round(),
      declaredSpanUs,
    );
    final sourceStartOffsetUs = clip.isReversed
        ? math.max(
            0,
            declaredSpanUs - (relativeUs * rate).round() - remainingSourceUs,
          )
        : math.min(declaredSpanUs, (relativeUs * rate).round());
    return MaskTrackingService.trackForward(
      sourcePath: sourcePath,
      sourceStartTime:
          clip.sourceStartTime + Duration(microseconds: sourceStartOffsetUs),
      sourceDuration: Duration(microseconds: remainingSourceUs),
      timelineOffset: Duration(microseconds: relativeUs),
      timelineDuration: Duration(microseconds: remainingUs),
      playbackRate: rate,
      reversed: clip.isReversed,
      initialMask: initialMask,
      onProgress: onProgress,
    );
  }

  Future<void> _openAutoReframeSheet(TimelineClip clip) async {
    final editorState = ref.read(editorProvider);
    final liveClip = _clipById(clip.id, editorState) ?? clip;
    final track = _trackForClip(liveClip, editorState);
    if (track == null || track.isLocked) {
      SnackBarHelper.showInfo(
        context,
        'Unlock the track to reframe this clip.',
      );
      return;
    }
    final quarterTurns = liveClip.transform.rotation / (math.pi / 2);
    if ((quarterTurns - quarterTurns.round()).abs() > 0.001 ||
        quarterTurns.round().isOdd) {
      SnackBarHelper.showInfo(
        context,
        'Reset the clip\'s rotation before reframing it.',
      );
      return;
    }
    final timeline = editorState.timeline;
    final sourcePath = timeline.assetForClip(liveClip)?.sourcePath?.trim();
    if (sourcePath == null ||
        sourcePath.isEmpty ||
        !await File(sourcePath).exists()) {
      if (mounted) {
        SnackBarHelper.showWarning(
          context,
          'This clip\'s media is offline. Relink it to reframe.',
        );
      }
      return;
    }
    final asset = timeline.assetForClip(liveClip);
    var width = (asset?.metadata['width'] as num?)?.toDouble() ?? 0;
    var height = (asset?.metadata['height'] as num?)?.toDouble() ?? 0;
    if (width <= 0 || height <= 0) {
      try {
        final info = await FFmpegService.getMediaInfo(sourcePath);
        width = (info['width'] as num?)?.toDouble() ?? 0;
        height = (info['height'] as num?)?.toDouble() ?? 0;
      } catch (_) {
        // Reported below.
      }
    }
    if (!mounted) return;
    if (width <= 0 || height <= 0) {
      SnackBarHelper.showError(
        context,
        'The size of this clip\'s media could not be read.',
      );
      return;
    }
    final isVideo = liveClip.type == TimelineTrackType.video;
    final playhead = ref.read(playbackProvider).position;
    final relativeUs =
        playhead >= liveClip.startTime && playhead < liveClip.endTime
        ? (playhead - liveClip.startTime).inMicroseconds
        : 0;
    final framePosition =
        liveClip.startTime + Duration(microseconds: relativeUs);
    String? framePath;
    Future<ImageProvider?> loadFrame() async {
      if (!isVideo) return FileImage(File(sourcePath));
      try {
        framePath = await FFmpegService.extractVideoFrame(
          sourcePath,
          position: _sourcePositionForTimelineClip(liveClip, framePosition),
        );
        return FileImage(File(framePath!));
      } catch (_) {
        return null;
      }
    }

    Future<List<AutoReframeSample>> trackSubject(
      Rect box,
      ValueChanged<double> onProgress,
    ) async {
      if (liveClip.duration.inMicroseconds - relativeUs <
          const Duration(milliseconds: 200).inMicroseconds) {
        throw StateError(
          'Move the playhead earlier in the clip to follow the subject.',
        );
      }
      final result = await _trackClipForward(
        liveClip,
        sourcePath: sourcePath,
        relativeUs: relativeUs,
        initialMask: EditorEffectMask(
          x: box.left,
          y: box.top,
          width: box.width,
          height: box.height,
        ),
        onProgress: onProgress,
      );
      return [
        for (final frame in result.keyframes)
          AutoReframeSample(
            time: frame.time,
            centerX: frame.x + frame.width / 2,
            centerY: frame.y + frame.height / 2,
            confidence: frame.confidence,
          ),
      ];
    }

    final AutoReframeResult? result;
    try {
      result = await showModalBottomSheet<AutoReframeResult>(
        context: context,
        isScrollControlled: true,
        enableDrag: false,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.3),
        builder: (_) => AutoReframeSheet(
          clip: liveClip,
          sourceAspect: width / height,
          currentCanvas: timeline.canvasSettings.aspectRatioPreset,
          frame: loadFrame(),
          track: isVideo ? trackSubject : null,
          frameTimeLabel: isVideo
              ? 'Frame at ${_formatEditorDuration(Duration(microseconds: relativeUs))} '
                    'into the clip'
              : null,
        ),
      );
    } finally {
      final path = framePath;
      if (path != null) {
        unawaited(File(path).delete().then((_) {}, onError: (Object _) {}));
      }
    }
    if (result == null || !mounted) return;
    _applyAutoReframe(liveClip.id, result);
  }

  void _applyAutoReframe(String clipId, AutoReframeResult result) {
    final editorState = ref.read(editorProvider);
    final timeline = editorState.timeline;
    final tracks = [
      for (final track in timeline.tracks)
        track.copyWith(
          clips: [
            for (final clip in track.clips)
              clip.id == clipId
                  ? AutoReframePlanner.apply(clip, result.plan)
                  : clip,
          ],
        ),
    ];
    final canvasChanged =
        timeline.canvasSettings.aspectRatioPreset != result.target;
    ref
        .read(editorProvider.notifier)
        .setTimeline(
          timeline.copyWith(
            tracks: tracks,
            canvasSettings: canvasChanged
                ? timeline.canvasSettings.copyWith(
                    aspectRatioPreset: result.target,
                  )
                : null,
          ),
        );
    if (canvasChanged) {
      _rebuild(() {
        _canvasAspectRatio = _canvasAspectRatioFromPreset(result.target);
      });
    }
    _scheduleProjectSave(immediate: true, changeType: 'auto_reframe');
    final shape = autoReframeLabelOf(result.target);
    SnackBarHelper.showSuccess(
      context,
      result.plan.moves
          ? 'Reframed to $shape. The frame follows your subject.'
          : 'Reframed to $shape.',
    );
  }

  Future<EditorEffectMask?> _trackColorQualifierMask(
    TimelineClip clip,
    EditorEffectMask mask,
  ) async {
    final timeline = ref.read(editorProvider).timeline;
    final liveClip = _clipById(clip.id, ref.read(editorProvider)) ?? clip;
    final sourcePath = timeline.assetForClip(liveClip)?.sourcePath?.trim();
    if (sourcePath == null ||
        sourcePath.isEmpty ||
        !await File(sourcePath).exists()) {
      if (mounted) {
        SnackBarHelper.showWarning(
          context,
          'The source video is unavailable for tracking.',
        );
      }
      return null;
    }
    final playhead = ref.read(playbackProvider).position;
    final relativeUs = (playhead - liveClip.startTime).inMicroseconds
        .clamp(0, liveClip.duration.inMicroseconds)
        .toInt();
    final remainingUs = liveClip.duration.inMicroseconds - relativeUs;
    if (remainingUs < const Duration(milliseconds: 200).inMicroseconds) {
      if (mounted) {
        SnackBarHelper.showInfo(
          context,
          'Move the playhead earlier to track forward.',
        );
      }
      return null;
    }
    if (mounted) {
      SnackBarHelper.showInfo(context, 'Tracking qualifier mask…');
    }
    try {
      final result = await _trackClipForward(
        liveClip,
        sourcePath: sourcePath,
        relativeUs: relativeUs,
        initialMask: mask,
      );
      if (mounted) {
        SnackBarHelper.showSuccess(
          context,
          'Tracked ${result.keyframes.length} samples '
          '(${(result.averageConfidence * 100).round()}% confidence).',
        );
      }
      return mask.copyWith(
        trackingEnabled: true,
        trackingTargetId: liveClip.id,
        trackingKeyframes: [
          ...mask.trackingKeyframes.where(
            (frame) => frame.time.inMicroseconds < relativeUs,
          ),
          ...result.keyframes,
        ],
      );
    } catch (error) {
      if (mounted) {
        SnackBarHelper.showError(
          context,
          error.toString().replaceFirst('Exception: ', ''),
        );
      }
      return null;
    }
  }

  Future<void> _openColorManagementSheet() async {
    var settings = ref.read(editorProvider).timeline.colorManagement;
    const outputSpaces = <EditorColorSpace>[
      EditorColorSpace.sdr709,
      EditorColorSpace.hlg,
      EditorColorSpace.pq,
      EditorColorSpace.wideGamut,
    ];
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
      builder: (_) => StatefulBuilder(
        builder: (context, setSheetState) {
          void update(
            EditorColorManagementSettings next, {
            bool recordHistory = true,
          }) {
            setSheetState(() => settings = next);
            final notifier = ref.read(editorProvider.notifier);
            notifier.setTimeline(
              ref.read(editorProvider).timeline.copyWith(colorManagement: next),
              recordHistory: recordHistory,
              gestureUpdate: ref.read(editorProvider).isTimelineGestureEditing,
            );
          }

          Widget slider({
            required String label,
            required double value,
            required double minimum,
            required double maximum,
            required ValueChanged<double> onChanged,
          }) {
            return Column(
              children: [
                _sheetSliderHeader(label, '${value.round()} nits'),
                Slider(
                  value: value.clamp(minimum, maximum).toDouble(),
                  min: minimum,
                  max: maximum,
                  divisions: 100,
                  onChangeStart: (_) => ref
                      .read(editorProvider.notifier)
                      .beginTimelineGestureEdit(),
                  onChanged: onChanged,
                  onChangeEnd: (_) => ref
                      .read(editorProvider.notifier)
                      .endTimelineGestureEdit(),
                ),
              ],
            );
          }

          return _buildEditorSheet(
            title: 'Color management',
            subtitle:
                'Camera transforms, working gamut, tone mapping and HDR delivery',
            resizable: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sheetSectionTitle('Project pipeline'),
                const SizedBox(height: 8),
                DropdownButtonFormField<EditorColorSpace>(
                  key: ValueKey('working_${settings.workingSpace.name}'),
                  initialValue: settings.workingSpace,
                  decoration: const InputDecoration(
                    labelText: 'Working color space',
                    prefixIcon: Icon(Icons.workspaces_outline),
                  ),
                  items: [
                    for (final space in outputSpaces)
                      DropdownMenuItem(
                        value: space,
                        child: Text(_editorColorSpaceLabel(space)),
                      ),
                  ],
                  onChanged: (space) {
                    if (space != null) {
                      update(settings.copyWith(workingSpace: space));
                    }
                  },
                ),
                const SizedBox(height: 10),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Automatic camera Log transform'),
                  subtitle: const Text(
                    'Interpret detected Log footage before grading',
                  ),
                  value: settings.automaticLogTransform,
                  onChanged: (value) =>
                      update(settings.copyWith(automaticLogTransform: value)),
                ),
                const SizedBox(height: 12),
                _sheetSectionTitle('Delivery'),
                const SizedBox(height: 8),
                DropdownButtonFormField<EditorColorSpace>(
                  key: ValueKey('output_${settings.outputSpace.name}'),
                  initialValue: settings.outputSpace,
                  decoration: const InputDecoration(
                    labelText: 'Output color space',
                    prefixIcon: Icon(Icons.tv_rounded),
                  ),
                  items: [
                    for (final space in outputSpaces)
                      DropdownMenuItem(
                        value: space,
                        child: Text(_editorColorSpaceLabel(space)),
                      ),
                  ],
                  onChanged: (space) {
                    if (space == null) return;
                    update(
                      settings.copyWith(
                        outputSpace: space,
                        preserveHdr: space == EditorColorSpace.sdr709
                            ? false
                            : settings.preserveHdr,
                      ),
                    );
                  },
                ),
                SwitchListTile.adaptive(
                  key: const ValueKey('preserve_hdr_export'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Preserve HDR on export'),
                  subtitle: Text(
                    settings.outputSpace == EditorColorSpace.sdr709
                        ? 'Choose HLG, PQ, or wide gamut output first'
                        : 'Encode 10-bit HEVC with matching color metadata',
                  ),
                  value: settings.preserveHdr,
                  onChanged: settings.outputSpace == EditorColorSpace.sdr709
                      ? null
                      : (value) =>
                            update(settings.copyWith(preserveHdr: value)),
                ),
                slider(
                  label: 'Reference white',
                  value: settings.referenceWhiteNits,
                  minimum: 80,
                  maximum: 500,
                  onChanged: (value) => update(
                    settings.copyWith(referenceWhiteNits: value),
                    recordHistory: false,
                  ),
                ),
                slider(
                  label: 'Mastering peak',
                  value: settings.peakLuminanceNits,
                  minimum: 100,
                  maximum: 4000,
                  onChanged: (value) => update(
                    settings.copyWith(peakLuminanceNits: value),
                    recordHistory: false,
                  ),
                ),
                DropdownButtonFormField<EditorToneMapMode>(
                  key: ValueKey('tone_map_${settings.toneMapMode.name}'),
                  initialValue: settings.toneMapMode,
                  decoration: const InputDecoration(
                    labelText: 'HDR-to-SDR tone map',
                    prefixIcon: Icon(Icons.tonality_rounded),
                  ),
                  items: [
                    for (final mode in EditorToneMapMode.values)
                      DropdownMenuItem(
                        value: mode,
                        child: Text(switch (mode) {
                          EditorToneMapMode.hable => 'Hable (filmic)',
                          EditorToneMapMode.reinhard => 'Reinhard',
                          EditorToneMapMode.mobius => 'Mobius',
                        }),
                      ),
                  ],
                  onChanged: (mode) {
                    if (mode != null) {
                      update(settings.copyWith(toneMapMode: mode));
                    }
                  },
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: kSurfaceElevated,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: kBorder),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        settings.preserveHdr
                            ? Icons.hdr_on_rounded
                            : Icons.hdr_off_rounded,
                        color: settings.preserveHdr ? kAccent : kTextSecondary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          settings.preserveHdr
                              ? 'HDR delivery uses HEVC Main 10, yuv420p10le, and explicit Rec.2020 transfer/primaries metadata.'
                              : 'Preview and export tone-map into SDR Rec.709 when HDR preservation is off.',
                          style: const TextStyle(
                            color: kTextSecondary,
                            fontSize: 10,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
