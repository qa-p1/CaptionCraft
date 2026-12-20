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
}
