part of '../editor_screen.dart';

/// The editor app bar and keyboard shortcut reference.
extension _EditorToolbar on _EditorScreenState {
  Future<void> _showKeyboardShortcuts() async {
    final modifier = Platform.isMacOS ? '⌘' : 'Ctrl';
    const transport = <(String, String)>[
      ('Space', 'Play or pause'),
      ('J / K / L', 'Previous frame / pause / play'),
      ('← / →', 'Previous / next frame'),
      ('Alt + ← / →', 'Nudge selected clips'),
      ('↑ / ↓', 'Previous / next edit point'),
      ('Home / End', 'Jump to start / end'),
      ('I / O', 'Set work-area in / out'),
      ('Alt+X', 'Clear work area'),
    ];
    final editing = <(String, String)>[
      ('$modifier+Z / $modifier+Shift+Z', 'Undo / redo'),
      ('$modifier+S', 'Save locally'),
      ('$modifier+E', 'Export project'),
      ('$modifier+I', 'Import media'),
      ('$modifier+A', 'Select all clips'),
      ('$modifier+B', 'Split at playhead'),
      ('Delete', 'Delete selected clip'),
      ('M', 'Add chapter marker'),
      ('N', 'Toggle timeline snapping'),
      ('G', 'Show or hide framing guides'),
      ('F / Esc', 'Toggle fullscreen / dismiss'),
      ('Shift+/', 'Show this shortcut guide'),
    ];

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Keyboard shortcuts'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Editing',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                for (final shortcut in editing)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(shortcut.$2),
                    trailing: Text(
                      shortcut.$1,
                      style: const TextStyle(
                        color: kTextSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                const Text(
                  'Playback',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                for (final shortcut in transport)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(shortcut.$2),
                    trailing: Text(
                      shortcut.$1,
                      style: const TextStyle(
                        color: kTextSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildEditorToolbar(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 560;
    final phoneToolbar = width < 480;

    return AppBar(
      toolbarHeight: 62,
      leadingWidth: 48,
      // Without a back button (deep links, tests, desktop single-window
      // launches) the title would otherwise touch the screen edge.
      titleSpacing: ModalRoute.of(context)?.canPop == true ? 0 : 16,
      backgroundColor: kBackground,
      bottom: const PreferredSize(
        preferredSize: Size.fromHeight(1),
        child: Divider(height: 1),
      ),
      title: Row(
        children: [
          if (!phoneToolbar) ...[
            const CaptionCraftMark(size: 32, radius: 8),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.project.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: kTextPrimary,
                      fontSize: compact ? 15 : 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.25,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: _localSaveError != null
                              ? kError
                              : _isLeaving
                              ? kWarning
                              : _isSavingProject
                              ? kWarning
                              : _remoteSyncPending
                              ? kInfo
                              : kSuccess,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          _localSaveError != null
                              ? 'Save failed'
                              : _isLeaving
                              ? 'Saving before exit…'
                              : _isSavingProject
                              ? 'Saving…'
                              : _remoteSyncPending
                              ? 'Saved · backing up'
                              : _lastSavedAt == null
                              ? 'Autosave on'
                              : 'Saved',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: kTextSecondary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      actions: [
        if (isDesktopPlatform && !phoneToolbar)
          IconButton(
            key: const ValueKey('editor_keyboard_shortcuts_button'),
            tooltip: 'Keyboard shortcuts (?)',
            onPressed: _showKeyboardShortcuts,
            icon: const Icon(Icons.keyboard_alt_outlined),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Tooltip(
            message: 'Project aspect ratio',
            child: InkWell(
              key: const ValueKey('editor_aspect_ratio_button'),
              borderRadius: BorderRadius.circular(10),
              onTap: _openCanvasSettingsSheet,
              child: Container(
                height: 40,
                padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10),
                decoration: BoxDecoration(
                  color: kSurfaceElevated,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: kBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.aspect_ratio_rounded,
                      size: 17,
                      color: kTextSecondary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _selectedAspectRatioLabel,
                      style: const TextStyle(
                        color: kTextPrimary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 7),
        Padding(
          padding: EdgeInsets.fromLTRB(0, 11, compact ? 8 : 12, 11),
          child: FilledButton.icon(
            key: const ValueKey('editor_export_button'),
            onPressed: _showExportDialog,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.ios_share_rounded, size: 18),
            label: const Text('Export'),
          ),
        ),
      ],
    );
  }

  TimelineClip? _toolSelectedClip() {
    return _selectedClipFromState(ref.read(editorProvider));
  }
}
