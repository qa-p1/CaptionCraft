part of '../editor_screen.dart';

/// Debounced local and remote project saves.
extension _EditorPersistence on _EditorScreenState {
  void _scheduleProjectSave({
    bool immediate = false,
    String changeType = 'editor_change',
  }) {
    if (!_editorInitialized || !widget._persistenceEnabled) return;
    _saveDebounce?.cancel();
    _remoteSaveDebounce?.cancel();
    final userUid = ref.read(currentUserProvider)?.uid;
    final editorState = ref.read(editorProvider);
    if (!immediate && editorState.isTimelineGestureEditing) {
      // Keep a shallow, current fallback for unexpected route disposal. Merge
      // and normalize the caption document once at commit, rather than for
      // every pointer sample. Lifecycle/close flushes still capture immediately.
      final subtitles = ref.read(subtitleProvider);
      final now = DateTime.now();
      _projectSnapshot = _projectSnapshot.copyWith(
        timeline: editorState.timeline,
        durationMs: editorState.timeline.duration.inMilliseconds,
        subtitles: subtitles.entries,
        globalStyle: subtitles.globalStyle,
        lastModifiedAt: now,
        captionsModifiedAt: _changeAffectsCaptions(changeType)
            ? now
            : _projectSnapshot.captionsModifiedAt,
      );
      _hasUnsavedLocalChanges = true;
      if (userUid != null) {
        _remoteSyncPending = true;
      }
      return;
    }
    final project = _captureProjectSnapshot(
      captionsChanged: _changeAffectsCaptions(changeType),
    );
    _hasUnsavedLocalChanges = true;
    if (userUid != null) {
      _remoteSyncPending = true;
    }
    if (immediate) {
      unawaited(
        _saveProjectState(
          project: project,
          userUid: userUid,
          syncRemote: true,
          changeType: changeType,
        ),
      );
      return;
    }

    // Timeline drags can publish dozens of revisions per second. Keep the
    // latest snapshot in memory, then coalesce disk writes after the gesture
    // settles instead of serializing the entire project for every pointer move.
    _saveDebounce = Timer(const Duration(milliseconds: 650), () {
      unawaited(
        _saveProjectState(
          project: _projectSnapshot,
          userUid: userUid,
          syncRemote: false,
          changeType: changeType,
        ),
      );
    });
    _remoteSaveDebounce = Timer(const Duration(seconds: 2), () {
      unawaited(
        _saveProjectState(
          project: _projectSnapshot,
          userUid: userUid,
          syncRemote: true,
          changeType: '${changeType}_remote_sync',
        ),
      );
    });
  }

  Future<void> _flushProjectSave({
    bool syncRemote = true,
    String changeType = 'editor_flush',
  }) async {
    if (!widget._persistenceEnabled) return;
    _saveDebounce?.cancel();
    _remoteSaveDebounce?.cancel();
    final userUid = ref.read(currentUserProvider)?.uid;
    final project = _captureProjectSnapshot();
    _hasUnsavedLocalChanges = true;
    await _saveProjectState(
      project: project,
      userUid: userUid,
      syncRemote: syncRemote,
      changeType: changeType,
    );
  }

  Project _captureProjectSnapshot({bool captionsChanged = false}) {
    if (!_editorInitialized) return _projectSnapshot;

    final subtitleState = ref.read(subtitleProvider);
    final editorState = ref.read(editorProvider);
    final entries = List<SubtitleEntry>.from(subtitleState.entries);
    final mergedTimeline = editorState.timeline.mergeSubtitleEntries(
      subtitles: entries,
      globalStyle: subtitleState.globalStyle,
    );
    final now = DateTime.now();
    final project = _projectSnapshot.copyWith(
      subtitles: entries,
      globalStyle: subtitleState.globalStyle,
      timeline: mergedTimeline,
      durationMs: mergedTimeline.duration.inMilliseconds,
      lastModifiedAt: now,
      captionsModifiedAt: captionsChanged
          ? now
          : _projectSnapshot.captionsModifiedAt,
    );
    _projectSnapshot = project;
    return project;
  }

  bool _changeAffectsCaptions(String changeType) {
    return changeType.contains('subtitle') ||
        changeType.contains('caption') ||
        changeType.contains('style');
  }

  Future<void> _saveProjectState({
    required Project project,
    required String? userUid,
    bool syncRemote = true,
    String changeType = 'editor_change',
  }) {
    _queuedProjectSnapshot = project;
    _queuedRemoteSync = _queuedRemoteSync || (syncRemote && userUid != null);
    if (userUid != null) {
      _queuedUserUid = userUid;
    }
    _queuedChangeType = changeType;

    final activeSave = _activeProjectSave;
    if (activeSave != null) return activeSave;

    final saveDrain = _drainProjectSaves();
    _activeProjectSave = saveDrain;
    return saveDrain;
  }

  Future<void> _drainProjectSaves() async {
    _isSavingProject = true;
    if (mounted && !_isClosing) {
      _rebuild(() {});
    }

    try {
      while (_queuedProjectSnapshot != null) {
        final project = _queuedProjectSnapshot!;
        final shouldSyncRemote = _queuedRemoteSync;
        final userUid = _queuedUserUid;
        final changeType = _queuedChangeType;

        _queuedProjectSnapshot = null;
        _queuedRemoteSync = false;
        _queuedUserUid = null;
        _queuedChangeType = 'queued_editor_change';

        var savedLocally = false;
        try {
          await EditorChangeLogService.saveLocalSnapshot(
            project: project,
            changeType: changeType,
          );
          savedLocally = true;
          _lastSavedAt = DateTime.now();
          _localSaveError = null;
          if (identical(project, _projectSnapshot)) {
            _hasUnsavedLocalChanges = false;
          }
        } catch (error) {
          _localSaveError = error;
        }

        if (savedLocally && shouldSyncRemote && userUid != null) {
          if (_queuedProjectSnapshot != null) {
            _queuedRemoteSync = true;
            _queuedUserUid ??= userUid;
          } else {
            try {
              await FirebaseService.saveProject(
                userUid,
                project.id,
                project.toFirestore(),
              );
              _remoteSyncPending = false;
            } catch (_) {
              _remoteSyncPending = true;
            }
          }
        }
      }
    } finally {
      // Clear the drain synchronously with its final queue check. Leaving the
      // completed Future installed until a later `whenComplete` callback lets
      // a save queued in that gap attach to a drain that can no longer see it.
      _activeProjectSave = null;
      _isSavingProject = false;
      if (mounted && !_isClosing) {
        _rebuild(() {});
      }
    }
  }

  String _safeProjectName() {
    final cleaned = widget.project.name
        .replaceAll(RegExp(r'[^A-Za-z0-9_\-]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return cleaned.isEmpty ? 'caption_craft' : cleaned;
  }
}
