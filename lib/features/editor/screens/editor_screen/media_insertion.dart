part of '../editor_screen.dart';

/// Adding media, text, elements, LUTs and sound effects.
extension _EditorMediaInsertion on _EditorScreenState {
  Future<void> _openSubtitleTextEditor(SubtitleEntry entry) async {
    final editorState = ref.read(editorProvider);
    final clip = _clipById(entry.id, editorState);
    final track = clip == null ? null : _trackForClip(clip, editorState);
    if (track?.isLocked == true) return;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
      builder: (_) => SubtitleEditModal(entry: entry),
    );
  }

  Future<void> _openOverlayAddSheet(TimelineTrack preferredTrack) async {
    final option = await showFixedEditorSheet<_OverlayAddOption>(
      context: context,
      title: 'Add overlay',
      subtitle: 'Add a visual layer at the current playhead',
      icon: Icons.layers_outlined,
      heightFactor: 0.48,
      builder: (sheetContext) => Column(
        children: [
          _buildAddOptionTile(
            icon: Icons.photo_library_outlined,
            title: 'Photos',
            subtitle: 'Choose an image from this device',
            onTap: () => Navigator.pop(sheetContext, _OverlayAddOption.photos),
          ),
          _buildAddOptionTile(
            icon: Icons.video_library_outlined,
            title: 'Videos',
            subtitle: 'Add a video layer with full visual tools',
            onTap: () => Navigator.pop(sheetContext, _OverlayAddOption.videos),
          ),
          _buildAddOptionTile(
            icon: Icons.category_outlined,
            title: 'Elements',
            subtitle: 'GIPHY, stock media, backgrounds and overlays',
            onTap: () =>
                Navigator.pop(sheetContext, _OverlayAddOption.elements),
          ),
        ],
      ),
    );
    if (!mounted || option == null) return;
    ref.read(editorProvider.notifier).selectTrack(preferredTrack.id);
    switch (option) {
      case _OverlayAddOption.photos:
        await _pickOverlayMedia(photosOnly: true);
        break;
      case _OverlayAddOption.videos:
        await _pickOverlayMedia(videosOnly: true);
        break;
      case _OverlayAddOption.elements:
        await _openElementsLibrarySheet();
        break;
    }
  }

  Future<void> _openTextAddSheet(TimelineTrack preferredTrack) async {
    final option = await showFixedEditorSheet<_TextAddOption>(
      context: context,
      title: 'Add text',
      subtitle: 'Create a title or work with timed subtitles',
      icon: Icons.title_rounded,
      heightFactor: 0.36,
      builder: (sheetContext) => Column(
        children: [
          _buildAddOptionTile(
            icon: Icons.title_rounded,
            title: 'Add Text',
            subtitle: 'Type and style text directly on the canvas',
            onTap: () => Navigator.pop(sheetContext, _TextAddOption.addText),
          ),
          _buildAddOptionTile(
            icon: Icons.closed_caption_outlined,
            title: 'Subtitles',
            subtitle: 'Generate or edit timed subtitles',
            onTap: () => Navigator.pop(sheetContext, _TextAddOption.subtitles),
          ),
        ],
      ),
    );
    if (!mounted || option == null) return;
    ref.read(editorProvider.notifier).selectTrack(preferredTrack.id);
    switch (option) {
      case _TextAddOption.addText:
        await _addTextClipAtPlayhead(preferredTrackId: preferredTrack.id);
        break;
      case _TextAddOption.subtitles:
        await _handleGenerateSubtitles();
        break;
    }
  }

  Future<void> _openAudioAddSheet([TimelineTrack? preferredTrack]) async {
    final option = await showFixedEditorSheet<_AudioAddOption>(
      context: context,
      title: 'Add audio',
      subtitle: 'Narrate, score or add sound from this device',
      icon: Icons.graphic_eq_rounded,
      heightFactor: 0.66,
      builder: (sheetContext) => SingleChildScrollView(
        child: Column(
          children: [
            _buildAddOptionTile(
              icon: Icons.mic_none_rounded,
              title: 'Voiceover',
              subtitle: 'Record narration from the playhead',
              onTap: () =>
                  Navigator.pop(sheetContext, _AudioAddOption.voiceover),
            ),
            _buildAddOptionTile(
              icon: Icons.record_voice_over_rounded,
              title: 'Text to speech',
              subtitle: 'Turn a script into narration with an AI voice',
              onTap: () => Navigator.pop(sheetContext, _AudioAddOption.speech),
            ),
            _buildAddOptionTile(
              icon: Icons.library_music_outlined,
              title: 'Music',
              subtitle: 'Search tracks cleared for reuse, credited for you',
              onTap: () => Navigator.pop(sheetContext, _AudioAddOption.music),
            ),
            _buildAddOptionTile(
              icon: Icons.graphic_eq_rounded,
              title: 'Sound effects',
              subtitle: 'Whooshes, hits, ambience and downloadable packs',
              onTap: () => Navigator.pop(sheetContext, _AudioAddOption.sfx),
            ),
            _buildAddOptionTile(
              icon: Icons.audio_file_outlined,
              title: 'From this device',
              subtitle: 'Import an audio file you already have',
              onTap: () =>
                  Navigator.pop(sheetContext, _AudioAddOption.localTrack),
            ),
          ],
        ),
      ),
    );
    if (!mounted || option == null) return;
    if (preferredTrack != null) {
      ref.read(editorProvider.notifier).selectTrack(preferredTrack.id);
    }
    switch (option) {
      case _AudioAddOption.voiceover:
        await _openVoiceoverSheet();
      case _AudioAddOption.speech:
        await _openTextToSpeechSheet();
      case _AudioAddOption.music:
        await _openSfxLibrarySheet(category: OpenverseAudioCategory.music);
      case _AudioAddOption.sfx:
        await _openSfxLibrarySheet();
      case _AudioAddOption.localTrack:
        await _pickAudioMedia(forceNewTrack: true);
    }
  }

  Future<void> _openTextToSpeechSheet({
    String initialText = '',
    Duration? start,
  }) async {
    ref
        .read(playbackProvider.notifier)
        .requestTransport(PlaybackTransportCommand.pause);
    if (!TextToSpeechService.isConfigured) {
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
      if (!TextToSpeechService.isConfigured) {
        SnackBarHelper.showInfo(
          context,
          'Connect Groq in Connected services to generate speech.',
        );
        return;
      }
    }
    final at = start ?? ref.read(playbackProvider).position;
    String clock(Duration value) =>
        '${value.inMinutes.toString().padLeft(2, '0')}:'
        '${(value.inSeconds % 60).toString().padLeft(2, '0')}';
    final service = TextToSpeechService();
    final speech =
        await showModalBottomSheet<({String path, Duration duration})>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          barrierColor: Colors.black.withValues(alpha: 0.3),
          builder: (_) => TextToSpeechSheet(
            initialText: initialText,
            placementLabel: 'at ${clock(at)}',
            synthesize: (text, voice, onProgress) =>
                service.synthesize(text, voice: voice, onProgress: onProgress),
          ),
        );
    if (!mounted || speech == null) return;
    try {
      final filePath = await MediaImportService.persistFile(speech.path);
      if (!mounted) return;
      final count = ref
          .read(editorProvider)
          .timeline
          .tracks
          .expand((track) => track.clips)
          .where((clip) => clip.label.startsWith('Narration'))
          .length;
      final inserted = _insertClipIntoTimeline(
        section: TimelineTrackSection.audio,
        assetType: EditorAssetType.audio,
        clipType: TimelineTrackType.audio,
        label: 'Narration ${count + 1}',
        sourcePath: filePath,
        sourceDuration: speech.duration,
        forceNewTrack: true,
        requestedStart: at,
        metadata: {
          'durationMs': speech.duration.inMilliseconds,
          'hasAudio': true,
          'origin': 'text_to_speech',
        },
      );
      if (!mounted) return;
      if (inserted) {
        SnackBarHelper.showSuccess(context, 'Narration added at ${clock(at)}');
      } else {
        SnackBarHelper.showError(
          context,
          'Could not place the narration at ${clock(at)}.',
        );
      }
    } catch (error) {
      if (mounted) {
        SnackBarHelper.showError(context, 'Could not add narration: $error');
      }
    }
  }

  Future<void> _openVoiceoverSheet() async {
    final playback = ref.read(playbackProvider.notifier);
    playback.requestTransport(PlaybackTransportCommand.pause);
    final start = ref.read(playbackProvider).position;
    String clock(Duration value) =>
        '${value.inMinutes.toString().padLeft(2, '0')}:'
        '${(value.inSeconds % 60).toString().padLeft(2, '0')}';
    final take = await showModalBottomSheet<VoiceoverTake>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.3),
      enableDrag: false,
      isDismissible: false,
      builder: (_) => VoiceoverSheet(
        startLabel: clock(start),
        onRecordingStarted: (playVideo) {
          if (playVideo) {
            playback.requestTransport(PlaybackTransportCommand.playForward);
          }
        },
        onRecordingStopped: () =>
            playback.requestTransport(PlaybackTransportCommand.pause),
      ),
    );
    if (!mounted || take == null) return;
    try {
      final filePath = await MediaImportService.persistFile(take.filePath);
      Map<String, dynamic> info = const {};
      try {
        info = await FFmpegService.getMediaInfo(filePath);
      } catch (_) {
        // The recorder's own clock is an accurate fallback for duration.
      }
      final probed = Duration(milliseconds: (info['durationMs'] as int?) ?? 0);
      final duration = probed > Duration.zero ? probed : take.duration;
      if (!mounted) return;
      final count = ref
          .read(editorProvider)
          .timeline
          .tracks
          .expand((track) => track.clips)
          .where((clip) => clip.label.startsWith('Voiceover'))
          .length;
      final inserted = _insertClipIntoTimeline(
        section: TimelineTrackSection.audio,
        assetType: EditorAssetType.audio,
        clipType: TimelineTrackType.audio,
        label: 'Voiceover ${count + 1}',
        sourcePath: filePath,
        sourceDuration: duration,
        forceNewTrack: true,
        requestedStart: start,
        metadata: {
          ..._editorMediaMetadata(info),
          'durationMs': duration.inMilliseconds,
          'hasAudio': true,
          'origin': 'voiceover',
        },
      );
      if (!mounted) return;
      if (inserted) {
        SnackBarHelper.showSuccess(
          context,
          'Voiceover added at ${clock(start)}',
        );
      } else {
        SnackBarHelper.showError(
          context,
          'Could not place the voiceover at the playhead.',
        );
      }
    } catch (error) {
      if (mounted) {
        SnackBarHelper.showError(context, 'Could not add voiceover: $error');
      }
    }
  }

  Widget _buildAddOptionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    String? badge,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: kSurfaceElevated,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: ValueKey(
            'add_option_${title.toLowerCase().replaceAll(' ', '_')}',
          ),
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: kAccent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: kAccent.withValues(alpha: 0.24)),
                  ),
                  child: Icon(icon, color: kAccent, size: 22),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: kTextPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: kTextSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                if (badge != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: kAccent.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      badge,
                      style: const TextStyle(
                        color: kAccent,
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                const SizedBox(width: 6),
                const Icon(Icons.chevron_right_rounded, color: kTextSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickOverlayMedia({
    bool photosOnly = false,
    bool videosOnly = false,
  }) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: false,
        type: FileType.custom,
        allowedExtensions: photosOnly
            ? ['png', 'jpg', 'jpeg', 'webp']
            : videosOnly
            ? ['mp4', 'mov']
            : ['png', 'jpg', 'jpeg', 'webp', 'gif', 'mp4', 'mov'],
      );
      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      final selectedPath = file.path;
      if (selectedPath == null) return;
      final filePath = await MediaImportService.persistFile(
        selectedPath,
        originalFileName: file.name,
      );
      if (!mounted) return;

      final extension = path.extension(filePath).toLowerCase();
      final assetType = switch (extension) {
        '.png' || '.jpg' || '.jpeg' || '.webp' => EditorAssetType.image,
        '.gif' => EditorAssetType.gif,
        '.mp4' || '.mov' => EditorAssetType.video,
        _ => EditorAssetType.unknown,
      };
      if (assetType == EditorAssetType.unknown) {
        SnackBarHelper.showWarning(context, 'Unsupported overlay file type.');
        return;
      }

      final clipType = switch (assetType) {
        EditorAssetType.image => TimelineTrackType.image,
        EditorAssetType.gif => TimelineTrackType.gif,
        EditorAssetType.video => TimelineTrackType.video,
        _ => TimelineTrackType.image,
      };

      Duration? sourceDuration;
      Map<String, dynamic> metadata = const {};
      if (assetType == EditorAssetType.video) {
        final mediaInfo = await FFmpegService.getMediaInfo(filePath);
        sourceDuration = Duration(
          milliseconds: (mediaInfo['durationMs'] as int?) ?? 0,
        );
        if (sourceDuration <= Duration.zero) {
          throw Exception('Could not read the selected video duration.');
        }
        metadata = _editorMediaMetadata(mediaInfo);
      }

      if (!mounted) return;

      _insertClipIntoTimeline(
        section: TimelineTrackSection.overlay,
        assetType: assetType,
        clipType: clipType,
        sourcePath: filePath,
        label: file.name,
        sourceDuration: sourceDuration,
        metadata: metadata,
        enableEmbeddedAudio:
            assetType == EditorAssetType.video && metadata['hasAudio'] == true,
      );
    } catch (error) {
      if (mounted) {
        SnackBarHelper.showError(
          context,
          'Could not add overlay: ${error.toString().replaceFirst('Exception: ', '')}',
        );
      }
    }
  }

  /// Appends one or more files to the main video track in the order chosen.
  /// Each file is validated independently so one unreadable clip does not
  /// discard the rest of the selection.
  Future<void> _pickBaseMedia([TimelineTrack? targetTrack]) async {
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: FileType.custom,
        allowedExtensions: const [
          'mp4',
          'mov',
          'm4v',
          'webm',
          'mkv',
          'png',
          'jpg',
          'jpeg',
          'webp',
          'gif',
        ],
      );
    } catch (error) {
      if (mounted) {
        SnackBarHelper.showError(context, 'Could not open media: $error');
      }
      return;
    }
    final files = result?.files.where((file) => file.path != null).toList();
    if (files == null || files.isEmpty) return;
    final preferredTrackId =
        targetTrack?.id ??
        ref
            .read(editorProvider)
            .timeline
            .tracks
            .where((track) => track.section == TimelineTrackSection.baseVideo)
            .firstOrNull
            ?.id;
    var added = 0;
    final failures = <String>[];
    for (final file in files) {
      if (!mounted) return;
      try {
        await _appendBaseMediaFile(file, preferredTrackId);
        added++;
      } catch (error) {
        failures.add(
          '${file.name}: ${error.toString().replaceFirst('Exception: ', '')}',
        );
      }
    }
    if (!mounted) return;
    if (failures.isNotEmpty) {
      SnackBarHelper.showError(
        context,
        failures.length == 1
            ? 'Could not add ${failures.single}'
            : 'Could not add ${failures.length} files. ${failures.first}',
      );
    } else if (added > 1) {
      SnackBarHelper.showSuccess(context, '$added clips added to the end.');
    }
  }

  Future<void> _appendBaseMediaFile(
    PlatformFile file,
    String? preferredTrackId,
  ) async {
    final filePath = await MediaImportService.persistFile(
      file.path!,
      originalFileName: file.name,
    );
    final extension = path.extension(filePath).toLowerCase();
    final assetType = switch (extension) {
      '.png' || '.jpg' || '.jpeg' || '.webp' => EditorAssetType.image,
      '.gif' => EditorAssetType.gif,
      '.mp4' || '.mov' || '.m4v' || '.webm' || '.mkv' => EditorAssetType.video,
      _ => EditorAssetType.unknown,
    };
    if (assetType == EditorAssetType.unknown) {
      throw Exception('This file cannot be used as base-layer media.');
    }
    final clipType = switch (assetType) {
      EditorAssetType.image => TimelineTrackType.image,
      EditorAssetType.gif => TimelineTrackType.gif,
      _ => TimelineTrackType.video,
    };
    Map<String, dynamic> mediaInfo = const {};
    if (assetType != EditorAssetType.image) {
      mediaInfo = await FFmpegService.getMediaInfo(filePath);
    } else {
      try {
        mediaInfo = await FFmpegService.getMediaInfo(filePath);
      } catch (_) {
        // Static images have a predictable editable duration even on
        // platforms where ffprobe does not return stream timing.
      }
    }
    var sourceDuration = Duration(
      milliseconds: (mediaInfo['durationMs'] as int?) ?? 0,
    );
    if (assetType == EditorAssetType.video && sourceDuration <= Duration.zero) {
      throw Exception('Could not read the selected video duration.');
    }
    if (sourceDuration <= Duration.zero) {
      sourceDuration = const Duration(seconds: 4);
    }
    if (!mounted) return;
    _insertClipIntoTimeline(
      section: TimelineTrackSection.baseVideo,
      assetType: assetType,
      clipType: clipType,
      sourcePath: filePath,
      label: file.name,
      sourceDuration: sourceDuration,
      appendToMainTrack: true,
      preferredTrackId: preferredTrackId,
      metadata: _editorMediaMetadata(mediaInfo),
      enableEmbeddedAudio:
          assetType == EditorAssetType.video && mediaInfo['hasAudio'] == true,
    );
  }

  /// One entry point for everything visual: main-track clips, layers,
  /// libraries and web media. Reached from the dock without selecting a
  /// track first.
  Future<void> _openMediaAddSheet() async {
    final option = await showFixedEditorSheet<String>(
      context: context,
      title: 'Add media',
      subtitle: 'Videos, photos, stickers and stock footage',
      icon: Icons.add_photo_alternate_outlined,
      heightFactor: 0.62,
      builder: (sheetContext) => SingleChildScrollView(
        child: Column(
          children: [
            _buildAddOptionTile(
              icon: Icons.video_library_outlined,
              title: 'Add to main video',
              subtitle: 'Append clips or photos to the end of your story',
              onTap: () => Navigator.pop(sheetContext, 'main'),
            ),
            _buildAddOptionTile(
              icon: Icons.picture_in_picture_alt_outlined,
              title: 'Overlay video',
              subtitle: 'Picture-in-picture layer at the playhead',
              onTap: () => Navigator.pop(sheetContext, 'overlayVideo'),
            ),
            _buildAddOptionTile(
              icon: Icons.photo_outlined,
              title: 'Overlay photo',
              subtitle: 'Logo, image or screenshot at the playhead',
              onTap: () => Navigator.pop(sheetContext, 'overlayPhoto'),
            ),
            _buildAddOptionTile(
              icon: Icons.emoji_emotions_outlined,
              title: 'Elements',
              subtitle: 'GIFs, stickers, stock media and backgrounds',
              onTap: () => Navigator.pop(sheetContext, 'elements'),
            ),
            _buildAddOptionTile(
              icon: Icons.travel_explore_rounded,
              title: 'From the web',
              subtitle: 'Download from YouTube, Instagram or a link',
              onTap: () => Navigator.pop(sheetContext, 'web'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || option == null) return;
    switch (option) {
      case 'main':
        await _pickBaseMedia();
      case 'overlayVideo':
        await _pickOverlayMedia(videosOnly: true);
      case 'overlayPhoto':
        await _pickOverlayMedia(photosOnly: true);
      case 'elements':
        await _openElementsLibrarySheet();
      case 'web':
        await _openDiscoverSheet();
    }
  }

  Future<void> _pickAudioMedia({bool forceNewTrack = false}) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: false,
        type: FileType.audio,
      );
      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      final selectedPath = file.path;
      if (selectedPath == null) return;
      final filePath = await MediaImportService.persistFile(
        selectedPath,
        originalFileName: file.name,
      );

      final mediaInfo = await FFmpegService.getMediaInfo(filePath);
      final duration = Duration(
        milliseconds: (mediaInfo['durationMs'] as int?) ?? 0,
      );
      if (duration <= Duration.zero) {
        throw Exception('Could not read the selected audio duration.');
      }

      if (!mounted) return;

      _insertClipIntoTimeline(
        section: TimelineTrackSection.audio,
        assetType: EditorAssetType.audio,
        clipType: TimelineTrackType.audio,
        sourcePath: filePath,
        label: file.name,
        sourceDuration: duration,
        metadata: _editorMediaMetadata(mediaInfo),
        forceNewTrack: forceNewTrack,
      );
    } catch (error) {
      if (mounted) {
        SnackBarHelper.showError(
          context,
          'Could not add audio: ${error.toString().replaceFirst('Exception: ', '')}',
        );
      }
    }
  }

  Duration _currentCompositionDuration(EditorTimeline timeline) {
    return timeline.duration;
  }

  bool _insertClipIntoTimeline({
    required TimelineTrackSection section,
    EditorAssetReference? existingAsset,
    Duration sourceStart = Duration.zero,
    Duration? placementDuration,
    required EditorAssetType assetType,
    required TimelineTrackType clipType,
    String? sourcePath,
    String? remoteUrl,
    bool isNetworkBacked = false,
    required String label,
    required Duration? sourceDuration,
    Map<String, dynamic> metadata = const {},
    bool forceNewTrack = false,
    bool reuseExistingTrackIfPresent = false,
    Duration? requestedStart,
    bool appendToMainTrack = false,
    String? preferredTrackId,
    bool enableEmbeddedAudio = false,
    ClipFitMode? fitMode,
    bool chromaKeyEnabled = false,
    Color chromaKeyColor = const Color(0xFF00FF00),
    double chromaKeySimilarity = 0.25,
  }) {
    final editorState = ref.read(editorProvider);
    final timeline = editorState.timeline;
    final clipDuration =
        placementDuration ??
        (sourceDuration == null || sourceDuration == Duration.zero
            ? const Duration(seconds: 4)
            : sourceDuration);
    final desiredStart = requestedStart ?? ref.read(playbackProvider).position;

    final asset =
        existingAsset ??
        EditorAssetReference(
          type: assetType,
          label: label,
          sourcePath: sourcePath,
          remoteUrl: remoteUrl,
          isNetworkBacked: isNetworkBacked,
          metadata: metadata,
        );
    final compatibleTracks = timeline.tracks
        .where(
          (track) =>
              track.section == section &&
              !track.isSourceTrack &&
              !track.isLocked &&
              track.acceptsClipType(clipType),
        )
        .toList();
    final resolvedPreferredTrackId =
        preferredTrackId ?? editorState.selectedTrackId;
    compatibleTracks.sort((a, b) {
      if (a.id == resolvedPreferredTrackId) return -1;
      if (b.id == resolvedPreferredTrackId) return 1;
      return timeline.tracks.indexOf(a).compareTo(timeline.tracks.indexOf(b));
    });

    TimelineTrack? targetTrack;
    Duration placementStart = desiredStart < Duration.zero
        ? Duration.zero
        : desiredStart;
    if (!forceNewTrack) {
      for (final candidate in compatibleTracks) {
        final candidateStart = appendToMainTrack
            ? candidate.clips.fold<Duration>(
                Duration.zero,
                (latest, clip) => clip.endTime > latest ? clip.endTime : latest,
              )
            : placementStart;
        final probe = TimelineClip(
          trackId: candidate.id,
          type: clipType,
          label: label,
          startTime: candidateStart,
          endTime: candidateStart + clipDuration,
        );
        if (candidate.canPlaceClip(probe)) {
          targetTrack = candidate;
          placementStart = candidateStart;
          break;
        }
      }
    }

    // Downloads should reuse the editor's existing lane instead of creating a
    // fresh overlay for every item. If the playhead is occupied, choose the
    // nearest valid gap in one of the existing compatible lanes.
    if (targetTrack == null &&
        reuseExistingTrackIfPresent &&
        compatibleTracks.isNotEmpty) {
      final placement = resolveClosestReusableTrackPlacement(
        tracks: compatibleTracks,
        clipType: clipType,
        desiredStart: placementStart,
        duration: clipDuration,
      );
      targetTrack = placement?.track;
      placementStart = placement?.start ?? placementStart;
    }

    targetTrack ??= _createOptionalTrack(timeline, section, clipType);
    if (targetTrack == null) {
      SnackBarHelper.showInfo(
        context,
        'Add or unlock a compatible track before inserting this clip.',
      );
      return false;
    }
    final resolvedTargetTrack = targetTrack;
    final isNewTrack = !timeline.tracks.any(
      (track) => track.id == resolvedTargetTrack.id,
    );
    if (appendToMainTrack && resolvedTargetTrack.clips.isNotEmpty) {
      placementStart = resolvedTargetTrack.clips.fold<Duration>(
        Duration.zero,
        (latest, clip) => clip.endTime > latest ? clip.endTime : latest,
      );
    }
    var workingTimeline = isNewTrack
        ? timeline.insertTrackUsingEditorRules(resolvedTargetTrack)
        : timeline;

    final audioMix = resolveTimelineInsertionAudioMix(
      assetType: assetType,
      section: section,
      metadata: metadata,
      enableEmbeddedAudio: enableEmbeddedAudio,
    );
    final clip = TimelineClip(
      trackId: resolvedTargetTrack.id,
      type: clipType,
      label: label,
      assetId: asset.id,
      startTime: placementStart,
      endTime: placementStart + clipDuration,
      sourceStartTime: sourceStart,
      sourceDuration: placementDuration ?? sourceDuration ?? clipDuration,
      fitMode:
          fitMode ??
          (section == TimelineTrackSection.overlay
              ? ClipFitMode.contain
              : ClipFitMode.cover),
      chromaKeyEnabled: chromaKeyEnabled,
      chromaKeyColor: chromaKeyColor,
      chromaKeySimilarity: chromaKeySimilarity,
      audioMix: audioMix,
      layer:
          resolvedTargetTrack.clips.fold<int>(
            -1,
            (highest, candidate) => math.max(highest, candidate.layer),
          ) +
          1,
    );

    var nextTracks = workingTimeline.tracks.map((track) {
      if (track.id != resolvedTargetTrack.id) return track;
      final clips = [...track.clips, clip]
        ..sort((a, b) => a.startTime.compareTo(b.startTime));
      return track.copyWith(clips: clips);
    }).toList();
    workingTimeline = workingTimeline.copyWith(
      assets: [
        ...timeline.assets,
        if (!timeline.assets.any((existing) => existing.id == asset.id)) asset,
      ],
      tracks: nextTracks,
    );

    ref.read(editorProvider.notifier).setTimeline(workingTimeline);
    ref.read(editorProvider.notifier).selectTrack(resolvedTargetTrack.id);
    ref.read(editorProvider.notifier).selectClip(clip.id);
    SnackBarHelper.showSuccess(
      context,
      appendToMainTrack ? '$label added to the base layer' : '$label added',
    );
    return true;
  }

  Future<void> _addTextClipAtPlayhead({String? preferredTrackId}) async {
    final editorState = ref.read(editorProvider);
    final timeline = editorState.timeline;
    final playhead = ref.read(playbackProvider).position;
    final maxDuration = _currentCompositionDuration(timeline);
    final endTime = (playhead + const Duration(seconds: 4)) > maxDuration
        ? maxDuration
        : playhead + const Duration(seconds: 4);
    if (endTime <= playhead) {
      SnackBarHelper.showInfo(
        context,
        'Add an image or video before adding text here.',
      );
      return;
    }
    final preferredId = preferredTrackId ?? editorState.selectedTrackId;
    final candidates =
        timeline.tracks
            .where(
              (track) =>
                  track.section == TimelineTrackSection.textSubtitle &&
                  !track.isLocked &&
                  track.acceptsClipType(TimelineTrackType.text),
            )
            .toList()
          ..sort((a, b) {
            if (a.id == preferredId) return -1;
            if (b.id == preferredId) return 1;
            return timeline.tracks
                .indexOf(a)
                .compareTo(timeline.tracks.indexOf(b));
          });
    final probe = TimelineClip(
      trackId: '',
      type: TimelineTrackType.text,
      label: 'Text',
      startTime: playhead,
      endTime: endTime,
    );
    final existingTrack = candidates
        .where((track) => track.canPlaceClip(probe.copyWith(trackId: track.id)))
        .firstOrNull;
    final targetTrack =
        existingTrack ??
        _createOptionalTrack(
          timeline,
          TimelineTrackSection.textSubtitle,
          TimelineTrackType.text,
        );
    if (targetTrack == null) return;
    if (!targetTrack.acceptsClipType(TimelineTrackType.text)) {
      SnackBarHelper.showInfo(
        context,
        'Add or unlock a text track before inserting text.',
      );
      return;
    }
    final workingTracks = existingTrack == null
        ? timeline.insertTrackUsingEditorRules(targetTrack).tracks
        : timeline.tracks;

    final clip = TimelineClip(
      trackId: targetTrack.id,
      type: TimelineTrackType.text,
      label: 'Text',
      text: 'Text',
      startTime: playhead,
      endTime: endTime,
      subtitleStyle: const SubtitleStyleModel(
        position: SubtitlePosition.center,
        fontSize: 32,
        maxWidthFactor: 0.75,
      ),
      fitMode: ClipFitMode.contain,
      layer:
          targetTrack.clips.fold<int>(
            -1,
            (highest, candidate) => math.max(highest, candidate.layer),
          ) +
          1,
    );

    final nextTracks = workingTracks.map((track) {
      if (track.id != targetTrack.id) return track;
      return track.copyWith(clips: [...track.clips, clip]);
    }).toList();

    await _openTextClipEditor(
      clip,
      isNew: true,
      insertionTimeline: timeline.copyWith(tracks: nextTracks),
    );
  }

  Future<void> _editTextClip(TimelineClip clip) async {
    if (clip.type != TimelineTrackType.text) return;
    final currentState = ref.read(editorProvider);
    final currentTrack = _trackForClip(clip, currentState);
    if (currentTrack == null || currentTrack.isLocked) return;
    await _openTextClipEditor(clip);
  }

  Future<void> _openClipAnimationSheetForSelection(TimelineClip clip) async {
    final editorState = ref.read(editorProvider);
    final track = _trackForClip(clip, editorState);
    if (track == null || track.isLocked || !clip.supportsClipAnimation) return;
    await _openClipAnimationSheet(clip, track);
  }
}
