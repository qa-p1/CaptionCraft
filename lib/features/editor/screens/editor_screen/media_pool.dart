part of '../editor_screen.dart';

/// Media pool import, relink, review and replace.
extension _EditorMediaPool on _EditorScreenState {
  Future<void> _importMediaPool() async {
    if (_importingPool) return;
    _rebuild(() => _importingPool = true);
    try {
      final picked = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: FileType.custom,
        allowedExtensions: MediaPoolService.extensions,
      );
      if (picked == null || !mounted) return;
      final result = await MediaPoolService.importFiles(
        picked.files.map((file) => file.path).whereType<String>().toList(),
        existingAssets: ref.read(editorProvider).timeline.assets,
        onProgress: (completed, total) {
          if (mounted) {
            _rebuild(
              () => _mediaImportStatus = 'Importing $completed / $total',
            );
          }
        },
      );
      if (!mounted) return;
      final timeline = ref.read(editorProvider).timeline;
      if (result.assets.isNotEmpty) {
        ref
            .read(editorProvider.notifier)
            .setTimeline(
              timeline.copyWith(assets: [...timeline.assets, ...result.assets]),
            );
      }
      if (result.failures.isNotEmpty) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(
              '${result.assets.length} imported · ${result.failures.length} failed',
            ),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Text(
                  result.failures.entries
                      .map(
                        (entry) =>
                            '${path.basename(entry.key)}: ${entry.value}',
                      )
                      .join('\n\n'),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Done'),
              ),
            ],
          ),
        );
      } else {
        SnackBarHelper.showSuccess(
          context,
          result.assets.isEmpty
              ? 'These files are already in the media pool.'
              : '${result.assets.length} files added to the media pool',
        );
      }
    } catch (error) {
      if (mounted) {
        SnackBarHelper.showError(context, 'Could not import media: $error');
      }
    } finally {
      if (mounted) {
        _rebuild(() {
          _importingPool = false;
          _mediaImportStatus = null;
        });
      }
    }
  }

  Future<void> _relinkClipSource(TimelineClip clip) async {
    final asset = ref
        .read(editorProvider)
        .timeline
        .assets
        .where((item) => item.id == clip.assetId)
        .firstOrNull;
    if (asset == null) {
      SnackBarHelper.showWarning(
        context,
        'This clip has no source to relink. Replace it from the timeline.',
      );
      return;
    }
    await _relinkPoolAsset(asset);
  }

  Future<void> _relinkPoolAsset(EditorAssetReference asset) async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        dialogTitle: 'Locate ${asset.label}',
        type: FileType.custom,
        allowedExtensions: MediaPoolService.extensions,
      );
      final chosen = picked?.files.firstOrNull?.path;
      if (chosen == null) return;
      final source = await MediaImportService.persistFile(chosen);
      final info = await FFmpegService.getMediaInfo(source, job: MediaJob());
      if (!mounted) return;
      final timeline = MediaPoolService.relink(
        timeline: ref.read(editorProvider).timeline,
        assetId: asset.id,
        sourcePath: source,
        mediaInfo: info,
      );
      ref.read(editorProvider.notifier).setTimeline(timeline);
      SnackBarHelper.showSuccess(
        context,
        'Source relinked; existing edits preserved',
      );
    } catch (error) {
      if (mounted) {
        SnackBarHelper.showError(context, 'Could not relink source: $error');
      }
    }
  }

  void _removePoolAsset(EditorAssetReference asset) {
    final timeline = ref.read(editorProvider).timeline;
    if (timeline.tracks
        .expand((track) => track.clips)
        .any((clip) => clip.assetId == asset.id)) {
      SnackBarHelper.showWarning(
        context,
        'Remove this asset’s timeline clips before removing it from the pool.',
      );
      return;
    }
    ref
        .read(editorProvider.notifier)
        .setTimeline(
          timeline.copyWith(
            assets: timeline.assets
                .where((item) => item.id != asset.id)
                .toList(),
          ),
        );
  }

  Future<void> _reviewPoolAsset(EditorAssetReference asset) async {
    ref
        .read(playbackProvider.notifier)
        .requestTransport(PlaybackTransportCommand.pause);
    final selection = await showDialog<SourceMediaSelection>(
      context: context,
      builder: (_) => SourceMediaDialog(asset: asset),
    );
    if (!mounted || selection == null) return;
    if (!ref
        .read(editorProvider)
        .timeline
        .assets
        .any((item) => item.id == asset.id)) {
      return;
    }
    _insertPoolAsset(
      asset,
      append: selection.append,
      sourceSelection: selection,
    );
  }

  void _insertPoolAsset(
    EditorAssetReference asset, {
    bool append = false,
    SourceMediaSelection? sourceSelection,
  }) {
    final clipType = switch (asset.type) {
      EditorAssetType.video => TimelineTrackType.video,
      EditorAssetType.audio => TimelineTrackType.audio,
      EditorAssetType.gif => TimelineTrackType.gif,
      EditorAssetType.sticker => TimelineTrackType.sticker,
      _ => TimelineTrackType.image,
    };
    final durationMs = (asset.metadata['durationMs'] as num?)?.toInt() ?? 0;
    _insertClipIntoTimeline(
      section: asset.type == EditorAssetType.audio
          ? TimelineTrackSection.audio
          : append
          ? TimelineTrackSection.baseVideo
          : TimelineTrackSection.overlay,
      assetType: asset.type,
      clipType: clipType,
      sourcePath: asset.sourcePath,
      label: asset.label,
      sourceDuration: durationMs > 0
          ? Duration(milliseconds: durationMs)
          : null,
      metadata: asset.metadata,
      existingAsset: asset,
      sourceStart: sourceSelection?.start ?? Duration.zero,
      placementDuration: sourceSelection?.duration,
      appendToMainTrack: append,
      enableEmbeddedAudio: asset.metadata['hasAudio'] == true,
    );
  }

  Future<void> _replaceClipMedia(TimelineClip clip) async {
    try {
      _validateReplacementLocks(ref.read(editorProvider).timeline, clip);
      final fileType = switch (clip.type) {
        TimelineTrackType.audio => FileType.audio,
        TimelineTrackType.video => FileType.video,
        _ => FileType.image,
      };
      final result = await FilePicker.platform.pickFiles(
        type: fileType,
        allowMultiple: false,
      );
      final file = result?.files.firstOrNull;
      final selectedPath = file?.path;
      if (selectedPath == null) return;
      final sourcePath = await MediaImportService.persistFile(
        selectedPath,
        originalFileName: file!.name,
      );
      final shouldProbe =
          clip.type == TimelineTrackType.video ||
          clip.type == TimelineTrackType.audio ||
          clip.type == TimelineTrackType.gif;
      final mediaInfo = shouldProbe
          ? await FFmpegService.getMediaInfo(sourcePath)
          : <String, dynamic>{};
      if (!mounted) return;
      final editorState = ref.read(editorProvider);
      final timeline = editorState.timeline;
      _validateReplacementLocks(timeline, clip);
      clip = timeline.tracks
          .expand((track) => track.clips)
          .firstWhere((item) => item.id == clip.id);
      final oldAsset = timeline.assetForClip(clip);
      final assetType = switch (clip.type) {
        TimelineTrackType.video => EditorAssetType.video,
        TimelineTrackType.audio => EditorAssetType.audio,
        TimelineTrackType.gif => EditorAssetType.gif,
        TimelineTrackType.sticker => EditorAssetType.sticker,
        _ => EditorAssetType.image,
      };
      final replacementAsset = EditorAssetReference(
        type: assetType,
        label: file.name,
        sourcePath: sourcePath,
        metadata: TimelineProxyMediaService.metadataAfterSourceRelink(
          previousMetadata: oldAsset?.metadata ?? const {},
          mediaInfo: mediaInfo,
        ),
      );
      final probedDurationMs = (mediaInfo['durationMs'] as num?)?.toInt();
      final replacementSourceDuration =
          probedDurationMs != null && probedDurationMs > 0
          ? Duration(milliseconds: probedDurationMs)
          : clip.sourceDuration;
      final maximumTimelineDuration = Duration(
        milliseconds: math.max(
          100,
          (replacementSourceDuration.inMilliseconds /
                  clip.playbackRate.clamp(0.25, 4))
              .round(),
        ),
      );
      final replacementEnd = clip.type.supportsSourceTiming
          ? clip.startTime +
                (maximumTimelineDuration < clip.duration
                    ? maximumTimelineDuration
                    : clip.duration)
          : clip.endTime;
      final replacementHasAudio = mediaInfo['hasAudio'] == true;
      final nextTracks = timeline.tracks.map((track) {
        final clips = <TimelineClip>[];
        for (final candidate in track.clips) {
          if (candidate.id == clip.id) {
            clips.add(
              candidate.copyWith(
                label: file.name,
                assetId: replacementAsset.id,
                sourceStartTime: Duration.zero,
                sourceDuration: replacementSourceDuration,
                endTime: replacementEnd,
              ),
            );
            continue;
          }
          if (candidate.linkedClipId == clip.id ||
              candidate.separatedAudioSourceClipId == clip.id) {
            if (candidate.type == TimelineTrackType.audio) {
              if (clip.type == TimelineTrackType.video &&
                  !replacementHasAudio) {
                continue;
              }
              clips.add(
                candidate.copyWith(
                  assetId: replacementAsset.id,
                  startTime: clip.startTime,
                  endTime: replacementEnd,
                  sourceStartTime: Duration.zero,
                  sourceDuration: replacementSourceDuration,
                ),
              );
              continue;
            }

            // Captions and other linked annotations keep their own media/text
            // identity. Only trim or drop the portion that no longer fits
            // when a shorter replacement shortens the parent clip.
            if (candidate.startTime >= replacementEnd) continue;
            clips.add(
              candidate.endTime > replacementEnd
                  ? candidate.copyWith(endTime: replacementEnd)
                  : candidate,
            );
            continue;
          }
          clips.add(candidate);
        }
        return track.copyWith(clips: clips);
      }).toList();
      final referencedAssetIds = nextTracks
          .expand((track) => track.clips)
          .map((candidate) => candidate.assetId)
          .whereType<String>()
          .toSet();
      final assets = [
        for (final asset in timeline.assets)
          if (asset.id != oldAsset?.id || referencedAssetIds.contains(asset.id))
            asset,
        replacementAsset,
      ];
      final nextTimeline = timeline.copyWith(
        assets: assets,
        tracks: nextTracks,
      );
      ref.read(editorProvider.notifier).setTimeline(nextTimeline);
      ref
          .read(subtitleProvider.notifier)
          .syncFromTimeline(nextTimeline.subtitleEntries);
      SnackBarHelper.showSuccess(context, 'Clip media replaced');
    } catch (error) {
      if (mounted) {
        SnackBarHelper.showError(
          context,
          'Could not replace media: ${error.toString().replaceFirst('Exception: ', '')}',
        );
      }
    }
  }
}
