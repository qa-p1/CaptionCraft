part of '../editor_screen.dart';

/// Canvas, speed ramp, translation and subtitle tool sheets.
extension _EditorProjectSheets on _EditorScreenState {
  Future<void> _openCanvasSettingsSheet() async {
    var canvas = ref.read(editorProvider).timeline.canvasSettings;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
      builder: (_) => StatefulBuilder(
        builder: (context, setSheetState) {
          void update(CanvasSettings next, {bool recordHistory = true}) {
            setSheetState(() => canvas = next);
            _updateCanvasSettings((_) => next, recordHistory: recordHistory);
          }

          const backgroundColors = [
            Colors.black,
            Color(0xFF111512),
            Color(0xFF202420),
            Color(0xFFF3F0E7),
            Color(0xFF17324D),
            Color(0xFF4A2318),
          ];
          return _buildEditorSheet(
            title: 'Canvas',
            subtitle: 'Format, background and guides',
            resizable: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sheetSectionTitle('Format'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: CanvasAspectRatioPreset.values.map((preset) {
                    final label = switch (preset) {
                      CanvasAspectRatioPreset.original => 'Original',
                      CanvasAspectRatioPreset.ratio16x9 => '16:9',
                      CanvasAspectRatioPreset.ratio9x16 => '9:16',
                      CanvasAspectRatioPreset.ratio1x1 => '1:1',
                      CanvasAspectRatioPreset.ratio4x5 => '4:5',
                    };
                    return ChoiceChip(
                      label: Text(label),
                      selected: canvas.aspectRatioPreset == preset,
                      onSelected: (_) {
                        update(canvas.copyWith(aspectRatioPreset: preset));
                        _rebuild(() {
                          _canvasAspectRatio = _canvasAspectRatioFromPreset(
                            preset,
                          );
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 20),
                _sheetSectionTitle('Background'),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  children: backgroundColors.map((color) {
                    final selected = canvas.backgroundColor == color;
                    return InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () =>
                          update(canvas.copyWith(backgroundColor: color)),
                      child: Container(
                        width: 38,
                        height: 38,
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
                                color: color.computeLuminance() > 0.5
                                    ? Colors.black
                                    : Colors.white,
                                size: 18,
                              )
                            : null,
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 18),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Title and action safe areas'),
                  subtitle: const Text('Preview guides are never exported'),
                  value: canvas.showSafeAreas,
                  onChanged: (value) =>
                      update(canvas.copyWith(showSafeAreas: value)),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Composition grid'),
                  subtitle: Text(
                    '${canvas.gridDivisions} × ${canvas.gridDivisions}',
                  ),
                  value: canvas.showGrid,
                  onChanged: (value) =>
                      update(canvas.copyWith(showGrid: value)),
                ),
                if (canvas.showGrid)
                  Slider(
                    value: canvas.gridDivisions.toDouble(),
                    min: 2,
                    max: 6,
                    divisions: 4,
                    label: '${canvas.gridDivisions}',
                    onChanged: (value) =>
                        update(canvas.copyWith(gridDivisions: value.round())),
                  ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Snap objects to guides'),
                  value: canvas.snapToGuides,
                  onChanged: (value) =>
                      update(canvas.copyWith(snapToGuides: value)),
                ),
                const SizedBox(height: 4),
                OutlinedButton.icon(
                  onPressed:
                      !canvas.showGrid &&
                          !canvas.showSafeAreas &&
                          !canvas.snapToGuides
                      ? null
                      : () => update(
                          canvas.copyWith(
                            showGrid: false,
                            showSafeAreas: false,
                            snapToGuides: false,
                          ),
                        ),
                  icon: const Icon(Icons.layers_clear_rounded),
                  label: const Text('Clear all guides'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openCreatorLab() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => CreatorLabScreen(projectName: _projectSnapshot.name),
      ),
    );
  }

  Future<void> _openSpeedRampSheet(TimelineClip clip) async {
    final preset = await showModalBottomSheet<SpeedRampPreset>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.3),
      builder: (_) => SpeedRampSheet(clip: clip),
    );
    if (preset == null || !mounted) return;
    final result = _timelineCommandController.applySpeedRamp(clip.id, preset);
    if (!result.succeeded) {
      SnackBarHelper.showError(context, result.error!);
      return;
    }
    _scheduleProjectSave(immediate: true, changeType: 'speed_ramp');
    SnackBarHelper.showSuccess(
      context,
      '${preset.label} ramp applied. Undo restores the original clip.',
    );
  }

  Future<void> _openTranslateCaptionsSheet() async {
    final entries = ref.read(subtitleProvider).entries;
    if (entries.isEmpty) {
      SnackBarHelper.showInfo(context, 'Add or generate captions first.');
      return;
    }
    final hasLockedSubtitleLane = ref
        .read(editorProvider)
        .timeline
        .tracks
        .any(
          (track) => track.type == TimelineTrackType.subtitle && track.isLocked,
        );
    if (hasLockedSubtitleLane) {
      SnackBarHelper.showInfo(
        context,
        'Unlock the subtitle track before translating captions.',
      );
      return;
    }
    if (!CaptionTranslationService.isConfigured) {
      final vault = ApiKeys.active;
      if (vault != null) {
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => ApiSettingsScreen(vault: vault),
          ),
        );
      }
      if (!mounted) return;
      if (!CaptionTranslationService.isConfigured) {
        SnackBarHelper.showInfo(
          context,
          'Connect Groq in Connected services to translate captions.',
        );
        return;
      }
    }
    final service = CaptionTranslationService();
    final translated = await showModalBottomSheet<List<SubtitleEntry>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.3),
      builder: (_) => TranslateCaptionsSheet(
        cueCount: entries.length,
        translate: (language, onProgress) => service.translate(
          entries,
          language: language,
          onProgress: onProgress,
        ),
      ),
    );
    if (translated == null || !mounted) return;
    // Captions edited while the request ran win: translating stale text
    // over them would silently discard the user's changes.
    final current = ref.read(subtitleProvider).entries;
    final unchanged =
        current.length == entries.length &&
        [
          for (var i = 0; i < current.length; i++)
            current[i].id == entries[i].id &&
                current[i].text == entries[i].text,
        ].every((same) => same);
    if (!unchanged) {
      SnackBarHelper.showWarning(
        context,
        'Captions changed while translating. Run Translate again.',
      );
      return;
    }
    final applied = ref
        .read(editorProvider.notifier)
        .replaceSubtitleEntries(translated);
    if (!applied) {
      SnackBarHelper.showInfo(
        context,
        'Unlock the subtitle track before translating captions.',
      );
      return;
    }
    _scheduleProjectSave(immediate: true, changeType: 'subtitles_translated');
    SnackBarHelper.showSuccess(
      context,
      'Translated ${translated.length} captions. Undo restores the original.',
    );
  }

  Future<void> _openSubtitleToolsSheet() async {
    final hasLockedSubtitleLane = ref
        .read(editorProvider)
        .timeline
        .tracks
        .any(
          (track) => track.type == TimelineTrackType.subtitle && track.isLocked,
        );
    if (hasLockedSubtitleLane) {
      SnackBarHelper.showInfo(
        context,
        'Unlock the subtitle track before editing captions.',
      );
      return;
    }
    Map<String, String> captionLaneMap() => {
      for (final track in ref.read(editorProvider).timeline.tracks)
        if (track.type == TimelineTrackType.subtitle)
          for (final clip in track.clips) clip.id: track.id,
    };
    var report = SubtitleQualityService.analyze(
      ref.read(subtitleProvider).entries,
      laneByEntryId: captionLaneMap(),
    );
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
      builder: (_) => StatefulBuilder(
        builder: (context, setSheetState) {
          void refreshReport() {
            setSheetState(() {
              report = SubtitleQualityService.analyze(
                ref.read(subtitleProvider).entries,
                laneByEntryId: captionLaneMap(),
              );
            });
          }

          return _buildEditorSheet(
            title: 'Caption workshop',
            subtitle:
                '${report.cueCount} cues • '
                '${report.averageCharactersPerSecond.toStringAsFixed(1)} avg CPS',
            resizable: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: report.isClean
                        ? kSuccess.withValues(alpha: 0.08)
                        : kWarning.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: report.isClean
                          ? kSuccess.withValues(alpha: 0.28)
                          : kWarning.withValues(alpha: 0.28),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        report.isClean
                            ? Icons.verified_rounded
                            : Icons.rule_rounded,
                        color: report.isClean ? kSuccess : kWarning,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          report.isClean
                              ? 'Captions pass readability checks'
                              : '${report.issues.length} readability issues found',
                          style: TextStyle(
                            color: kTextPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!report.isClean) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: SubtitleIssueType.values
                        .where((type) => report.countFor(type) > 0)
                        .map(
                          (type) => Chip(
                            label: Text(
                              '${_subtitleIssueLabel(type)} '
                              '${report.countFor(type)}',
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
                const SizedBox(height: 14),
                _sheetSectionTitle('Edit'),
                const SizedBox(height: 8),
                _sheetListAction(
                  icon: Icons.search_rounded,
                  title: 'Find and replace',
                  subtitle: 'Change repeated words across every cue',
                  onTap: () async {
                    await _showSubtitleFindReplaceDialog();
                    refreshReport();
                  },
                ),
                _sheetListAction(
                  icon: Icons.translate_rounded,
                  title: 'Translate',
                  subtitle: 'Into another language, keeping every timing',
                  onTap: () async {
                    await _openTranslateCaptionsSheet();
                    refreshReport();
                  },
                ),
                _sheetListAction(
                  icon: Icons.more_time_rounded,
                  title: 'Shift all timings',
                  subtitle: 'Move the complete subtitle track earlier or later',
                  onTap: () async {
                    await _showSubtitleShiftDialog();
                    refreshReport();
                  },
                ),
                _sheetListAction(
                  icon: Icons.auto_fix_high_rounded,
                  title: 'Normalize spacing',
                  subtitle: 'Clean repeated spaces and ragged line breaks',
                  onTap: () {
                    ref.read(subtitleProvider.notifier).normalizeText();
                    refreshReport();
                  },
                ),
                _sheetListAction(
                  icon: Icons.format_line_spacing_rounded,
                  title: 'Resolve overlaps',
                  subtitle: 'Insert an 80ms gap where cues collide',
                  onTap: () {
                    ref
                        .read(subtitleProvider.notifier)
                        .fixOverlaps(laneByEntryId: captionLaneMap());
                    refreshReport();
                  },
                ),
                const SizedBox(height: 14),
                _sheetSectionTitle('Case'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: SubtitleTextCase.values.map((textCase) {
                    return ActionChip(
                      label: Text(switch (textCase) {
                        SubtitleTextCase.sentence => 'Sentence',
                        SubtitleTextCase.upper => 'UPPER',
                        SubtitleTextCase.lower => 'lower',
                        SubtitleTextCase.title => 'Title Case',
                      }),
                      onPressed: () {
                        ref
                            .read(subtitleProvider.notifier)
                            .convertCase(textCase);
                        refreshReport();
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () {
                    final playhead = ref.read(playbackProvider).position;
                    final duration = ref.read(editorProvider).timeline.duration;
                    final end = playhead + const Duration(seconds: 2);
                    ref
                        .read(subtitleProvider.notifier)
                        .addEntry(playhead, end > duration ? duration : end);
                    refreshReport();
                  },
                  icon: const Icon(Icons.add_comment_rounded),
                  label: const Text('Add cue at playhead'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _showSubtitleFindReplaceDialog() async {
    final findController = TextEditingController();
    final replaceController = TextEditingController();
    var matchCase = false;
    final shouldReplace = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Find and replace'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: findController,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Find'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: replaceController,
                decoration: const InputDecoration(labelText: 'Replace with'),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Match case'),
                value: matchCase,
                onChanged: (value) =>
                    setDialogState(() => matchCase = value ?? false),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Replace all'),
            ),
          ],
        ),
      ),
    );
    if (shouldReplace == true) {
      final count = ref
          .read(subtitleProvider.notifier)
          .replaceText(
            query: findController.text,
            replacement: replaceController.text,
            matchCase: matchCase,
          );
      if (mounted) {
        SnackBarHelper.showInfo(context, '$count replacements made');
      }
    }
    findController.dispose();
    replaceController.dispose();
  }

  Future<void> _showSubtitleShiftDialog() async {
    final controller = TextEditingController(text: '0');
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Shift subtitle timings'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(signed: true),
          decoration: const InputDecoration(
            labelText: 'Milliseconds',
            helperText: 'Negative moves cues earlier',
            prefixText: '± ',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    controller.dispose();
    final milliseconds = int.tryParse(result?.trim() ?? '');
    if (milliseconds == null || milliseconds == 0) return;
    ref
        .read(subtitleProvider.notifier)
        .shiftAll(
          Duration(milliseconds: milliseconds),
          projectDuration: ref.read(editorProvider).timeline.duration,
        );
  }

  void _validateReplacementLocks(EditorTimeline timeline, TimelineClip clip) {
    if (!timeline.tracks
        .expand((track) => track.clips)
        .any((item) => item.id == clip.id)) {
      throw StateError('The selected clip was removed.');
    }
    if (timeline.tracks.any(
      (track) =>
          track.isLocked &&
          track.clips.any(
            (item) =>
                item.id == clip.id ||
                item.linkedClipId == clip.id ||
                item.separatedAudioSourceClipId == clip.id,
          ),
    )) {
      throw StateError('Unlock every linked track before replacing footage.');
    }
  }
}
