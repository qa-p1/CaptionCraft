part of '../editor_screen.dart';

/// Markers, tracks, proxies, subtitle files, export and caption generation.
extension _EditorProjectCommands on _EditorScreenState {
  void _splitEveryTrackAtPlayhead() {
    final position = ref.read(playbackProvider).position;
    final ids = ref
        .read(editorProvider)
        .timeline
        .tracks
        .expand((track) => track.clips)
        .where((clip) => clip.startTime < position && clip.endTime > position)
        .map((clip) => clip.id)
        .toList();
    ref.read(editorProvider.notifier).runAsSingleEdit(() {
      for (final id in ids) {
        final live = _clipById(id, ref.read(editorProvider));
        if (live != null) _splitClipAtPlayhead(live);
      }
    });
    if (ids.isEmpty) {
      SnackBarHelper.showInfo(context, 'No clips cross the playhead.');
    }
  }

  void _generateBeatMarkers() {
    final timeline = ref.read(editorProvider).timeline;
    final duration = timeline.duration;
    if (duration <= Duration.zero) return;
    final markers = [...timeline.markers];
    for (var ms = 0; ms <= duration.inMilliseconds; ms += 500) {
      if (markers.any(
        (marker) =>
            marker.type == TimelineMarkerType.beat &&
            (marker.position.inMilliseconds - ms).abs() < 40,
      )) {
        continue;
      }
      markers.add(
        TimelineMarker(
          position: Duration(milliseconds: ms),
          label: 'Beat ${ms ~/ 500 + 1}',
          type: TimelineMarkerType.beat,
          color: const Color(0xFF67E8F9),
        ),
      );
    }
    ref
        .read(editorProvider.notifier)
        .setTimeline(
          timeline.copyWith(
            markers: markers..sort((a, b) => a.position.compareTo(b.position)),
          ),
        );
  }

  void _addChapterMarker() {
    final timeline = ref.read(editorProvider).timeline;
    final position = ref.read(playbackProvider).position;
    final marker = TimelineMarker(
      position: position,
      label:
          'Chapter ${timeline.markers.where((marker) => marker.type == TimelineMarkerType.chapter).length + 1}',
      type: TimelineMarkerType.chapter,
      color: const Color(0xFFF59E0B),
    );
    ref
        .read(editorProvider.notifier)
        .setTimeline(timeline.copyWith(markers: [...timeline.markers, marker]));
  }

  void _clearAllMarkers() {
    final timeline = ref.read(editorProvider).timeline;
    if (timeline.markers.isEmpty) return;
    ref
        .read(editorProvider.notifier)
        .setTimeline(timeline.copyWith(markers: const []));
  }

  Future<void> _chooseProjectFrameRate() async {
    final current = ref
        .read(editorProvider)
        .timeline
        .workspaceSettings
        .frameRate;
    final selected = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Project frame rate'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final rate in const [24, 25, 30, 50, 60])
              ListTile(
                leading: Icon(
                  rate == current
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  color: rate == current ? kAccent : kTextSecondary,
                ),
                title: Text('$rate fps'),
                onTap: () => Navigator.pop(dialogContext, rate),
              ),
          ],
        ),
      ),
    );
    if (!mounted || selected == null) return;
    _toggleWorkspace((settings) => settings.copyWith(frameRate: selected));
  }

  void _selectAllClips() {
    final ids = ref
        .read(editorProvider)
        .timeline
        .tracks
        .expand((track) => track.clips)
        .map((clip) => clip.id);
    ref.read(editorProvider.notifier).selectClipIds(ids);
  }

  void _nudgeSelectedClips(int direction) {
    final editorState = ref.read(editorProvider);
    final selected = editorState.selectedClipIds;
    if (selected.isEmpty) return;
    final frameMs = math.max(
      1,
      (1000 / editorState.timeline.workspaceSettings.frameRate).round(),
    );
    final requestedDeltaMs = frameMs * direction;
    final movableClips = editorState.timeline.tracks
        .where((track) => !track.isLocked)
        .expand((track) => track.clips)
        .where((clip) => selected.contains(clip.id))
        .toList();
    if (movableClips.isEmpty) return;
    final earliestStartMs = movableClips
        .map((clip) => clip.startTime.inMilliseconds)
        .reduce(math.min);
    // Clamp the group once so clips at zero do not collapse spacing between
    // independently-clamped selected clips.
    final effectiveDeltaMs = math.max(requestedDeltaMs, -earliestStartMs);
    if (effectiveDeltaMs == 0) return;
    final nextTracks = editorState.timeline.tracks.map((track) {
      if (track.isLocked) return track;
      return track.copyWith(
        clips: track.clips.map((clip) {
          if (!selected.contains(clip.id)) return clip;
          final start = clip.startTime.inMilliseconds + effectiveDeltaMs;
          return clip.copyWith(
            startTime: Duration(milliseconds: start),
            endTime: Duration(
              milliseconds: start + clip.duration.inMilliseconds,
            ),
          );
        }).toList(),
      );
    }).toList();
    final nextTimeline = editorState.timeline.copyWith(tracks: nextTracks);
    if (nextTimeline.hasTrackOverlaps) {
      SnackBarHelper.showInfo(
        context,
        'The selection cannot move through another clip on the same track.',
      );
      return;
    }
    ref.read(editorProvider.notifier).setTimeline(nextTimeline);
    ref
        .read(subtitleProvider.notifier)
        .syncFromTimeline(nextTimeline.subtitleEntries);
  }

  Future<void> _renameSelectedTrack() async {
    final editorState = ref.read(editorProvider);
    final track = editorState.timeline.tracks
        .where((candidate) => candidate.id == editorState.selectedTrackId)
        .firstOrNull;
    if (track == null) return;
    final controller = TextEditingController(text: track.name);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename track'),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || name == null) return;
    ref.read(editorProvider.notifier).renameTrack(track.id, name);
  }

  void _duplicateSelectedTrack() {
    final trackId = ref.read(editorProvider).selectedTrackId;
    if (trackId == null) return;
    ref.read(editorProvider.notifier).duplicateTrack(trackId);
  }

  void _moveSelectedTrack(int direction) {
    final trackId = ref.read(editorProvider).selectedTrackId;
    if (trackId == null) return;
    ref.read(editorProvider.notifier).reorderTrack(trackId, direction);
  }

  void _toggleWorkspace(
    TimelineWorkspaceSettings Function(TimelineWorkspaceSettings current)
    mapper,
  ) {
    ref.read(editorProvider.notifier).setWorkspaceSettings(mapper);
  }

  Future<void> _choosePreviewMediaQuality() async {
    final current = ref
        .read(editorProvider)
        .timeline
        .workspaceSettings
        .previewMediaQuality;
    final selected = await showDialog<PreviewMediaQuality>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Preview media quality'),
        content: RadioGroup<PreviewMediaQuality>(
          groupValue: current,
          onChanged: (value) => Navigator.of(dialogContext).pop(value),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RadioListTile(
                value: PreviewMediaQuality.auto,
                title: Text('Auto'),
                subtitle: Text('Use a valid proxy when available'),
              ),
              RadioListTile(
                value: PreviewMediaQuality.proxy,
                title: Text('Prefer proxies'),
                subtitle: Text('Fall back to originals while proxies build'),
              ),
              RadioListTile(
                value: PreviewMediaQuality.original,
                title: Text('Original media'),
                subtitle: Text('Always decode the source file'),
              ),
            ],
          ),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    _toggleWorkspace(
      (settings) => settings.copyWith(previewMediaQuality: selected),
    );
  }

  Future<void> _generateProjectProxies() async {
    final startingTimeline = ref.read(editorProvider).timeline;
    final candidates = startingTimeline.assets.where((asset) {
      final sourcePath = asset.sourcePath?.trim();
      return asset.type == EditorAssetType.video &&
          sourcePath != null &&
          sourcePath.isNotEmpty &&
          File(sourcePath).existsSync();
    }).toList();
    if (candidates.isEmpty) {
      SnackBarHelper.showInfo(context, 'No local video sources need proxies');
      return;
    }

    SnackBarHelper.showInfo(
      context,
      'Building ${candidates.length} editing ${candidates.length == 1 ? 'proxy' : 'proxies'}…',
    );
    final resultByAssetId = <String, TimelineProxyMediaResult>{};
    var completed = 0;
    for (final asset in candidates) {
      final result = await TimelineProxyMediaService.instance.ensureProxy(
        asset,
      );
      if (!mounted) return;
      if (result != null) {
        resultByAssetId[asset.id] = result;
        completed++;
      }
    }
    var applied = 0;
    if (resultByAssetId.isNotEmpty) {
      final current = ref.read(editorProvider).timeline;
      final startingQuality =
          startingTimeline.workspaceSettings.previewMediaQuality;
      final currentSettings = current.workspaceSettings;
      final nextAssets = current.assets.map((asset) {
        final result = resultByAssetId[asset.id];
        if (result == null ||
            !TimelineProxyMediaService.resultMatchesAsset(result, asset)) {
          return asset;
        }
        applied++;
        return asset.copyWith(
          metadata: {...asset.metadata, 'proxyMedia': result.toMetadata()},
        );
      }).toList();
      if (applied > 0) {
        ref
            .read(editorProvider.notifier)
            .setTimeline(
              current.copyWith(
                assets: nextAssets,
                workspaceSettings:
                    currentSettings.previewMediaQuality == startingQuality
                    ? currentSettings.copyWith(
                        previewMediaQuality: PreviewMediaQuality.auto,
                      )
                    : currentSettings,
              ),
            );
      }
    }
    if (!mounted) return;
    if (applied == candidates.length) {
      SnackBarHelper.showSuccess(context, '$applied editing proxies ready');
    } else {
      SnackBarHelper.showInfo(
        context,
        '$applied of ${candidates.length} editing proxies ready'
        '${completed > applied ? ' (${completed - applied} source changes skipped)' : ''}',
      );
    }
  }

  Future<void> _exportSubtitleFile(String format) async {
    final state = ref.read(subtitleProvider);
    String? generatedPath;
    try {
      generatedPath = format == 'srt'
          ? await SubtitleExportService.generateSrt(state.entries)
          : await SubtitleExportService.generateVtt(state.entries);

      final generatedFile = File(generatedPath);
      if (!await generatedFile.exists() || await generatedFile.length() == 0) {
        throw Exception(
          'Generated ${format.toUpperCase()} file is empty. Cannot export.',
        );
      }

      final savePath = await _resolveSubtitleExportPath(format);
      if (savePath == null) return;

      final outputFile = File(savePath);
      final bytes = await generatedFile.readAsBytes();
      if (await outputFile.exists()) {
        await outputFile.delete();
      }
      await outputFile.create(recursive: true);
      await outputFile.writeAsBytes(bytes, flush: true);

      final outputSize = await outputFile.length();
      if (outputSize == 0) {
        throw Exception(
          '${format.toUpperCase()} export failed (0 KB output file).',
        );
      }

      if (!mounted) return;
      SnackBarHelper.showSuccess(
        context,
        '${format.toUpperCase()} exported to:\n$savePath',
      );
    } catch (e) {
      if (!mounted) return;
      SnackBarHelper.showError(context, 'Export failed: $e');
    } finally {
      if (generatedPath != null) {
        try {
          final temporaryFile = File(generatedPath);
          if (await temporaryFile.exists()) await temporaryFile.delete();
        } catch (_) {
          // The delivered subtitle file is independent from its temp source.
        }
      }
    }
  }

  Future<String?> _resolveSubtitleExportPath(String format) async {
    final safeProjectName = _safeProjectName();
    final fileName = '${safeProjectName}_subtitles.$format';

    if (Platform.isAndroid || Platform.isIOS) {
      final Directory baseDir = Platform.isAndroid
          ? (await getExternalStorageDirectory() ?? await appDataDirectory())
          : await appDataDirectory();

      final exportDir = Directory(
        path.join(baseDir.path, 'CaptionCraft', 'exports'),
      );
      if (!await exportDir.exists()) {
        await exportDir.create(recursive: true);
      }
      return path.join(exportDir.path, fileName);
    }

    final picked = await FilePicker.platform.saveFile(
      dialogTitle: 'Save ${format.toUpperCase()} file',
      fileName: fileName,
      type: FileType.custom,
      allowedExtensions: [format],
    );
    if (picked == null) return null;

    // Some Android storage providers return content:// URIs; fallback to app export dir.
    if (picked.startsWith('content://')) {
      final fallbackDir = await appDataDirectory();
      final exportDir = Directory(path.join(fallbackDir.path, 'exports'));
      if (!await exportDir.exists()) {
        await exportDir.create(recursive: true);
      }
      return path.join(exportDir.path, fileName);
    }

    return picked;
  }

  Future<void> _importSubtitleFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['srt', 'vtt'],
        allowMultiple: false,
      );

      if (result == null || result.files.isEmpty) return;
      final filePath = result.files.first.path;
      if (filePath == null) return;
      final subtitleFile = File(filePath);
      if (!await subtitleFile.exists()) {
        throw Exception('The selected subtitle file is no longer available.');
      }
      if (await subtitleFile.length() > 10 * 1024 * 1024) {
        throw Exception('Subtitle files must be smaller than 10 MB.');
      }

      final lowerPath = filePath.toLowerCase();
      final parsedEntries = lowerPath.endsWith('.vtt')
          ? await SubtitleExportService.importVtt(filePath)
          : await SubtitleExportService.importSrt(filePath);

      if (parsedEntries.isEmpty) {
        if (!mounted) return;
        SnackBarHelper.showWarning(context, 'No subtitles found in file');
        return;
      }

      final editorState = ref.read(editorProvider);
      final compositionDuration = editorState.timeline.duration;
      final entries = SubtitleExportService.clampEntriesToDuration(
        parsedEntries,
        compositionDuration,
      );
      if (entries.isEmpty) {
        if (!mounted) return;
        SnackBarHelper.showWarning(
          context,
          'No imported subtitles overlap this project.',
        );
        return;
      }

      final imported = ref
          .read(editorProvider.notifier)
          .replaceSubtitleEntries(entries);
      if (!imported) {
        if (!mounted) return;
        SnackBarHelper.showInfo(
          context,
          'Unlock the subtitle track before importing captions.',
        );
        return;
      }
      _scheduleProjectSave(immediate: true, changeType: 'subtitles_imported');
      if (!mounted) return;
      SnackBarHelper.showSuccess(
        context,
        entries.length == parsedEntries.length
            ? 'Imported ${entries.length} subtitles'
            : 'Imported ${entries.length}; skipped cues outside the project',
      );
    } catch (e) {
      if (!mounted) return;
      SnackBarHelper.showError(context, 'Import failed: $e');
    }
  }

  void _showExportDialog() {
    showDialog(
      context: context,
      builder: (_) => ExportDialog(
        hasWorkArea:
            ref
                    .read(editorProvider)
                    .timeline
                    .workspaceSettings
                    .normalizedWorkAreaStart !=
                null &&
            ref
                    .read(editorProvider)
                    .timeline
                    .workspaceSettings
                    .normalizedWorkAreaEnd !=
                null,
        stillFramePosition: ref.read(playbackProvider).position,
        timeline: ref.read(editorProvider).timeline,
        projectName: widget.project.name,
        onExport: (settings) {
          Navigator.pop(context);
          unawaited(_openExportVideoScreen(settings));
        },
      ),
    );
  }

  Future<void> _openExportVideoScreen(ExportSettings settings) async {
    String? destinationPath;
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      try {
        final extension = settings.fileExtension;
        final safeName = widget.project.name
            .replaceAll(RegExp(r'[^\w\- ]+'), '')
            .trim();
        destinationPath = await FilePicker.platform.saveFile(
          dialogTitle: settings.isStillFrame
              ? 'Save frame'
              : settings.isAudioOnly
              ? 'Export audio'
              : settings.isGif
              ? 'Export GIF'
              : 'Export video',
          fileName:
              '${safeName.isEmpty ? 'CaptionCraft' : safeName}'
              '${settings.isStillFrame ? ' frame ${settings.stillFramePosition.inSeconds}s' : ''}'
              '.$extension',
          type: FileType.custom,
          allowedExtensions: [extension],
        );
        if (destinationPath == null || !mounted) return;
        if (path.extension(destinationPath).toLowerCase() != '.$extension') {
          destinationPath += '.$extension';
        }
        final fallback = PortalAwareFilePicker.lastFallbackSavePath;
        if (fallback != null && mounted) {
          SnackBarHelper.showInfo(
            context,
            'No file dialog on this desktop. Saving to $fallback',
          );
        }
      } catch (error) {
        if (mounted) {
          SnackBarHelper.showError(
            context,
            'Could not choose export destination: $error',
          );
        }
        return;
      }
    }
    if (!mounted) return;
    final subtitleState = ref.read(subtitleProvider);
    final editorState = ref.read(editorProvider);
    final timeline = editorState.timeline.mergeSubtitleEntries(
      subtitles: subtitleState.entries,
      globalStyle: subtitleState.globalStyle,
    );
    final projectSnapshot = _projectSnapshot.copyWith(
      subtitles: List<SubtitleEntry>.from(subtitleState.entries),
      globalStyle: subtitleState.globalStyle,
      timeline: timeline,
      lastModifiedAt: DateTime.now(),
    );
    final exportedPath = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => ExportVideoScreen(
          destinationPath: destinationPath,
          project: projectSnapshot,
          timeline: timeline,
          settings: settings,
          entries: List<SubtitleEntry>.from(subtitleState.entries),
          globalStyle: subtitleState.globalStyle,
        ),
      ),
    );
    if (!mounted) return;
    final persistedProject = await ProjectLocalStorage.loadProject(
      widget.project.id,
      ownerUid: _projectSnapshot.ownerUid ?? _currentUserUid,
    );
    if (persistedProject != null) {
      _projectSnapshot = persistedProject;
    } else if (exportedPath != null) {
      _projectSnapshot = projectSnapshot.copyWith(
        lastExportPath: exportedPath,
        lastModifiedAt: DateTime.now(),
      );
    }
  }

  Future<void> _openCaptionsWorkflow() async {
    final state = ref.read(editorProvider);
    final selected = _selectedClipFromState(state);
    if (selected?.type == TimelineTrackType.subtitle) {
      _rebuild(() => _dockCategory = 'Caption tools');
      _openStylePanelSheet(context);
      return;
    }
    await _handleGenerateSubtitles();
    if (mounted) {
      _rebuild(() {
        _dockSelectionId = ref.read(editorProvider).selectedClipId;
        _dockCategory = 'Caption tools';
      });
    }
  }

  bool _openExistingSourceCaptions(TimelineClip source) {
    final timeline = ref.read(editorProvider).timeline;
    final sourceIds = {
      source.id,
      if (source.separatedAudioSourceClipId != null)
        source.separatedAudioSourceClipId!,
    };
    for (final track in timeline.tracks) {
      final captions = track.clips
          .where(
            (c) =>
                c.type == TimelineTrackType.subtitle &&
                sourceIds.contains(c.linkedClipId),
          )
          .toList();
      if (captions.isEmpty) continue;
      final notifier = ref.read(editorProvider.notifier);
      notifier.selectTrack(track.id);
      notifier.selectClip(captions.first.id);
      ref.read(subtitleProvider.notifier).selectEntry(captions.first.id);
      ref.read(playbackProvider.notifier).requestSeek(captions.first.startTime);
      _openStylePanelSheet(context);
      return true;
    }
    return false;
  }

  Future<void> _handleGenerateSubtitles() async {
    if (_isGeneratingSubtitles) return;
    _rebuild(() => _isGeneratingSubtitles = true);
    try {
      final timeline = ref.read(editorProvider).timeline;
      final selected = _selectedClipFromState(ref.read(editorProvider));
      final targetClip = selected != null && timeline.clipHasAudio(selected)
          ? selected
          : await _chooseCaptionSourceClip(timeline);
      if (targetClip == null || !mounted) return;
      if (targetClip.type == TimelineTrackType.subtitle) {
        ref.read(editorProvider.notifier)
          ..selectTrack(targetClip.trackId)
          ..selectClip(targetClip.id);
        ref.read(subtitleProvider.notifier).selectEntry(targetClip.id);
        ref.read(playbackProvider.notifier).requestSeek(targetClip.startTime);
        _openStylePanelSheet(context);
        return;
      }
      if (_openExistingSourceCaptions(targetClip)) return;

      if (!GroqService.isConfigured) {
        final vault = ApiKeys.active;
        if (vault != null) {
          await Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => ApiSettingsScreen(vault: vault),
            ),
          );
        }
        if (!mounted || !GroqService.isConfigured) return;
      }

      await _generateSubtitlesForMediaClip(targetClip, timeline);
    } finally {
      if (mounted) {
        _rebuild(() => _isGeneratingSubtitles = false);
      } else {
        _isGeneratingSubtitles = false;
      }
    }
  }

  Future<TimelineClip?> _chooseCaptionSourceClip(
    EditorTimeline timeline,
  ) async {
    final captionSources =
        timeline.tracks
            .expand((track) => track.clips)
            .where((clip) => timeline.clipHasAudio(clip))
            .toList()
          ..sort((a, b) {
            final startCompare = a.startTime.compareTo(b.startTime);
            if (startCompare != 0) return startCompare;
            return a.type.index.compareTo(b.type.index);
          });

    // Include imported/manual caption tracks that have no source association.
    for (final track in timeline.tracks) {
      final captions = track.clips.where(
        (c) => c.type == TimelineTrackType.subtitle,
      );
      if (captions.isNotEmpty &&
          captions.every(
            (c) =>
                c.linkedClipId == null ||
                !captionSources.any((source) => source.id == c.linkedClipId),
          )) {
        captionSources.add(captions.first);
      }
    }
    if (captionSources.isEmpty) {
      SnackBarHelper.showInfo(
        context,
        'Add a video or audio clip before generating captions.',
      );
      return null;
    }

    return showFixedEditorSheet<TimelineClip>(
      context: context,
      title: 'Choose caption source',
      subtitle: 'Style existing captions or transcribe a new source',
      icon: Icons.closed_caption_rounded,
      heightFactor: 0.56,
      scrollable: false,
      contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
      builder: (sheetContext) => ListView.separated(
        itemCount: captionSources.length,
        separatorBuilder: (_, _) => const SizedBox(height: 7),
        itemBuilder: (_, index) {
          final clip = captionSources[index];
          final isAudio = clip.type == TimelineTrackType.audio;
          return AppPanel(
            padding: EdgeInsets.zero,
            color: kSurfaceElevated,
            child: ListTile(
              leading: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: kSurfaceHigh,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  isAudio
                      ? Icons.graphic_eq_rounded
                      : Icons.movie_creation_outlined,
                  color: isAudio ? kInfo : kAccent,
                  size: 19,
                ),
              ),
              title: Text(
                clip.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${clip.type == TimelineTrackType.subtitle || timeline.tracks.expand((t) => t.clips).any((c) => c.type == TimelineTrackType.subtitle && c.linkedClipId == clip.id) ? 'Edit captions' : 'Generate captions'} · '
                '${SubtitleEntry.formatDisplayTime(clip.startTime)} – '
                '${SubtitleEntry.formatDisplayTime(clip.endTime)}',
              ),
              trailing: const Icon(Icons.chevron_right_rounded, size: 19),
              onTap: () => Navigator.pop(sheetContext, clip),
            ),
          );
        },
      ),
    );
  }

  Future<void> _generateSubtitlesForMediaClip(
    TimelineClip targetClip,
    EditorTimeline timeline,
  ) async {
    if (!mounted) return;
    final requestState = ref.read(editorProvider);
    final requestOwnerUid = ref.read(currentUserProvider)?.uid;
    timeline = requestState.timeline;
    final liveSource = _clipById(targetClip.id, requestState);
    if (liveSource == null) return;
    targetClip = liveSource;
    if (_openExistingSourceCaptions(targetClip)) return;
    final captionRouting = resolveCaptionTrackRouting(
      timeline: timeline,
      sourceClip: targetClip,
    );
    if (captionRouting.isBlocked) {
      SnackBarHelper.showInfo(
        context,
        'Unlock ${captionRouting.blockingTrack!.name} before replacing these captions.',
      );
      return;
    }
    final subtitleTrack = captionRouting.destination;
    if (subtitleTrack == null ||
        !subtitleTrack.acceptsClipType(TimelineTrackType.subtitle)) {
      SnackBarHelper.showInfo(
        context,
        'Add or unlock a subtitle track before generating captions.',
      );
      return;
    }

    final mediaPath = resolveCaptionMediaPath(
      timeline: timeline,
      sourceClip: targetClip,
      legacyBaseVideoPath: widget.project.videoPath,
    );
    if (mediaPath.isEmpty) {
      SnackBarHelper.showError(
        context,
        'Media source is missing for this clip.',
      );
      return;
    }

    if (!GroqService.isConfigured) {
      SnackBarHelper.showError(
        context,
        'Add your Groq key in Settings → Connected services.',
      );
      return;
    }

    if (!mounted) return;
    final pipeline = TranscriptionPipeline();
    final processingNavigator = Navigator.of(context);
    var processingClosed = false;
    var cancellationRequested = false;
    late final MaterialPageRoute<void> processingRoute;

    void closeProcessingRoute() {
      if (processingClosed) return;
      processingClosed = true;
      if (processingNavigator.mounted && processingRoute.isActive) {
        processingNavigator.removeRoute(processingRoute);
      }
    }

    processingRoute = MaterialPageRoute<void>(
      builder: (_) => ProcessingScreen(
        progressStream: pipeline.progressStream,
        onCancel: () {
          cancellationRequested = true;
          pipeline.cancel();
          closeProcessingRoute();
        },
      ),
    );
    unawaited(
      processingNavigator.push<void>(processingRoute).whenComplete(() {
        if (!processingClosed) {
          cancellationRequested = true;
          pipeline.cancel();
        }
        processingClosed = true;
      }),
    );

    try {
      final generatedEntries = await pipeline.transcribeVideoSegment(
        videoPath: mediaPath,
        startTime: targetClip.sourceStartTime,
        clipDuration: targetClip.sourceDuration,
      );

      if (generatedEntries == null || generatedEntries.isEmpty) {
        closeProcessingRoute();
        if (cancellationRequested) return;
        if (mounted) {
          SnackBarHelper.showInfo(
            context,
            'No subtitles detected for this clip.',
          );
        }
        return;
      }

      if (!mounted || cancellationRequested || processingClosed) {
        closeProcessingRoute();
        return;
      }
      final currentState = ref.read(editorProvider);
      if (currentState.projectId != requestState.projectId ||
          ref.read(currentUserProvider)?.uid != requestOwnerUid) {
        closeProcessingRoute();
        return;
      }
      final update = buildGeneratedCaptionUpdate(
        requestedSource: targetClip,
        requestedMediaPath: mediaPath,
        currentTimeline: currentState.timeline,
        currentEntries: ref.read(subtitleProvider).entries,
        generatedEntries: generatedEntries,
        legacyBaseVideoPath: widget.project.videoPath,
      );
      ref
          .read(editorProvider.notifier)
          .replaceTimelineAndSubtitleEntries(
            timeline: update.timeline,
            entries: update.entries,
          );
      _scheduleProjectSave(immediate: true, changeType: 'subtitles_generated');

      closeProcessingRoute();
      if (mounted) {
        SnackBarHelper.showSuccess(
          context,
          'Generated ${generatedEntries.length} captions for ${targetClip.label}',
        );
      }
    } catch (e) {
      closeProcessingRoute();
      if (mounted && !cancellationRequested) {
        SnackBarHelper.showError(
          context,
          e.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      pipeline.dispose();
    }
  }
}
