part of '../editor_screen.dart';

/// The text clip editor and clip transitions.
extension _EditorTextClips on _EditorScreenState {
  Future<void> _openTextClipEditor(
    TimelineClip originalClip, {
    bool isNew = false,
    EditorTimeline? insertionTimeline,
  }) async {
    final scaffold = _scaffoldKey.currentState;
    if (scaffold == null) return;
    final previousSheet = _textEditorSheetController;
    if (previousSheet != null) {
      previousSheet.close();
      await previousSheet.closed;
      if (!mounted) return;
    }

    final editorNotifier = ref.read(editorProvider.notifier);
    var gestureOpen = false;
    if (isNew && insertionTimeline != null) {
      editorNotifier.beginTimelineGestureEdit();
      gestureOpen = true;
      editorNotifier.setTimeline(
        insertionTimeline,
        recordHistory: false,
        gestureUpdate: true,
      );
      editorNotifier.selectTrack(originalClip.trackId);
      editorNotifier.selectClip(originalClip.id);
    }

    final controller = TextEditingController(
      text: originalClip.text ?? originalClip.label,
    );
    if (isNew) {
      controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: controller.text.length,
      );
    }
    final focusNode = FocusNode();
    var liveStyle =
        originalClip.subtitleStyle ??
        const SubtitleStyleModel(
          position: SubtitlePosition.center,
          fontSize: 32,
          maxWidthFactor: 0.75,
        );
    var keepChanges = true;
    var isClosing = false;
    if (!gestureOpen) {
      editorNotifier.beginTimelineGestureEdit();
      gestureOpen = true;
    }

    void updateClip({String? text, SubtitleStyleModel? style}) {
      final liveClip = _clipById(originalClip.id, ref.read(editorProvider));
      if (liveClip == null) return;
      final nextText = text ?? liveClip.text ?? liveClip.label;
      _updateTimelineClip(
        liveClip,
        (current) => current.copyWith(
          label: nextText.trim().isEmpty ? 'Text' : nextText.trim(),
          text: nextText,
          subtitleStyle: style ?? current.subtitleStyle ?? liveStyle,
        ),
        recordHistory: false,
      );
    }

    late PersistentBottomSheetController sheetController;
    void closeSheet() {
      if (isClosing) return;
      isClosing = true;
      focusNode.unfocus();
      sheetController.close();
    }

    sheetController = scaffold.showBottomSheet(
      (sheetContext) => TextClipEditorSheet(
        key: ValueKey('text_editor_sheet_${originalClip.id}'),
        title: isNew ? 'Add text' : 'Edit text',
        controller: controller,
        focusNode: focusNode,
        initialStyle: liveStyle,
        autofocus: isNew,
        onTextChanged: (value) => updateClip(text: value),
        onStyleChanged: (style) {
          liveStyle = style;
          updateClip(style: style);
        },
        onDone: closeSheet,
        onCancel: () {
          keepChanges = false;
          closeSheet();
        },
      ),
      backgroundColor: Colors.transparent,
      elevation: 0,
      enableDrag: false,
    );
    _textEditorSheetController = sheetController;
    await sheetController.closed;
    if (identical(_textEditorSheetController, sheetController)) {
      _textEditorSheetController = null;
    }

    final shouldKeepChanges = keepChanges && controller.text.trim().isNotEmpty;
    if (gestureOpen) {
      gestureOpen = false;
      if (shouldKeepChanges) {
        editorNotifier.endTimelineGestureEdit();
      } else {
        editorNotifier.cancelTimelineGestureEdit();
      }
    }
    // `PersistentBottomSheetController.closed` can complete during the same
    // frame in which the route removes its TextField. Dispose input objects on
    // the next frame so the departing focus/animation widgets never observe a
    // disposed notifier.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      focusNode.dispose();
      controller.dispose();
    });
    if (mounted && shouldKeepChanges && !isNew) {
      SnackBarHelper.showSuccess(context, 'Text updated');
    }
  }

  void _updateSelectedClipTransition({
    required TimelineClip clip,
    bool updateIntro = false,
    bool updateOutro = true,
    TransitionType? type,
    int? durationMs,
  }) {
    final editorState = ref.read(editorProvider);
    final liveClip = _clipById(clip.id, editorState);
    final track = _trackForClip(liveClip, editorState);
    if (liveClip == null ||
        track == null ||
        track.isLocked ||
        !liveClip.supportsClipAnimation) {
      return;
    }
    _updateTimelineClip(
      liveClip,
      (current) => current.copyWith(
        introTransition: updateIntro
            ? current.introTransition.copyWith(
                type: type ?? current.introTransition.type,
                durationMs: durationMs ?? current.introTransition.durationMs,
              )
            : current.introTransition,
        outroTransition: updateOutro
            ? current.outroTransition.copyWith(
                type: type ?? current.outroTransition.type,
                durationMs: durationMs ?? current.outroTransition.durationMs,
              )
            : current.outroTransition,
      ),
    );
  }
}
