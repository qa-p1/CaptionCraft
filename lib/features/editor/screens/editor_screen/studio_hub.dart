part of '../editor_screen.dart';

/// The Studio tools hub: every pro editing tool in one searchable sheet,
/// reachable from the dock on phones and the toolbar on desktop.
extension _EditorStudioHub on _EditorScreenState {
  List<StudioTool> _studioTools() {
    final state = ref.read(editorProvider);
    final clip = _selectedClipFromState(state);
    final selectedCount = {
      ...state.selectedClipIds,
      ?state.selectedClipId,
    }.length;
    String? needsClip(bool ok, String message) => ok ? null : message;
    return [
      const StudioTool(
        id: 'transcript',
        section: 'Cut the story',
        title: 'Edit by transcript',
        description: 'Delete words to cut the video. Filler words in one tap.',
        icon: Icons.notes_rounded,
        color: kTrackCaption,
      ),
      StudioTool(
        id: 'remove_pauses',
        section: 'Cut the story',
        title: 'Remove pauses',
        description: 'Find silences and jump-cut every track at once.',
        icon: Icons.content_cut_rounded,
        color: kTrackCaption,
        hint: needsClip(clip != null, 'Select a clip with sound'),
      ),
      StudioTool(
        id: 'scenes',
        section: 'Cut the story',
        title: 'Split scenes',
        description: 'Cut a video clip at every scene change.',
        icon: Icons.view_carousel_rounded,
        color: kTrackCaption,
        hint: needsClip(clip != null, 'Select a video clip'),
      ),
      StudioTool(
        id: 'beats',
        section: 'Music and sound',
        title: 'Detect beats',
        description: 'Beat markers and cut your clips to the music.',
        icon: Icons.graphic_eq_rounded,
        color: kTrackAudio,
        hint: needsClip(clip != null, 'Select a music clip'),
      ),
      StudioTool(
        id: 'sync_audio',
        section: 'Music and sound',
        title: 'Sync by audio',
        description: 'Line up camera angles and recorders by their sound.',
        icon: Icons.multitrack_audio_rounded,
        color: kTrackAudio,
        hint: needsClip(selectedCount >= 2, 'Select 2 or more clips'),
      ),
      const StudioTool(
        id: 'voiceover',
        section: 'Music and sound',
        title: 'Voiceover',
        description: 'Record narration straight onto the timeline.',
        icon: Icons.mic_rounded,
        color: kTrackAudio,
      ),
      const StudioTool(
        id: 'sfx',
        section: 'Music and sound',
        title: 'Sound effects',
        description: 'Search sound effects and music to drop in.',
        icon: Icons.library_music_rounded,
        color: kTrackAudio,
      ),
      StudioTool(
        id: 'layouts',
        section: 'Compose',
        title: 'Layouts',
        description: 'Split screen, grids and picture in picture.',
        icon: Icons.dashboard_rounded,
        color: kTrackOverlay,
        hint: needsClip(selectedCount >= 2, 'Select 2 to 4 clips'),
      ),
      StudioTool(
        id: 'reframe',
        section: 'Compose',
        title: 'Auto reframe',
        description: 'Follow the subject into 9:16, 1:1, 4:5 or 16:9.',
        icon: Icons.center_focus_strong_rounded,
        color: kTrackOverlay,
        hint: needsClip(clip != null, 'Select a main-track clip'),
      ),
      const StudioTool(
        id: 'guides',
        section: 'Compose',
        title: 'Framing guides',
        description: 'Thirds, centre, safe areas and social app UI.',
        icon: Icons.grid_on_rounded,
        color: kTrackOverlay,
      ),
      StudioTool(
        id: 'speed_ramp',
        section: 'Motion',
        title: 'Speed ramp',
        description: 'Montage, Hero, Bullet and other speed curves.',
        icon: Icons.speed_rounded,
        color: kTrackText,
        hint: needsClip(clip != null, 'Select a video clip'),
      ),
      StudioTool(
        id: 'label',
        section: 'Organise',
        title: 'Colour label',
        description: 'Tag clips by colour to find them at a glance.',
        icon: Icons.label_rounded,
        color: kTrackEffect,
        hint: needsClip(clip != null, 'Select clips to label'),
      ),
      const StudioTool(
        id: 'caption_lab',
        section: 'Captions',
        title: 'Caption Lab',
        description: 'Clean up, retime and polish captions.',
        icon: Icons.auto_awesome_rounded,
        color: kTrackCaption,
      ),
      const StudioTool(
        id: 'translate',
        section: 'Captions',
        title: 'Translate captions',
        description: 'Captions in any language.',
        icon: Icons.translate_rounded,
        color: kTrackCaption,
      ),
    ];
  }

  Future<void> _openStudioTools() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.3),
      builder: (_) => StudioToolsSheet(tools: _studioTools()),
    );
    if (!mounted || picked == null) return;
    await _runStudioTool(picked);
  }

  Future<void> _runStudioTool(String id) async {
    final state = ref.read(editorProvider);
    final clip = _selectedClipFromState(state);
    final track = _trackForClip(clip, state);
    final editable = clip != null && track != null && !track.isLocked;
    switch (id) {
      case 'transcript':
        return _openTranscriptEditor();
      case 'remove_pauses':
        final owner = clip == null
            ? null
            : _audioOwnerForClip(state.timeline, clip);
        final audioClip = owner?.clip;
        if (owner == null ||
            audioClip == null ||
            owner.track.isLocked ||
            !state.timeline.clipHasAudio(audioClip)) {
          SnackBarHelper.showError(
            context,
            'Select an unlocked clip with sound first.',
          );
          return;
        }
        if (audioClip.isReversed || audioClip.freezeFrame) {
          SnackBarHelper.showError(
            context,
            'Remove pauses works on clips playing forward.',
          );
          return;
        }
        return _openRemovePausesSheet(audioClip);
      case 'scenes':
        return _openSceneSplit();
      case 'beats':
        return _openBeatDetection();
      case 'sync_audio':
        return _openSyncByAudio();
      case 'voiceover':
        return _openVoiceoverSheet();
      case 'sfx':
        return _openSfxLibrarySheet();
      case 'layouts':
        return _openLayoutTemplates();
      case 'reframe':
        if (!editable || !_canAutoReframe(clip)) {
          SnackBarHelper.showError(
            context,
            'Select an unlocked video or photo on the main track first.',
          );
          return;
        }
        return _openAutoReframeSheet(clip);
      case 'guides':
        return _openFramingGuides();
      case 'speed_ramp':
        if (!editable ||
            !clip.supportsSourceTiming ||
            clip.freezeFrame ||
            (clip.type != TimelineTrackType.video &&
                clip.type != TimelineTrackType.audio)) {
          SnackBarHelper.showError(
            context,
            'Select an unlocked video or audio clip first.',
          );
          return;
        }
        return _openSpeedRampSheet(clip);
      case 'label':
        return _openClipColorLabel();
      case 'caption_lab':
        return _openCreatorLab();
      case 'translate':
        return _openTranslateCaptionsSheet();
    }
  }
}
