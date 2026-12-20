part of '../editor_screen.dart';

/// Keyboard shortcuts, transport and leaving the editor.
extension _EditorCommands on _EditorScreenState {
  bool _textEntryHasFocus() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    return focusContext.widget is EditableText ||
        focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  KeyEventResult _handleEditorKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (_isLeaving) return KeyEventResult.handled;
    if (_textEntryHasFocus()) return KeyEventResult.ignored;

    final keyboard = HardwareKeyboard.instance;
    final command = resolveEditorShortcut(
      key: event.logicalKey,
      controlOrMeta: keyboard.isControlPressed || keyboard.isMetaPressed,
      shift: keyboard.isShiftPressed,
      alt: keyboard.isAltPressed,
    );
    if (command == null) return KeyEventResult.ignored;
    if (event is KeyRepeatEvent && !isRepeatableEditorShortcut(command)) {
      return KeyEventResult.handled;
    }

    _runEditorShortcut(command);
    return KeyEventResult.handled;
  }

  void _runEditorShortcut(EditorShortcutCommand command) {
    switch (command) {
      case EditorShortcutCommand.undo:
        _undoLatestChange();
      case EditorShortcutCommand.redo:
        _redoLatestChange();
      case EditorShortcutCommand.save:
        unawaited(_saveFromShortcut());
      case EditorShortcutCommand.export:
        _showExportDialog();
      case EditorShortcutCommand.importMedia:
        unawaited(isDesktopPlatform ? _importMediaPool() : _pickOverlayMedia());
      case EditorShortcutCommand.selectAll:
        _executeTimelineCommand(TimelineEditorCommand.selectAll);
      case EditorShortcutCommand.copySelection:
        _executeTimelineCommand(TimelineEditorCommand.copy);
      case EditorShortcutCommand.cutSelection:
        _executeTimelineCommand(TimelineEditorCommand.cut);
      case EditorShortcutCommand.pasteSelection:
        _executeTimelineCommand(TimelineEditorCommand.paste);
      case EditorShortcutCommand.duplicateSelection:
        _executeTimelineCommand(TimelineEditorCommand.duplicate);
      case EditorShortcutCommand.rippleDeleteSelected:
        _executeTimelineCommand(TimelineEditorCommand.rippleDelete);
      case EditorShortcutCommand.splitSelected:
        _executeTimelineCommand(TimelineEditorCommand.splitSelected);
      case EditorShortcutCommand.togglePlayPause:
        _requestTransport(PlaybackTransportCommand.togglePlayPause);
      case EditorShortcutCommand.pause:
        _requestTransport(PlaybackTransportCommand.pause);
      case EditorShortcutCommand.playForward:
        _requestTransport(PlaybackTransportCommand.playForward);
      case EditorShortcutCommand.stepBackward:
        _requestTransport(PlaybackTransportCommand.stepBackward);
      case EditorShortcutCommand.stepForward:
        _requestTransport(PlaybackTransportCommand.stepForward);
      case EditorShortcutCommand.nudgeBackward:
        _nudgeSelectedClips(-1);
      case EditorShortcutCommand.nudgeForward:
        _nudgeSelectedClips(1);
      case EditorShortcutCommand.previousEditPoint:
        _jumpToAdjacentEditPoint(-1);
      case EditorShortcutCommand.nextEditPoint:
        _jumpToAdjacentEditPoint(1);
      case EditorShortcutCommand.jumpToStart:
        _requestTransport(PlaybackTransportCommand.jumpToStart);
      case EditorShortcutCommand.jumpToEnd:
        _requestTransport(PlaybackTransportCommand.jumpToEnd);
      case EditorShortcutCommand.setWorkAreaStart:
        _setWorkAreaStartAtPlayhead();
      case EditorShortcutCommand.setWorkAreaEnd:
        _setWorkAreaEndAtPlayhead();
      case EditorShortcutCommand.clearWorkArea:
        _clearWorkArea();
      case EditorShortcutCommand.toggleSnapping:
        _toggleTimelineSnapping();
      case EditorShortcutCommand.deleteSelectedClip:
        _executeTimelineCommand(TimelineEditorCommand.delete);
      case EditorShortcutCommand.splitAtPlayhead:
        _splitEveryTrackAtPlayhead();
      case EditorShortcutCommand.addMarker:
        _addChapterMarker();
      case EditorShortcutCommand.toggleFullscreen:
        _setPreviewFullscreen(!_isPreviewFullscreen);
      case EditorShortcutCommand.toggleFramingGuides:
        _toggleFramingGuides();
      case EditorShortcutCommand.dismiss:
        if (_isPreviewFullscreen) {
          _setPreviewFullscreen(false);
        } else {
          ref.read(editorProvider.notifier).clearClipSelection();
        }
      case EditorShortcutCommand.showShortcutHelp:
        _showKeyboardShortcuts();
    }
  }

  bool _executeTimelineCommand(TimelineEditorCommand command) {
    final controller = _timelineCommandController;
    if (!controller.canExecute(command)) return false;
    return controller.execute(command);
  }

  void _requestTransport(PlaybackTransportCommand command) {
    ref.read(playbackProvider.notifier).requestTransport(command);
  }

  void _jumpToAdjacentEditPoint(int direction) {
    final timeline = ref.read(editorProvider).timeline;
    final currentUs = ref.read(playbackProvider).position.inMicroseconds;
    final boundaries = <int>{0, timeline.duration.inMicroseconds};
    for (final track in timeline.tracks) {
      for (final clip in track.clips) {
        boundaries
          ..add(clip.startTime.inMicroseconds)
          ..add(clip.endTime.inMicroseconds);
      }
    }
    final ordered = boundaries.where((value) => value >= 0).toList()..sort();
    final targetUs = direction < 0
        ? ordered.lastWhere((value) => value < currentUs, orElse: () => 0)
        : ordered.firstWhere(
            (value) => value > currentUs,
            orElse: () => timeline.duration.inMicroseconds,
          );
    ref
        .read(playbackProvider.notifier)
        .requestSeek(Duration(microseconds: targetUs));
  }

  void _setWorkAreaStartAtPlayhead() {
    final position = ref.read(playbackProvider).position;
    ref
        .read(editorProvider.notifier)
        .setWorkspaceSettings(
          (settings) => settings.withWorkAreaStart(position),
        );
  }

  void _setWorkAreaEndAtPlayhead() {
    final position = ref.read(playbackProvider).position;
    ref
        .read(editorProvider.notifier)
        .setWorkspaceSettings((settings) => settings.withWorkAreaEnd(position));
  }

  void _clearWorkArea() {
    ref
        .read(editorProvider.notifier)
        .setWorkspaceSettings(
          (settings) => settings.copyWith(
            clearWorkAreaStart: true,
            clearWorkAreaEnd: true,
          ),
        );
  }

  void _toggleTimelineSnapping() {
    final enabled = ref
        .read(editorProvider)
        .timeline
        .workspaceSettings
        .snapping
        .enabled;
    ref
        .read(editorProvider.notifier)
        .setWorkspaceSettings(
          (settings) => settings.copyWith(
            snapping: settings.snapping.copyWith(enabled: !enabled),
          ),
        );
    SnackBarHelper.showInfo(context, 'Snapping ${enabled ? 'off' : 'on'}');
  }

  void _undoLatestChange() {
    final editor = ref.read(editorProvider.notifier);
    final subtitles = ref.read(subtitleProvider.notifier);
    final editorSequence = editor.latestUndoSequence ?? -1;
    final subtitleSequence = subtitles.latestUndoSequence ?? -1;
    if (editorSequence >= subtitleSequence && editor.canUndo) {
      editor.undo();
    } else if (subtitles.canUndo) {
      subtitles.undo();
    }
  }

  void _redoLatestChange() {
    final editor = ref.read(editorProvider.notifier);
    final subtitles = ref.read(subtitleProvider.notifier);
    final editorSequence = editor.latestRedoSequence ?? -1;
    final subtitleSequence = subtitles.latestRedoSequence ?? -1;
    if (editorSequence >= subtitleSequence && editor.canRedo) {
      editor.redo();
    } else if (subtitles.canRedo) {
      subtitles.redo();
    }
  }

  Future<void> _saveFromShortcut() async {
    await _flushProjectSave(
      syncRemote: false,
      changeType: 'desktop_save_shortcut',
    );
    if (!mounted) return;
    final error = _localSaveError;
    if (error == null) {
      SnackBarHelper.showSuccess(context, 'Project saved locally');
    } else {
      SnackBarHelper.showError(context, 'Local save failed: $error');
    }
  }

  Future<void> _requestEditorExit() async {
    final canExit = await _prepareEditorExit();
    if (!canExit || !mounted) return;

    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final didPop = await Navigator.of(context).maybePop();
    if (!didPop && mounted) {
      _rebuild(() {
        _allowPopAfterSave = false;
        _isLeaving = false;
      });
    }
  }

  Future<bool> _prepareForDesktopWindowClose() => _prepareEditorExit();

  Future<bool> _prepareEditorExit() async {
    final activePreparation = _activeExitPreparation;
    if (activePreparation != null) return activePreparation;

    final preparation = _doPrepareEditorExit();
    _activeExitPreparation = preparation;
    try {
      return await preparation;
    } finally {
      if (identical(_activeExitPreparation, preparation)) {
        _activeExitPreparation = null;
      }
    }
  }

  Future<bool> _doPrepareEditorExit() async {
    if (!mounted) return true;
    if (_isLeaving) return false;
    _rebuild(() => _isLeaving = true);

    // Do not queue this barrier behind a possibly slow Firestore sync. Local
    // project storage has its own per-project write queue, so it can safely
    // persist the newest snapshot as soon as any earlier disk write finishes.
    for (var attempt = 0; attempt < 5; attempt++) {
      await _saveLocalProjectForExit();
      if (!mounted || _localSaveError != null) break;
      await WidgetsBinding.instance.endOfFrame;
      if (!_hasUnsavedLocalChanges) break;
    }
    if (!mounted) return true;

    var leaveWithoutSaving = false;
    final error = _localSaveError;
    if (error != null) {
      leaveWithoutSaving =
          await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (dialogContext) => AlertDialog(
              title: const Text('Project could not be saved'),
              content: const Text(
                'CaptionCraft could not write your latest changes to local '
                'storage. Check free space and folder access before leaving.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Keep editing'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('Leave without saving'),
                ),
              ],
            ),
          ) ??
          false;
      if (!mounted) return true;
      if (!leaveWithoutSaving) {
        _rebuild(() => _isLeaving = false);
        return false;
      }
    }
    if (_hasUnsavedLocalChanges && !leaveWithoutSaving) {
      _rebuild(() => _isLeaving = false);
      SnackBarHelper.showWarning(
        context,
        'The project changed while closing. Try again after the current task finishes.',
      );
      return false;
    }
    if (leaveWithoutSaving) {
      _hasUnsavedLocalChanges = false;
    }

    _rebuild(() => _allowPopAfterSave = true);
    return true;
  }

  Future<void> _saveLocalProjectForExit() async {
    if (!widget._persistenceEnabled) {
      _hasUnsavedLocalChanges = false;
      _localSaveError = null;
      return;
    }
    _saveDebounce?.cancel();
    _remoteSaveDebounce?.cancel();
    final project = _captureProjectSnapshot();
    _hasUnsavedLocalChanges = true;
    try {
      await EditorChangeLogService.saveLocalSnapshot(
        project: project,
        changeType: 'editor_popped',
      );
      _lastSavedAt = DateTime.now();
      _localSaveError = null;
      if (identical(project, _projectSnapshot)) {
        _hasUnsavedLocalChanges = false;
      }
    } catch (error) {
      _localSaveError = error;
    }
    if (mounted && !_isClosing) _rebuild(() {});
  }
}
