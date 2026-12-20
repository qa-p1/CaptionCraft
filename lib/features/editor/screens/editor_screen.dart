// ignore_for_file: use_build_context_synchronously

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/desktop_window_close_service.dart';
import '../../../core/utils/editor_change_log_service.dart';
import '../../../core/utils/audio_meter_service.dart';
import '../../../core/utils/discover_media_import_service.dart';
import '../../../core/utils/ffmpeg_service.dart';
import '../../../core/utils/firebase_service.dart';
import '../../../core/utils/giphy_service.dart';
import '../../../core/utils/media_import_service.dart';
import '../../../core/utils/media_job.dart';
import '../services/media_pool_service.dart';
import '../widgets/source_media_dialog.dart';
import '../../../core/utils/mask_tracking_service.dart';
import '../../../core/utils/remote_audio_import_service.dart';
import '../../../core/utils/remote_media_import_service.dart';
import '../../../core/utils/subtitle_export_service.dart';
import '../../../core/utils/subtitle_quality_service.dart';
import '../../../core/utils/timeline_proxy_media_service.dart';
import '../../../shared/models/project_model.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/captioncraft_brand.dart';
import '../../../shared/widgets/snack_bar_helper.dart';
import '../../auth/providers/auth_provider.dart';
import '../../home/providers/transcription_pipeline.dart';
import '../../home/screens/processing_screen.dart';
import '../../../core/utils/groq_service.dart';
import '../../../core/utils/api_key_vault.dart';
import '../../settings/screens/api_settings_screen.dart';
import '../models/subtitle_entry.dart';
import '../models/word_timing.dart';
import '../models/subtitle_style_model.dart';
import '../models/keyframe_curve_presets.dart';
import '../models/clip_motion_presets.dart';
import '../widgets/clip_animation_controls.dart';
import '../widgets/motion_preset_gallery.dart';
import '../widgets/neutral_origin_slider.dart';
import '../models/timeline_models.dart';
import '../models/export_settings.dart';
import '../models/asset_pack_models.dart';
import '../models/element_library_asset.dart';
import '../models/discover_models.dart';
import '../models/editor_effect_models.dart';
import '../services/auto_reframe_planner.dart';
import '../models/sound_effect_library_asset.dart';
import '../providers/editor_provider.dart';
import '../providers/playback_provider.dart';
import '../providers/subtitle_provider.dart';
import '../services/editor_shortcuts.dart';
import '../services/timeline_editor_controller.dart';
import '../services/timeline_keyframe_editing.dart';
import 'creator_lab_screen.dart';
import 'export_video_screen.dart';
import '../widgets/export_dialog.dart';
import '../widgets/element_library_sheet.dart';
import '../widgets/effect_stack_editor_sheet.dart';
import '../widgets/discover_sheet.dart';
import '../widgets/subtitle_edit_modal.dart';
import '../widgets/subtitle_style_panel.dart';
import '../widgets/timeline_panel.dart';
import '../widgets/text_clip_editor_sheet.dart';
import '../widgets/video_preview_panel.dart';
import '../widgets/resizable_editor_sheet.dart';
import '../widgets/sfx_library_sheet.dart';
import '../widgets/voiceover_sheet.dart';
import '../widgets/remove_pauses_sheet.dart';
import '../widgets/translate_captions_sheet.dart';
import '../widgets/speed_ramp_sheet.dart';
import '../widgets/auto_reframe_sheet.dart';
import '../../../core/utils/linux_file_dialogs.dart';
import '../widgets/text_to_speech_sheet.dart';
import '../../../core/utils/text_to_speech_service.dart';
import '../services/timeline_speed_ramp.dart';
import '../../../core/utils/caption_translation_service.dart';
import '../services/timeline_range_removal.dart';
import '../../../core/utils/silence_detection_service.dart';
import '../services/transcript_editing.dart';
import '../widgets/transcript_editor_sheet.dart';
import '../../../core/utils/audio_sync_service.dart';
import '../services/timeline_audio_sync.dart';
import '../widgets/studio_tools_sheet.dart';
import '../widgets/sync_by_audio_sheet.dart';
import '../../../core/utils/beat_detection_service.dart';
import '../../../core/utils/scene_detection_service.dart';
import '../services/timeline_beat_scene_edits.dart';
import '../widgets/beat_detection_sheet.dart';
import '../widgets/scene_split_sheet.dart';
import '../services/layout_templates.dart';
import '../widgets/layout_templates_sheet.dart';
import '../widgets/framing_guides_overlay.dart';
import '../widgets/framing_guides_sheet.dart';
import '../services/clip_color_labels.dart';
import '../widgets/clip_color_label_sheet.dart';
import '../widgets/keyframe_graph_editor.dart';
import '../widgets/advanced_color_controls.dart';
import '../widgets/video_scopes_panel.dart';
import '../services/desktop_workspace_preferences.dart';
import '../widgets/desktop_inspector_panel.dart';
import '../widgets/desktop_media_panel.dart';
import '../widgets/desktop_workspace.dart';
import '../../../core/utils/platform_info.dart';

// The editor state is one class split by topic. Each file under
// editor_screen/ adds methods to _EditorScreenState through a private
// extension; fields, lifecycle overrides and build stay here. Extensions
// cannot call the protected setState, so they use _rebuild instead.
part 'editor_screen/timeline_helpers.dart';
part 'editor_screen/commands.dart';
part 'editor_screen/toolbar.dart';
part 'editor_screen/clip_tools.dart';
part 'editor_screen/project_commands.dart';
part 'editor_screen/persistence.dart';
part 'editor_screen/clip_editing.dart';
part 'editor_screen/clip_sheets.dart';
part 'editor_screen/color_and_reframe.dart';
part 'editor_screen/project_sheets.dart';
part 'editor_screen/media_pool.dart';
part 'editor_screen/sheet_widgets.dart';
part 'editor_screen/layout.dart';
part 'editor_screen/media_insertion.dart';
part 'editor_screen/media_libraries.dart';
part 'editor_screen/text_clips.dart';
part 'editor_screen/audio_tools.dart';
part 'editor_screen/dock.dart';
part 'editor_screen/dock_tools.dart';
part 'editor_screen/audio_controls.dart';
part 'editor_screen/animation.dart';
part 'editor_screen/dock_models.dart';
part 'editor_screen/giphy_picker_sheet.dart';
part 'editor_screen/studio_transcript_sync.dart';
part 'editor_screen/studio_beats_scenes.dart';
part 'editor_screen/studio_layouts_guides.dart';
part 'editor_screen/studio_hub.dart';

/// Main editor screen with 3-panel layout:
/// Video Preview (top-left), Style Panel (top-right), Timeline (bottom).
class EditorScreen extends ConsumerStatefulWidget {
  final Project project;
  final bool _persistenceEnabled;

  const EditorScreen({super.key, required this.project})
    : _persistenceEnabled = true;

  /// Avoids fake-clock file I/O in widget tests that only exercise layout and
  /// tools. Production navigation always uses the autosaving constructor.
  @visibleForTesting
  const EditorScreen.withoutPersistence({super.key, required this.project})
    : _persistenceEnabled = false;

  @override
  ConsumerState<EditorScreen> createState() => _EditorScreenState();
}

enum _CanvasAspectRatio { original, ratio16x9, ratio9x16, ratio1x1, ratio4x5 }

enum _OverlayAddOption { photos, videos, elements }

enum _TextAddOption { addText, subtitles }

enum _AudioAddOption { voiceover, speech, music, sfx, localTrack }

enum _LastVisualAction { cancel, replace }

class _EditorScreenState extends ConsumerState<EditorScreen>
    with WidgetsBindingObserver {
  static const double _editorDockContentHeight = 76;

  Timer? _saveDebounce;
  Timer? _remoteSaveDebounce;
  bool _isSavingProject = false;
  Project? _queuedProjectSnapshot;
  bool _queuedRemoteSync = false;
  String? _queuedUserUid;
  String _queuedChangeType = 'queued_editor_change';
  Future<void>? _activeProjectSave;
  DateTime? _lastSavedAt;
  Object? _localSaveError;
  bool _remoteSyncPending = false;
  bool _hasUnsavedLocalChanges = false;
  bool _isClosing = false;
  bool _isLeaving = false;
  Future<bool>? _activeExitPreparation;
  bool _allowPopAfterSave = false;
  bool _editorInitialized = false;
  bool _isInitializingEditor = true;
  Object? _editorInitializationError;
  String? _currentUserUid;
  late Project _projectSnapshot;
  String? _dockCategory;
  String? _dockSelectionId;
  _CanvasAspectRatio _canvasAspectRatio = _CanvasAspectRatio.original;
  final GlobalKey _previewKey = GlobalKey(debugLabel: 'editor-video-preview');
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  PersistentBottomSheetController? _textEditorSheetController;
  bool _isPreviewFullscreen = false;
  bool _isGeneratingSubtitles = false;
  String? _analyzingAudioClipId;
  TimelineClip? _clipAttributeClipboard;
  late final TimelineEditorController _timelineCommandController;
  bool _importingPool = false;
  String? _mediaImportStatus;

  /// Lets the part-file extensions rebuild the screen.
  void _rebuild(VoidCallback change) => setState(change);

  @override
  void initState() {
    super.initState();
    _projectSnapshot = widget.project;
    _currentUserUid = ref.read(currentUserProvider)?.uid;
    _canvasAspectRatio = _canvasAspectRatioFromPreset(
      widget.project.timeline.canvasSettings.aspectRatioPreset,
    );
    _timelineCommandController = TimelineEditorController(
      editor: ref.read(editorProvider.notifier),
      subtitles: ref.read(subtitleProvider.notifier),
      playheadPosition: () => ref.read(playbackProvider).position,
      onFeedback: (message) {
        if (mounted) SnackBarHelper.showInfo(context, message);
      },
      splitClipAtPlayhead: (clip, _) => _splitClipAtPlayhead(clip),
    );
    WidgetsBinding.instance.addObserver(this);
    if (widget._persistenceEnabled) {
      DesktopWindowCloseService.registerHandler(
        owner: this,
        handler: _prepareForDesktopWindowClose,
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initializeEditor();
    });
  }

  void _initializeEditor() {
    if (!mounted || _editorInitialized) return;

    try {
      final initialStyle = widget.project.editorGlobalStyle;
      final didNormalizeLegacyStyle =
          initialStyle.fontSize != widget.project.globalStyle.fontSize ||
          initialStyle.maxWidthFactor !=
              widget.project.globalStyle.maxWidthFactor;
      final didUpgradeProjectSchema =
          widget.project.projectSchemaVersion < Project.currentSchemaVersion;
      final initialTimeline = widget.project.timeline.mergeSubtitleEntries(
        subtitles: widget.project.subtitles,
        globalStyle: initialStyle,
      );

      // Playback state is shared within the editor provider scope. Reset it
      // before loading a project so a newly opened timeline cannot inherit the
      // previous project's playhead or pending keyboard transport request.
      ref.read(playbackProvider.notifier).reset();
      ref
          .read(subtitleProvider.notifier)
          .initializeFromProject(
            entries: widget.project.subtitles,
            globalStyle: initialStyle,
          );
      ref
          .read(editorProvider.notifier)
          .loadProject(
            videoPath: widget.project.videoPath,
            projectId: widget.project.id,
            projectName: widget.project.name,
            timeline: initialTimeline,
          );
      _projectSnapshot = widget.project.copyWith(
        projectSchemaVersion: Project.currentSchemaVersion,
        globalStyle: initialStyle,
        timeline: initialTimeline,
      );

      if (!mounted) return;
      setState(() {
        _editorInitialized = true;
        _isInitializingEditor = false;
        _editorInitializationError = null;
      });
      if (didUpgradeProjectSchema) {
        _scheduleProjectSave(
          changeType: didNormalizeLegacyStyle
              ? 'subtitle_style_migrated'
              : 'project_schema_migrated',
        );
      }
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('Editor initialization failed: $error\n$stackTrace');
      }
      if (!mounted) return;
      setState(() {
        _isInitializingEditor = false;
        _editorInitializationError = error;
      });
    }
  }

  @override
  void dispose() {
    // Riverpod invalidates ConsumerState.ref before State.dispose is invoked.
    // Provider listeners and PopScope keep this snapshot current while mounted,
    // so disposal must only use cached values.
    final finalSnapshot = _projectSnapshot;
    final userUid = _currentUserUid;
    _isClosing = true;
    _saveDebounce?.cancel();
    _remoteSaveDebounce?.cancel();
    DesktopWindowCloseService.unregisterHandler(this);
    WidgetsBinding.instance.removeObserver(this);
    if (_isPreviewFullscreen) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    if (widget._persistenceEnabled &&
        (!_allowPopAfterSave || _hasUnsavedLocalChanges)) {
      unawaited(
        _saveProjectState(
          project: finalSnapshot,
          userUid: userUid,
          syncRemote: false,
          changeType: 'editor_disposed',
        ),
      );
    }
    _timelineCommandController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget._persistenceEnabled &&
        (state == AppLifecycleState.inactive ||
            state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached)) {
      unawaited(
        _flushProjectSave(
          syncRemote: false,
          changeType: 'app_lifecycle_$state',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    _currentUserUid = ref.watch(currentUserProvider)?.uid;
    _timelineCommandController.bindNotifiers(
      ref.watch(editorProvider.notifier),
      ref.watch(subtitleProvider.notifier),
    );
    if (!_editorInitialized) {
      return _buildEditorStartup();
    }

    final editorState = ref.watch(editorProvider);
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;
    final isDesktop = isDesktopPlatform;
    final selectedClip = _selectedClipFromState(editorState);

    ref.listen(subtitleProvider, (prev, next) {
      final entriesChanged = prev?.entries != next.entries;
      final styleChanged = prev?.globalStyle != next.globalStyle;
      if (entriesChanged || styleChanged) {
        _scheduleProjectSave(
          changeType: entriesChanged ? 'subtitles_changed' : 'style_changed',
        );
      }
    });
    ref.listen(editorProvider.select((state) => state.timeline), (prev, next) {
      if (prev != null && prev != next) {
        _scheduleProjectSave(changeType: 'timeline_changed');
      }
    });
    ref.listen(
      editorProvider.select((state) => state.isTimelineGestureEditing),
      (prev, next) {
        if (prev == true && !next) {
          _scheduleProjectSave(changeType: 'timeline_gesture_committed');
        }
      },
    );

    return PopScope(
      canPop: _allowPopAfterSave && !_isPreviewFullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isPreviewFullscreen) {
          _setPreviewFullscreen(false);
          return;
        }
        if (!didPop) {
          unawaited(_requestEditorExit());
        }
      },
      child: AbsorbPointer(
        absorbing: _isLeaving,
        child: Focus(
          key: const ValueKey('editor_keyboard_shortcut_focus'),
          autofocus: isDesktop,
          onKeyEvent: _handleEditorKeyEvent,
          child: Scaffold(
            key: _scaffoldKey,
            backgroundColor: kBackground,
            // Text editing manages the keyboard inside its bottom sheet. Keeping
            // the canvas at its normal size prevents the video preview collapsing
            // to a thumbnail while the user types.
            resizeToAvoidBottomInset: false,
            appBar: _isPreviewFullscreen ? null : _buildEditorToolbar(context),
            body: _isPreviewFullscreen
                ? _buildFullscreenPreview()
                : isDesktop
                ? _buildDesktopWorkspace(context, selectedClip)
                : isLandscape
                ? _buildLandscape(context, selectedClip)
                : _buildPortrait(context, selectedClip),
          ),
        ),
      ),
    );
  }

  Widget _buildEditorStartup() {
    final error = _editorInitializationError;
    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kBackground,
        title: Text(
          widget.project.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: error == null
                ? const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 18),
                      Text(
                        'Opening editor…',
                        style: TextStyle(
                          color: kTextSecondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        color: kError,
                        size: 40,
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'This project could not be prepared for editing.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: kTextPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _editorStartupFailureMessage(error),
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: kTextSecondary),
                      ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: _isInitializingEditor
                            ? null
                            : () {
                                setState(() {
                                  _isInitializingEditor = true;
                                  _editorInitializationError = null;
                                });
                                _initializeEditor();
                              },
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Try again'),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  String _editorStartupFailureMessage(Object error) {
    if (error is FileSystemException) {
      return 'A project media file is missing or cannot be read. Check that '
          'the source drive is connected and the file is still available.';
    }
    if (error is FormatException) {
      return 'The saved project data is damaged or uses an unsupported format.';
    }
    return 'Close and reopen the project. If the problem continues, keep the '
        'project files and contact support.';
  }
}
