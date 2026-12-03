part of '../editor_screen.dart';

/// Discover, elements, LUT and sound effect libraries.
extension _EditorMediaLibraries on _EditorScreenState {
  Future<void> _openDiscoverSheet() {
    return showDiscoverSheet<void>(
      context: context,
      onAddToTimeline: _insertDiscoverDownload,
    );
  }

  Future<void> _insertDiscoverDownload(DiscoverDownloadItem item) async {
    final localPath = item.localPath;
    if (!item.canImport || localPath == null || localPath.trim().isEmpty) {
      throw StateError(
        'Finish this download before adding it to the timeline.',
      );
    }

    final importer = DiscoverMediaImportService();
    try {
      final imported = await importer.importDownload(item, jobId: item.id);
      if (!mounted) return;

      final playhead = ref.read(playbackProvider).position;
      final sourceDuration = imported.duration;
      final section = imported.clipType == TimelineTrackType.audio
          ? TimelineTrackSection.audio
          : TimelineTrackSection.overlay;

      final inserted = _insertClipIntoTimeline(
        section: section,
        assetType: imported.assetType,
        clipType: imported.clipType,
        sourcePath: imported.path,
        label: imported.label,
        sourceDuration: sourceDuration,
        requestedStart: playhead,
        reuseExistingTrackIfPresent: true,
        // The video's own audio remains attached to this clip. A separate
        // audio lane is created only through the explicit editor command.
        enableEmbeddedAudio:
            imported.assetType == EditorAssetType.video && imported.hasAudio,
        metadata: {
          ...imported.metadata,
          'discoverDownloadId': item.id,
          'discoverSource': item.source.name,
          'discoverSourceUrl': item.sourceUrl,
          if (item.pageUrl != null) 'discoverPageUrl': item.pageUrl,
          'downloadMimeType': item.mimeType,
          'wasTranscoded': imported.wasTranscoded,
        },
      );
      if (!inserted) {
        throw StateError(
          'No compatible free timeline lane is available at the playhead.',
        );
      }
    } finally {
      importer.dispose();
    }
  }

  Future<void> _openElementsLibrarySheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.4),
      enableDrag: false,
      builder: (sheetContext) => ElementLibrarySheet(
        onOnlineAssetSelected: _insertOnlineElementAsset,
        onPackAssetSelected: _insertPackElementAsset,
        onClose: () => Navigator.of(sheetContext).pop(),
      ),
    );
  }

  Set<String> _lutTargetClipIds(TimelineClip anchor) {
    final editorState = ref.read(editorProvider);
    final selectedIds = editorState.selectedClipIds.contains(anchor.id)
        ? editorState.selectedClipIds
        : {anchor.id};
    return editorState.timeline.tracks
        .expand((track) => track.clips)
        .where(
          (clip) => selectedIds.contains(clip.id) && clip.supportsVisualEffects,
        )
        .map((clip) => clip.id)
        .toSet();
  }

  Future<void> _openLutLibrarySheet(TimelineClip anchor) async {
    final targetIds = _lutTargetClipIds(anchor);
    if (targetIds.isEmpty) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.4),
      enableDrag: false,
      builder: (sheetContext) => ElementLibrarySheet(
        title: 'LUT Library',
        subtitle: targetIds.length == 1
            ? 'Preview and apply a verified offline color look'
            : 'Apply one look to ${targetIds.length} selected visual clips',
        initialDestination: ElementLibraryDestination.luts,
        showNavigation: false,
        onOnlineAssetSelected: _insertOnlineElementAsset,
        onPackAssetSelected: (item) => _applyPackLut(item, targetIds),
        onClose: () => Navigator.of(sheetContext).pop(),
      ),
    );
  }

  Future<({String name, String folder, bool favorite})?> _editLutOrganization(
    EditorLutAsset lut,
  ) async {
    final nameController = TextEditingController(text: lut.name);
    final folderController = TextEditingController(text: lut.folder);
    var favorite = lut.favorite;
    final result =
        await showDialog<({String name, String folder, bool favorite})>(
          context: context,
          builder: (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              title: const Text('Organize LUT'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameController,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Display name',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: folderController,
                    decoration: const InputDecoration(
                      labelText: 'Folder / collection',
                      hintText: 'Film, Portrait, Favorites…',
                    ),
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Favorite'),
                    value: favorite,
                    onChanged: (value) =>
                        setDialogState(() => favorite = value),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    final name = nameController.text.trim();
                    final folder = folderController.text.trim();
                    if (name.isEmpty || folder.isEmpty) return;
                    Navigator.of(
                      dialogContext,
                    ).pop((name: name, folder: folder, favorite: favorite));
                  },
                  child: const Text('Save'),
                ),
              ],
            ),
          ),
        );
    nameController.dispose();
    folderController.dispose();
    return result;
  }

  Future<void> _applyPackLut(
    AssetPackCatalogItem item,
    Set<String> targetIds,
  ) async {
    if (item.mediaKind != AssetPackMediaKind.lut) {
      throw Exception('This library item is not a LUT.');
    }
    final source = File(item.localPath);
    if (!await source.exists() || await source.length() == 0) {
      throw Exception('This LUT is missing. Download the pack again.');
    }
    final durablePath = await MediaImportService.persistFile(
      item.localPath,
      originalFileName: path.basename(item.localPath),
      forceCopy: true,
      stableCacheKey: 'pack_${item.packId}_${item.packVersion}_${item.id}',
    );
    final lutId = ref
        .read(editorProvider.notifier)
        .importAndApplyLutToClips(
          clipIds: targetIds,
          sourcePath: durablePath,
          name: item.title,
          folder: 'Pack / ${item.categoryName}',
        );
    if (lutId == null) {
      throw Exception(
        'Unlock the selected visual clips before applying a LUT.',
      );
    }
    if (mounted) {
      SnackBarHelper.showSuccess(
        context,
        targetIds.length == 1
            ? '${item.title} applied'
            : '${item.title} applied to ${targetIds.length} clips',
      );
    }
  }

  Future<void> _importLutForSelection(TimelineClip anchor) async {
    final targetIds = _lutTargetClipIds(anchor);
    if (targetIds.isEmpty) return;
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['cube', '3dl'],
      allowMultiple: false,
    );
    final selectedPath = result?.files.single.path;
    if (selectedPath == null || !mounted) return;
    try {
      await validateLutFile(selectedPath);
      final durablePath = await MediaImportService.persistFile(
        selectedPath,
        originalFileName: path.basename(selectedPath),
        forceCopy: true,
      );
      final lutId = ref
          .read(editorProvider.notifier)
          .importAndApplyLutToClips(
            clipIds: targetIds,
            sourcePath: durablePath,
            name: path.basenameWithoutExtension(selectedPath),
          );
      if (lutId == null) {
        throw Exception('Unlock the selected visual clips first.');
      }
      if (mounted) {
        SnackBarHelper.showSuccess(
          context,
          targetIds.length == 1
              ? 'LUT imported and applied'
              : 'LUT applied to ${targetIds.length} clips',
        );
      }
    } catch (error) {
      if (mounted) {
        SnackBarHelper.showError(context, 'Could not import LUT: $error');
      }
    }
  }

  void _clearLutFromSelection(TimelineClip anchor) {
    final targetIds = _lutTargetClipIds(anchor);
    final cleared = ref
        .read(editorProvider.notifier)
        .applyLutToClips(targetIds, null);
    if (cleared) {
      SnackBarHelper.showSuccess(
        context,
        targetIds.length == 1
            ? 'LUT removed'
            : 'LUT removed from ${targetIds.length} clips',
      );
    }
  }

  Future<void> _openSfxLibrarySheet({
    OpenverseAudioCategory category = OpenverseAudioCategory.soundEffect,
  }) async {
    final downloadCancellation = CancelToken();
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.4),
        enableDrag: false,
        builder: (sheetContext) => SfxLibrarySheet(
          category: category,
          onOnlineAssetSelected: (result) => _insertOnlineSoundEffect(
            result,
            category: category,
            cancelToken: downloadCancellation,
          ),
          onPackAssetSelected: _insertPackSoundEffect,
          onClose: () => Navigator.of(sheetContext).pop(),
        ),
      );
    } finally {
      if (!downloadCancellation.isCancelled) {
        downloadCancellation.cancel('Sound-effects library closed.');
      }
    }
  }

  Future<void> _insertOnlineSoundEffect(
    SoundEffectLibraryAsset result, {
    OpenverseAudioCategory category = OpenverseAudioCategory.soundEffect,
    CancelToken? cancelToken,
  }) async {
    Map<String, dynamic>? validatedMediaInfo;
    final localPath = await RemoteAudioImportService.download(
      url: result.downloadUrl,
      provider: result.provider.name,
      assetId: result.id,
      suggestedFileName: '${result.id}.${result.fileExtension}',
      cancelToken: cancelToken,
      validator: (candidatePath) async {
        try {
          final info = await FFmpegService.getMediaInfo(candidatePath);
          final durationMs = (info['durationMs'] as int?) ?? 0;
          final valid = durationMs > 0 && info['hasAudio'] == true;
          if (valid) validatedMediaInfo = info;
          return valid;
        } catch (_) {
          return false;
        }
      },
    );
    if (!mounted || cancelToken?.isCancelled == true) return;
    final mediaInfo = validatedMediaInfo;
    if (mediaInfo == null) {
      throw Exception('Could not validate the selected ${category.noun}.');
    }
    final probedDuration = Duration(
      milliseconds: (mediaInfo['durationMs'] as int?) ?? 0,
    );
    final sourceDuration = probedDuration > Duration.zero
        ? probedDuration
        : result.duration;
    if (sourceDuration == null ||
        sourceDuration <= Duration.zero ||
        mediaInfo['hasAudio'] != true) {
      throw Exception('Could not read the selected ${category.noun} duration.');
    }
    if (!mounted || cancelToken?.isCancelled == true) return;

    final inserted = _insertClipIntoTimeline(
      section: TimelineTrackSection.audio,
      assetType: EditorAssetType.audio,
      clipType: TimelineTrackType.audio,
      label: result.title,
      sourcePath: localPath,
      sourceDuration: sourceDuration,
      forceNewTrack: true,
      metadata: {
        ..._editorMediaMetadata(mediaInfo),
        'durationMs': sourceDuration.inMilliseconds,
        'hasAudio': true,
        'provider': result.provider.name,
        'providerAssetId': result.id,
        'sourceName': result.sourceName,
        'sourcePageUrl': result.sourcePageUrl,
        'creatorName': result.creatorName,
        'creatorPageUrl': result.creatorPageUrl,
        'license': result.licenseCode,
        'licenseVersion': result.licenseVersion,
        'licenseUrl': result.licenseUrl,
        'attribution': result.attribution,
        'tags': result.tags,
      },
    );
    if (!inserted) {
      throw Exception(
        'Could not place this ${category.noun} at the current playhead.',
      );
    }
  }

  Future<void> _insertPackSoundEffect(AssetPackCatalogItem result) async {
    if (result.mediaKind != AssetPackMediaKind.audio) {
      throw Exception('This local library item is not an audio file.');
    }
    final mediaFile = File(result.localPath);
    if (!await mediaFile.exists()) {
      throw Exception(
        'This downloaded sound effect is missing. Download the pack again.',
      );
    }

    var sourceDuration = result.duration;
    var hasAudio = result.hasAudio;
    final mediaInfo = await FFmpegService.getMediaInfo(result.localPath);
    if (sourceDuration == null || sourceDuration <= Duration.zero) {
      sourceDuration = Duration(
        milliseconds: (mediaInfo['durationMs'] as int?) ?? 0,
      );
    }
    hasAudio = mediaInfo['hasAudio'] == true;
    if (sourceDuration <= Duration.zero) {
      throw Exception('Could not read this sound-effect duration.');
    }
    final projectMediaPath = await MediaImportService.persistFile(
      result.localPath,
      originalFileName: path.basename(result.localPath),
      forceCopy: true,
      stableCacheKey:
          'pack_${result.packId}_${result.packVersion}_${result.id}',
    );

    final inserted = _insertClipIntoTimeline(
      section: TimelineTrackSection.audio,
      assetType: EditorAssetType.audio,
      clipType: TimelineTrackType.audio,
      label: result.title,
      sourcePath: projectMediaPath,
      sourceDuration: sourceDuration,
      forceNewTrack: true,
      metadata: {
        ...result.metadata,
        ..._editorMediaMetadata(mediaInfo),
        'provider': 'captionCraft',
        'packId': result.packId,
        'packVersion': result.packVersion,
        'libraryAssetId': result.id,
        'relativePath': result.relativePath,
        'categoryId': result.categoryId,
        'categoryName': result.categoryName,
        'durationMs': sourceDuration.inMilliseconds,
        'hasAudio': hasAudio,
        'tags': result.tags,
      },
    );
    if (!inserted) {
      throw Exception(
        'Could not place this sound effect at the current playhead.',
      );
    }
  }

  Future<void> _insertOnlineElementAsset(ElementLibraryAsset result) async {
    final isGiphy = result.provider == ElementLibraryProvider.giphy;
    final isSticker = result.subtype == ElementLibraryAssetSubtype.sticker;
    if (isGiphy) {
      final localPath = await RemoteMediaImportService.download(
        url: result.downloadUrl,
        provider: result.provider.name,
        assetId: result.id,
        isVideo: false,
        suggestedFileName: Uri.tryParse(result.downloadUrl)?.path,
      );
      var animationDuration = const Duration(seconds: 4);
      try {
        final mediaInfo = await FFmpegService.getMediaInfo(localPath);
        final durationMs = mediaInfo['durationMs'] as int?;
        if (durationMs != null && durationMs > 0) {
          animationDuration = Duration(milliseconds: durationMs);
        }
      } catch (_) {
        // Some animated image decoders do not expose a duration. A four-second
        // editable placement remains a predictable fallback.
      }
      final inserted = _insertClipIntoTimeline(
        section: TimelineTrackSection.overlay,
        assetType: isSticker ? EditorAssetType.sticker : EditorAssetType.gif,
        clipType: isSticker ? TimelineTrackType.sticker : TimelineTrackType.gif,
        label: result.title,
        sourceDuration: animationDuration,
        sourcePath: localPath,
        metadata: {
          'previewUrl': result.previewUrl,
          'providerOriginalUrl': result.downloadUrl,
          'providerAssetId': result.id,
          'width': result.width,
          'height': result.height,
          'durationMs': animationDuration.inMilliseconds,
          'provider': result.provider.name,
          'subtype': result.subtype.name,
          'attribution': result.attribution,
          'sourcePageUrl': result.sourcePageUrl,
        },
      );
      if (!inserted) {
        throw Exception(
          'Could not place this element at the current playhead.',
        );
      }
      return;
    }

    final isVideo = result.mediaKind == ElementLibraryMediaKind.video;
    final localPath = await RemoteMediaImportService.download(
      url: result.downloadUrl,
      provider: result.provider.name,
      assetId: result.id,
      isVideo: isVideo,
    );
    var sourceDuration = result.duration;
    var width = result.width;
    var height = result.height;
    var hasAudio = false;
    Map<String, dynamic> mediaInfo = const {};
    if (isVideo) {
      mediaInfo = await FFmpegService.getMediaInfo(localPath);
      if (sourceDuration == null || sourceDuration <= Duration.zero) {
        sourceDuration = Duration(
          milliseconds: (mediaInfo['durationMs'] as int?) ?? 0,
        );
      }
      width ??= mediaInfo['width'] as int?;
      height ??= mediaInfo['height'] as int?;
      hasAudio = mediaInfo['hasAudio'] == true;
    }
    if (isVideo &&
        (sourceDuration == null || sourceDuration <= Duration.zero)) {
      throw Exception('Could not read the selected video duration.');
    }
    final inserted = _insertClipIntoTimeline(
      section: TimelineTrackSection.overlay,
      assetType: isVideo ? EditorAssetType.video : EditorAssetType.image,
      clipType: isVideo ? TimelineTrackType.video : TimelineTrackType.image,
      label: result.title,
      sourcePath: localPath,
      sourceDuration: sourceDuration,
      metadata: {
        ..._editorMediaMetadata(mediaInfo),
        'previewUrl': result.previewUrl,
        'providerAssetId': result.id,
        'width': width,
        'height': height,
        'durationMs': sourceDuration?.inMilliseconds,
        'hasAudio': hasAudio,
        'provider': result.provider.name,
        'subtype': result.subtype.name,
        'attribution': result.attribution,
        'sourcePageUrl': result.sourcePageUrl,
        'creatorId': result.creatorId,
        'creatorName': result.creatorName,
        'creatorPageUrl': result.creatorPageUrl,
      },
      enableEmbeddedAudio: isVideo && hasAudio,
    );
    if (!inserted) {
      throw Exception('Could not place this element at the current playhead.');
    }
  }

  Future<void> _insertPackElementAsset(AssetPackCatalogItem result) async {
    if (result.mediaKind == AssetPackMediaKind.lut) {
      final editorState = ref.read(editorProvider);
      final selected = _clipById(editorState.selectedClipId ?? '', editorState);
      if (selected == null || !selected.supportsVisualEffects) {
        throw Exception('Select a visual clip first, or open Effects › LUTs.');
      }
      await _applyPackLut(result, _lutTargetClipIds(selected));
      return;
    }
    if (result.mediaKind == AssetPackMediaKind.audio) {
      throw Exception('Use the Sound Effects library for audio assets.');
    }
    final mediaFile = File(result.localPath);
    if (!await mediaFile.exists()) {
      throw Exception(
        'This downloaded pack item is missing. Download it again.',
      );
    }
    final isVideo = result.mediaKind == AssetPackMediaKind.video;
    var sourceDuration = result.duration;
    var width = result.width;
    var height = result.height;
    var hasAudio = result.hasAudio;
    Map<String, dynamic> mediaInfo = const {};
    if (isVideo) {
      mediaInfo = await FFmpegService.getMediaInfo(result.localPath);
      width ??= mediaInfo['width'] as int?;
      height ??= mediaInfo['height'] as int?;
      hasAudio = mediaInfo['hasAudio'] == true;
    }
    if (isVideo &&
        (sourceDuration == null || sourceDuration <= Duration.zero)) {
      sourceDuration = Duration(
        milliseconds: (mediaInfo['durationMs'] as int?) ?? 0,
      );
    }
    if (isVideo &&
        (sourceDuration == null || sourceDuration <= Duration.zero)) {
      throw Exception('Could not read this pack video duration.');
    }
    final projectMediaPath = await MediaImportService.persistFile(
      result.localPath,
      originalFileName: path.basename(result.localPath),
      forceCopy: true,
      stableCacheKey:
          'pack_${result.packId}_${result.packVersion}_${result.id}',
    );

    final compositing = result.metadata['compositing'];
    final compositingMap = compositing is Map
        ? Map<String, dynamic>.from(compositing)
        : const <String, dynamic>{};
    final chromaValue = compositingMap['chromaKey'];
    final chromaMap = chromaValue is Map
        ? Map<String, dynamic>.from(chromaValue)
        : const <String, dynamic>{};
    final compositingMode = compositingMap['mode'];
    final chromaKeyEnabled =
        compositingMode == 'chromaKey' ||
        compositingMode == 'screen' ||
        result.relativePath.toLowerCase().contains('green-screen');
    final similarity =
        (chromaMap['similarity'] as num?)?.toDouble() ??
        (compositingMap['similarity'] as num?)?.toDouble();
    final defaultKeyColor = compositingMode == 'screen'
        ? const Color(0xFF000000)
        : const Color(0xFF00FF00);
    final fitMode = result.packId == 'background-videos'
        ? ClipFitMode.cover
        : ClipFitMode.contain;
    final inserted = _insertClipIntoTimeline(
      section: TimelineTrackSection.overlay,
      assetType: isVideo ? EditorAssetType.video : EditorAssetType.image,
      clipType: isVideo ? TimelineTrackType.video : TimelineTrackType.image,
      label: result.title,
      sourcePath: projectMediaPath,
      sourceDuration: sourceDuration,
      fitMode: fitMode,
      chromaKeyEnabled: chromaKeyEnabled,
      chromaKeyColor: _parseCatalogColor(
        chromaMap['color'] ?? compositingMap['keyColor'],
        fallback: defaultKeyColor,
      ),
      chromaKeySimilarity:
          (similarity ?? (compositingMode == 'screen' ? 0.12 : 0.25))
              .clamp(0.01, 1)
              .toDouble(),
      metadata: {
        ...result.metadata,
        ..._editorMediaMetadata(mediaInfo),
        'provider': 'captionCraft',
        'packId': result.packId,
        'packVersion': result.packVersion,
        'libraryAssetId': result.id,
        'relativePath': result.relativePath,
        'previewPath': result.previewRelativePath,
        'categoryId': result.categoryId,
        'categoryName': result.categoryName,
        'width': width,
        'height': height,
        'durationMs': sourceDuration?.inMilliseconds,
        'hasAudio': hasAudio,
      },
      enableEmbeddedAudio: isVideo && hasAudio,
    );
    if (!inserted) {
      throw Exception('Could not place this element at the current playhead.');
    }
  }

  Color _parseCatalogColor(dynamic value, {required Color fallback}) {
    if (value is int) return Color(value);
    if (value is! String) return fallback;
    final normalized = value.trim().replaceFirst('#', '');
    final parsed = int.tryParse(normalized, radix: 16);
    if (parsed == null) return fallback;
    return Color(normalized.length <= 6 ? 0xFF000000 | parsed : parsed);
  }
}
