part of '../editor_screen.dart';

/// Studio tools: edit the video by its transcript, and line clips up by
/// their audio. Each opens a sheet and applies one undoable edit.
extension _EditorStudioTranscriptSync on _EditorScreenState {
  /// Opens the transcript editor. Cutting words removes their time from
  /// every track as one undoable ripple edit; captions move with the cut.
  Future<void> _openTranscriptEditor() async {
    ref
        .read(playbackProvider.notifier)
        .requestTransport(PlaybackTransportCommand.pause);
    final words = buildTranscript(ref.read(subtitleProvider).entries);
    final outcome = await showModalBottomSheet<TranscriptEditorOutcome>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.3),
      builder: (_) => TranscriptEditorSheet(
        words: words,
        canCreateCaptions: true,
        onApply: (spans) {
          final result = _timelineCommandController.removeTimeRanges(spans);
          return result.succeeded ? null : (result.error ?? 'Nothing was cut.');
        },
      ),
    );
    if (!mounted || outcome == null) return;
    if (outcome.createCaptions) {
      await _handleGenerateSubtitles();
      return;
    }
    final seconds = (outcome.removed.inMilliseconds / 1000).toStringAsFixed(1);
    SnackBarHelper.showSuccess(
      context,
      'Cut ${outcome.cutWords} '
      '${outcome.cutWords == 1 ? 'word' : 'words'} · ${seconds}s shorter',
    );
  }

  /// Lines the selected clips up by their audio. The clip on the base track
  /// (or the first one) is the reference; every other clip moves on its own
  /// track, with its separated audio and captions, as one undoable edit.
  Future<void> _openSyncByAudio() async {
    final editorState = ref.read(editorProvider);
    final selection = TimelineAudioSync.resolveSelection(editorState.timeline, {
      ...editorState.selectedClipIds,
      if (editorState.selectedClipId != null) editorState.selectedClipId!,
    });
    if (selection.error != null) {
      SnackBarHelper.showError(context, selection.error!);
      return;
    }
    ref
        .read(playbackProvider.notifier)
        .requestTransport(PlaybackTransportCommand.pause);
    final outcome = await showModalBottomSheet<SyncByAudioOutcome>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.3),
      builder: (_) => SyncByAudioSheet(
        clips: selection.clips,
        trackNames: {
          for (final track in editorState.timeline.tracks) track.id: track.name,
        },
        initialReferenceId: selection.reference!.id,
        loadEnvelope: (clip) async {
          final sourcePath = await _existingAudioSourcePath(
            clip,
            ref.read(editorProvider),
          );
          if (sourcePath == null) {
            throw const AudioSyncException('The audio source is unavailable.');
          }
          return AudioSyncService.extractEnvelope(
            sourcePath: sourcePath,
            sourceStart: clip.sourceStartTime,
            sourceDuration: clip.sourceDuration,
          );
        },
        onApply: (starts, referenceId) {
          final result = _timelineCommandController.applyAudioSync(
            starts,
            referenceId: referenceId,
          );
          return result.succeeded ? null : (result.error ?? 'Nothing moved.');
        },
      ),
    );
    if (!mounted || outcome == null) return;
    SnackBarHelper.showSuccess(
      context,
      outcome.syncedClips == 0
          ? 'Already in sync'
          : 'Synced ${outcome.syncedClips} '
                '${outcome.syncedClips == 1 ? 'clip' : 'clips'} by audio',
    );
  }
}
