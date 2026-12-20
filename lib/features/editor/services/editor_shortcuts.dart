import 'package:flutter/services.dart';

enum EditorShortcutCommand {
  undo,
  redo,
  save,
  export,
  importMedia,
  selectAll,
  togglePlayPause,
  pause,
  playForward,
  stepBackward,
  stepForward,
  nudgeBackward,
  nudgeForward,
  previousEditPoint,
  nextEditPoint,
  jumpToStart,
  jumpToEnd,
  setWorkAreaStart,
  setWorkAreaEnd,
  clearWorkArea,
  toggleSnapping,
  copySelection,
  cutSelection,
  pasteSelection,
  duplicateSelection,
  rippleDeleteSelected,
  splitSelected,
  deleteSelectedClip,
  splitAtPlayhead,
  addMarker,
  toggleFullscreen,
  toggleFramingGuides,
  dismiss,
  showShortcutHelp,
}

EditorShortcutCommand? resolveEditorShortcut({
  required LogicalKeyboardKey key,
  required bool controlOrMeta,
  required bool shift,
  required bool alt,
}) {
  if (controlOrMeta) {
    if (key == LogicalKeyboardKey.keyZ) {
      return shift ? EditorShortcutCommand.redo : EditorShortcutCommand.undo;
    }
    if (key == LogicalKeyboardKey.keyY) return EditorShortcutCommand.redo;
    if (key == LogicalKeyboardKey.keyS) return EditorShortcutCommand.save;
    if (key == LogicalKeyboardKey.keyE) return EditorShortcutCommand.export;
    if (key == LogicalKeyboardKey.keyI) {
      return EditorShortcutCommand.importMedia;
    }
    if (key == LogicalKeyboardKey.keyA) {
      return EditorShortcutCommand.selectAll;
    }
    if (key == LogicalKeyboardKey.keyC) {
      return EditorShortcutCommand.copySelection;
    }
    if (key == LogicalKeyboardKey.keyV) {
      return EditorShortcutCommand.pasteSelection;
    }
    if (key == LogicalKeyboardKey.keyX) {
      return EditorShortcutCommand.cutSelection;
    }
    if (key == LogicalKeyboardKey.keyD) {
      return EditorShortcutCommand.duplicateSelection;
    }
    if (key == LogicalKeyboardKey.keyK) {
      return EditorShortcutCommand.splitSelected;
    }
    if (key == LogicalKeyboardKey.keyB) {
      return EditorShortcutCommand.splitAtPlayhead;
    }
    return null;
  }

  if (key == LogicalKeyboardKey.space) {
    return EditorShortcutCommand.togglePlayPause;
  }
  if (key == LogicalKeyboardKey.keyJ) {
    return EditorShortcutCommand.stepBackward;
  }
  if (key == LogicalKeyboardKey.keyK) return EditorShortcutCommand.pause;
  if (key == LogicalKeyboardKey.keyL) {
    return EditorShortcutCommand.playForward;
  }
  if (key == LogicalKeyboardKey.arrowLeft) {
    return alt
        ? EditorShortcutCommand.nudgeBackward
        : EditorShortcutCommand.stepBackward;
  }
  if (key == LogicalKeyboardKey.arrowRight) {
    return alt
        ? EditorShortcutCommand.nudgeForward
        : EditorShortcutCommand.stepForward;
  }
  if (key == LogicalKeyboardKey.arrowUp) {
    return EditorShortcutCommand.previousEditPoint;
  }
  if (key == LogicalKeyboardKey.arrowDown) {
    return EditorShortcutCommand.nextEditPoint;
  }
  if (key == LogicalKeyboardKey.keyI) {
    return EditorShortcutCommand.setWorkAreaStart;
  }
  if (key == LogicalKeyboardKey.keyO) {
    return EditorShortcutCommand.setWorkAreaEnd;
  }
  if (alt && key == LogicalKeyboardKey.keyX) {
    return EditorShortcutCommand.clearWorkArea;
  }
  if (key == LogicalKeyboardKey.keyN) {
    return EditorShortcutCommand.toggleSnapping;
  }
  if (key == LogicalKeyboardKey.home) {
    return EditorShortcutCommand.jumpToStart;
  }
  if (key == LogicalKeyboardKey.end) return EditorShortcutCommand.jumpToEnd;
  if (key == LogicalKeyboardKey.delete || key == LogicalKeyboardKey.backspace) {
    return shift
        ? EditorShortcutCommand.rippleDeleteSelected
        : EditorShortcutCommand.deleteSelectedClip;
  }
  if (key == LogicalKeyboardKey.keyM) {
    return EditorShortcutCommand.addMarker;
  }
  if (key == LogicalKeyboardKey.keyF) {
    return EditorShortcutCommand.toggleFullscreen;
  }
  if (key == LogicalKeyboardKey.keyG) {
    return EditorShortcutCommand.toggleFramingGuides;
  }
  if (key == LogicalKeyboardKey.escape) return EditorShortcutCommand.dismiss;
  if (shift && key == LogicalKeyboardKey.slash) {
    return EditorShortcutCommand.showShortcutHelp;
  }
  return null;
}

bool isRepeatableEditorShortcut(EditorShortcutCommand command) {
  return command == EditorShortcutCommand.stepBackward ||
      command == EditorShortcutCommand.stepForward ||
      command == EditorShortcutCommand.nudgeBackward ||
      command == EditorShortcutCommand.nudgeForward ||
      command == EditorShortcutCommand.previousEditPoint ||
      command == EditorShortcutCommand.nextEditPoint;
}
