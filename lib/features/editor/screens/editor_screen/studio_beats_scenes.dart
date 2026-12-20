part of '../editor_screen.dart';

/// Studio tools: find the beat of the music and cut to it. Opens a sheet and
/// applies one undoable edit.
extension _EditorStudioBeatsScenes on _EditorScreenState {
  /// Detects the beats of the selected music (or video with sound). Adds
  /// beat markers over the clip, or cuts the selected video and image
  /// clips (or the base video under the music) on the beat.
  Future<void> _openBeatDetection() async {
    final editorState = ref.read(editorProvider);
    final selected = _selectedClipFromState(editorState);
    if (selected == null) {
      SnackBarHelper.showError(
        context,
        'Select a music or video clip with sound first.',
      );
      return;
    }
    final owner = _audioOwnerForClip(editorState.timeline, selected);
    if (owner == null || !editorState.timeline.clipHasAudio(owner.clip)) {
      SnackBarHelper.showError(
        context,
        'This clip has no audio to find beats in.',
      );
      return;
    }
    final music = owner.clip;
    final reason = BeatDetectionService.unsupportedReason(music);
    if (reason != null) {
      SnackBarHelper.showError(context, reason);
      return;
    }
    ref
        .read(playbackProvider.notifier)
        .requestTransport(PlaybackTransportCommand.pause);
    final sourcePath = await _existingAudioSourcePath(music, editorState);
    if (!mounted) return;
    if (sourcePath == null) {
      SnackBarHelper.showError(context, 'The audio source is unavailable.');
      return;
    }
    var lockedClips = 0;
    final outcome = await showModalBottomSheet<BeatDetectionOutcome>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.3),
      builder: (_) => BeatDetectionSheet(
        clip: music,
        analyse: () => BeatDetectionService.analyseSource(
          sourcePath: sourcePath,
          sourceStart: music.sourceStartTime,
          sourceDuration: music.sourceDuration,
        ),
        onAddMarkers: (beats) {
          final live = ref.read(editorProvider);
          final liveMusic = _clipById(music.id, live);
          if (liveMusic == null) {
            return const BeatActionResult.failure(
              'The music clip is no longer on the timeline.',
            );
          }
          ref
              .read(editorProvider.notifier)
              .setTimeline(
                TimelineBeatSceneEdits.replaceBeatMarkers(
                  live.timeline,
                  from: liveMusic.startTime,
                  to: liveMusic.endTime,
                  beats: beats,
                ),
              );
          return BeatActionResult.success(beats.length);
        },
        onCutClips: (beats) {
          final live = ref.read(editorProvider);
          final liveMusic = _clipById(music.id, live);
          if (liveMusic == null) {
            return const BeatActionResult.failure(
              'The music clip is no longer on the timeline.',
            );
          }
          final plan = TimelineBeatSceneEdits.planBeatCuts(
            timeline: live.timeline,
            music: liveMusic,
            beats: beats,
            selectedClipIds: {...live.selectedClipIds, ?live.selectedClipId},
          );
          if (plan.error != null) {
            return BeatActionResult.failure(plan.error!);
          }
          final done = TimelineBeatSceneEdits.applySplits(
            plan.splits,
            editor: ref.read(editorProvider.notifier),
            controller: _timelineCommandController,
          );
          if (done == 0) {
            return const BeatActionResult.failure('Nothing was cut.');
          }
          lockedClips = plan.lockedClips;
          return BeatActionResult.success(done);
        },
      ),
    );
    if (!mounted || outcome == null) return;
    final count = outcome.count;
    final message = switch (outcome.action) {
      BeatDetectionAction.markers =>
        'Added $count beat ${count == 1 ? 'marker' : 'markers'}',
      BeatDetectionAction.cuts =>
        'Cut $count ${count == 1 ? 'time' : 'times'} on the beat'
            '${lockedClips > 0 ? ' · $lockedClips on locked tracks left alone' : ''}',
    };
    SnackBarHelper.showSuccess(context, message);
  }
}
