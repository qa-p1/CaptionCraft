import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as path;
import 'package:shimmer/shimmer.dart';
import 'package:uuid/uuid.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/ffmpeg_service.dart';
import '../../../core/utils/firebase_service.dart';
import '../../../core/utils/api_key_vault.dart';
import '../../../core/utils/app_preferences.dart';
import '../../../core/constants/app_mode_constants.dart';
import '../../settings/screens/api_settings_screen.dart';
import '../../../core/utils/media_import_service.dart';
import '../../../core/utils/project_creation_service.dart';
import '../../../shared/models/project_model.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/captioncraft_brand.dart';
import '../../../shared/widgets/snack_bar_helper.dart';
import '../../auth/providers/auth_provider.dart';
import '../../editor/models/timeline_models.dart';
import '../../editor/services/media_pool_service.dart';
import '../../editor/screens/editor_screen.dart';
import '../../profile/screens/profile_screen.dart';
import '../../../core/utils/platform_info.dart';

enum _ProjectSort { recent, name, duration }

enum _ProjectView { grid, list }

enum _ProjectAction {
  favorite,
  rename,
  duplicate,
  relink,
  openEditor,
  openExport,
  delete,
}

class HomeScreen extends ConsumerStatefulWidget {
  final List<Project>? initialProjects;
  final String? localOwnerUid;

  /// True when someone on a phone chose to skip sign-in. Windows builds run
  /// locally because no account service exists there, which is different.
  final bool isGuest;

  const HomeScreen({
    super.key,
    this.initialProjects,
    this.localOwnerUid,
    this.isGuest = false,
  });

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final TextEditingController _searchController = TextEditingController();

  List<Project> _projects = [];
  bool _isLoadingProjects = true;
  bool _isCreatingProject = false;
  bool _isOpeningEditor = false;
  String? _loadWarning;
  String _query = '';
  _ProjectSort _sort = _ProjectSort.recent;
  _ProjectView _view = _ProjectView.grid;
  int _loadRequestId = 0;
  final Set<String> _busyProjectIds = {};
  final ScrollController _scrollController = ScrollController();
  bool _showFloatingCreate = false;
  List<Project> _guestProjectsToAdopt = const [];
  bool _isAdoptingGuestProjects = false;

  bool get _isLocalDesktopMode =>
      widget.localOwnerUid != null && !widget.isGuest;
  bool get _isLocalMode => widget.localOwnerUid != null;

  String? get _activeOwnerUid =>
      ref.read(currentUserProvider)?.uid ?? widget.localOwnerUid;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final vault = ApiKeys.active;
      if (mounted && vault != null) {
        unawaited(showApiSetupPrompt(context, vault));
      }
    });
    _scrollController.addListener(_handleScroll);
    final initialProjects = widget.initialProjects;
    if (initialProjects != null) {
      _projects = [...initialProjects];
      _isLoadingProjects = false;
    } else {
      unawaited(_loadData());
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _handleScroll() {
    // The large create card is the primary action; the floating button only
    // appears once that card has scrolled away.
    final show = _scrollController.hasClients && _scrollController.offset > 190;
    if (show != _showFloatingCreate) setState(() => _showFloatingCreate = show);
  }

  List<Project> get _visibleProjects {
    final normalizedQuery = _query.trim().toLowerCase();
    final projects = _projects.where((project) {
      if (normalizedQuery.isEmpty) return true;
      return project.name.toLowerCase().contains(normalizedQuery);
    }).toList();

    projects.sort((a, b) {
      if (a.isFavorite != b.isFavorite) {
        return a.isFavorite ? -1 : 1;
      }
      return switch (_sort) {
        _ProjectSort.recent => b.lastModifiedAt.compareTo(a.lastModifiedAt),
        _ProjectSort.name => a.name.toLowerCase().compareTo(
          b.name.toLowerCase(),
        ),
        _ProjectSort.duration => b.durationMs.compareTo(a.durationMs),
      };
    });
    return projects;
  }

  Future<void> _loadData() async {
    final requestId = ++_loadRequestId;
    final shouldShowBlockingLoader = _projects.isEmpty;

    if (mounted && shouldShowBlockingLoader) {
      setState(() {
        _isLoadingProjects = true;
        _loadWarning = null;
      });
    }

    final user = ref.read(currentUserProvider);
    final ownerUid = user?.uid ?? widget.localOwnerUid;
    if (ownerUid == null) {
      if (mounted && requestId == _loadRequestId) {
        setState(() {
          _projects = [];
          _isLoadingProjects = false;
        });
      }
      return;
    }
    final localProjects = await _loadLocalProjects(requestId, ownerUid);
    if (user != null) {
      unawaited(_syncCloudProjects(user.uid, localProjects, requestId));
      unawaited(_findGuestProjects(requestId));
    }
  }

  /// Projects created on this phone before signing in stay under the local
  /// owner. Offer to move them into the account instead of hiding them.
  Future<void> _findGuestProjects(int requestId) async {
    if (isDesktopPlatform) return;
    try {
      final guestProjects = await ProjectLocalStorage.loadProjects(
        ownerUid: localDesktopOwnerUid,
      );
      if (!mounted || requestId != _loadRequestId) return;
      setState(() => _guestProjectsToAdopt = guestProjects);
    } catch (_) {
      // Discovery is best-effort; the account library is already shown.
    }
  }

  Future<void> _adoptGuestProjects() async {
    final uid = ref.read(currentUserProvider)?.uid;
    if (uid == null || _isAdoptingGuestProjects) return;
    setState(() => _isAdoptingGuestProjects = true);
    var moved = 0;
    try {
      for (final project in _guestProjectsToAdopt) {
        final result = await ProjectLocalStorage.transferOwnership(
          projectId: project.id,
          fromOwnerUid: localDesktopOwnerUid,
          toOwnerUid: uid,
        );
        if (result != null) {
          moved++;
          unawaited(_syncProjectToCloud(uid, result));
        }
      }
    } catch (error) {
      if (mounted) {
        SnackBarHelper.showError(context, 'Could not move projects: $error');
      }
    }
    if (!mounted) return;
    setState(() {
      _isAdoptingGuestProjects = false;
      _guestProjectsToAdopt = const [];
    });
    if (moved > 0) {
      SnackBarHelper.showSuccess(
        context,
        moved == 1
            ? '1 project added to your account.'
            : '$moved projects added to your account.',
      );
    }
    await _loadData();
  }

  Future<List<Project>> _loadLocalProjects(
    int requestId,
    String ownerUid,
  ) async {
    try {
      final localProjects = await ProjectLocalStorage.loadProjects(
        ownerUid: ownerUid,
        claimUnowned: true,
      );
      await _cacheVideoAvailability(localProjects);

      if (!mounted || requestId != _loadRequestId) return localProjects;
      setState(() {
        _projects = localProjects;
        _isLoadingProjects = false;
        _loadWarning = null;
      });
      return localProjects;
    } catch (_) {
      if (mounted && requestId == _loadRequestId) {
        setState(() {
          _projects = [];
          _isLoadingProjects = false;
          _loadWarning = 'Your local project library could not be loaded.';
        });
      }
      return [];
    }
  }

  Future<void> _syncCloudProjects(
    String uid,
    List<Project> localProjects,
    int requestId,
  ) async {
    try {
      final firestoreData = await FirebaseService.loadProjects(uid);
      final pendingDeletionIds =
          await ProjectLocalStorage.loadDeletedProjectIds(uid);
      final cloudProjects = firestoreData
          .map((data) => Project.fromFirestore(data, fallbackOwnerUid: uid))
          .where((project) => project.ownerUid == uid)
          .where((project) => !pendingDeletionIds.contains(project.id))
          .toList();
      await _cacheVideoAvailability(cloudProjects);

      for (final projectId in pendingDeletionIds) {
        try {
          await FirebaseService.deleteProject(
            uid,
            projectId,
          ).timeout(const Duration(seconds: 8));
          await ProjectLocalStorage.clearProjectDeletion(projectId);
        } catch (_) {
          // Keep the tombstone so an offline delete cannot be resurrected.
        }
      }

      if (!mounted || requestId != _loadRequestId) return;
      final currentLocalProjects = _projects
          .where((project) => project.ownerUid == uid)
          .toList();
      final mergedProjects = _mergeProjects(
        currentLocalProjects,
        cloudProjects,
      );
      setState(() {
        _projects = mergedProjects;
        _loadWarning = null;
      });
      unawaited(
        _reconcileProjectCopies(
          uid: uid,
          localProjects: currentLocalProjects,
          cloudProjects: cloudProjects,
          mergedProjects: mergedProjects,
        ),
      );
    } catch (_) {
      if (!mounted || requestId != _loadRequestId || localProjects.isNotEmpty) {
        return;
      }
      setState(() {
        _loadWarning = 'Cloud sync is offline. Local editing still works.';
      });
    }
  }

  Future<void> _cacheVideoAvailability(List<Project> projects) async {
    const batchSize = 24;
    final paths = projects.expand((project) => project.mediaPaths).toSet();
    final pathAvailability = <String, bool>{};
    final pathList = paths.toList(growable: false);
    for (var offset = 0; offset < pathList.length; offset += batchSize) {
      final end = math.min(offset + batchSize, pathList.length);
      await Future.wait(
        pathList.sublist(offset, end).map((mediaPath) async {
          pathAvailability[mediaPath] = await File(mediaPath).exists();
        }),
      );
    }
    final availability = projects
        .map(
          (project) => project.evaluateVideoAvailability(
            pathExists: (mediaPath) => pathAvailability[mediaPath] ?? false,
          ),
        )
        .toList(growable: false);
    for (var index = 0; index < projects.length; index++) {
      projects[index].cacheVideoAvailabilityDetails(availability[index]);
    }
  }

  List<Project> _mergeProjects(
    List<Project> localProjects,
    List<Project> cloudProjects,
  ) {
    final merged = <String, Project>{};
    for (final project in localProjects) {
      merged[project.id] = project;
    }
    for (final project in cloudProjects) {
      final existing = merged[project.id];
      merged[project.id] = existing == null
          ? project
          : Project.mergePersistedCopies(local: existing, remote: project);
    }
    return merged.values.toList()
      ..sort((a, b) => b.lastModifiedAt.compareTo(a.lastModifiedAt));
  }

  Future<void> _reconcileProjectCopies({
    required String uid,
    required List<Project> localProjects,
    required List<Project> cloudProjects,
    required List<Project> mergedProjects,
  }) async {
    final localById = {
      for (final project in localProjects) project.id: project,
    };
    final cloudById = {
      for (final project in cloudProjects) project.id: project,
    };

    for (final project in mergedProjects) {
      if (project.ownerUid != uid) continue;
      final local = localById[project.id];
      if (local == null ||
          project.lastModifiedAt.isAfter(local.lastModifiedAt) ||
          project.captionsModifiedAt.isAfter(local.captionsModifiedAt)) {
        try {
          await ProjectLocalStorage.saveProject(project);
        } catch (_) {
          // The in-memory cloud copy remains usable for this session.
        }
      }

      final cloud = cloudById[project.id];
      if (cloud == null ||
          project.lastModifiedAt.isAfter(cloud.lastModifiedAt) ||
          project.captionsModifiedAt.isAfter(cloud.captionsModifiedAt)) {
        try {
          await FirebaseService.saveProject(
            uid,
            project.id,
            project.toFirestore(),
          ).timeout(const Duration(seconds: 8));
        } catch (_) {
          // Offline-created edits will retry during the next library refresh.
        }
      }
    }
  }

  Future<void> _importMedia() async {
    if (_isCreatingProject) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowMultiple: true,
        allowedExtensions: const [
          'mp4',
          'mov',
          'm4v',
          'webm',
          'mkv',
          'png',
          'jpg',
          'jpeg',
          'webp',
          'gif',
        ],
      );
      if (result == null || result.files.isEmpty) return;

      final sources = result.files
          .where((file) => file.path != null)
          .map(
            (file) => ImportedMediaSource(
              filePath: file.path!,
              displayName: file.name,
            ),
          )
          .toList();
      if (sources.isNotEmpty && mounted) {
        _showImportSheet(sources: sources);
      }
    } catch (error) {
      if (mounted) {
        SnackBarHelper.showError(context, 'Could not import media: $error');
      }
    }
  }

  void _showImportSheet({required List<ImportedMediaSource> sources}) {
    final baseName = path.basenameWithoutExtension(sources.first.displayName);
    final defaultProjectName = sources.length == 1
        ? baseName
        : '$baseName montage';
    final projectNameController = TextEditingController(
      text: defaultProjectName,
    );

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) {
        return FractionallySizedBox(
          heightFactor: 0.72,
          child: AppSheetSurface(
            child: Column(
              children: [
                AppSheetHeader(
                  title: 'Start a new cut',
                  subtitle:
                      '${sources.length} source ${sources.length == 1 ? 'clip' : 'clips'} ready to arrange',
                  icon: Icons.movie_creation_outlined,
                  onClose: () => Navigator.pop(sheetContext),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      24,
                      18,
                      24,
                      MediaQuery.viewInsetsOf(sheetContext).bottom + 24,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('PROJECT NAME', style: AppTextStyles.label),
                        const SizedBox(height: 8),
                        TextField(
                          controller: projectNameController,
                          textInputAction: TextInputAction.done,
                          decoration: const InputDecoration(
                            hintText: 'Give this edit a name',
                            prefixIcon: Icon(Icons.edit_outlined, size: 19),
                          ),
                        ),
                        const SizedBox(height: 22),
                        Row(
                          children: [
                            Text('IMPORT ORDER', style: AppTextStyles.label),
                            const Spacer(),
                            Text(
                              'Clips are placed back-to-back',
                              style: AppTextStyles.bodySmall,
                            ),
                          ],
                        ),
                        const SizedBox(height: 9),
                        Container(
                          constraints: const BoxConstraints(maxHeight: 235),
                          decoration: BoxDecoration(
                            color: kSurfaceElevated,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: kBorder),
                          ),
                          child: ListView.separated(
                            shrinkWrap: true,
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            itemCount: sources.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1, indent: 54),
                            itemBuilder: (_, index) {
                              final source = sources[index];
                              return ListTile(
                                dense: true,
                                leading: Container(
                                  width: 30,
                                  height: 30,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: kSurfaceHigh,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${index + 1}'.padLeft(2, '0'),
                                    style: TextStyle(
                                      fontFamily: 'Space Mono',
                                      color: kAccentSecondary,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  source.displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: kTextPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 16),
                        const _InfoCallout(
                          icon: Icons.closed_caption_outlined,
                          text:
                              'Subtitle generation stays optional and can be run per clip inside the editor.',
                        ),
                        const SizedBox(height: 24),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => Navigator.pop(sheetContext),
                                child: const Text('Cancel'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: FilledButton.icon(
                                onPressed: () {
                                  final name = projectNameController.text
                                      .trim();
                                  Navigator.pop(sheetContext);
                                  unawaited(
                                    _createEditorProject(
                                      sources,
                                      projectName: name.isEmpty
                                          ? defaultProjectName
                                          : name,
                                    ),
                                  );
                                },
                                icon: const Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 19,
                                ),
                                label: const Text('Build timeline'),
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
          ),
        );
      },
    ).whenComplete(projectNameController.dispose);
  }

  Future<void> _createEditorProject(
    List<ImportedMediaSource> sources, {
    String? projectName,
  }) async {
    if (_isCreatingProject) return;
    setState(() => _isCreatingProject = true);
    final user = ref.read(currentUserProvider);
    final ownerUid = user?.uid ?? widget.localOwnerUid;
    final importedCopies = <String>[];
    var projectCommitted = false;
    try {
      SnackBarHelper.showInfo(context, 'Securing media and building timeline…');
      final durableSources = <ImportedMediaSource>[];
      for (final source in sources) {
        final durablePath = await MediaImportService.persistFile(
          source.filePath,
          originalFileName: source.displayName,
        );
        if (!path.equals(
          path.normalize(durablePath),
          path.normalize(source.filePath),
        )) {
          importedCopies.add(durablePath);
        }
        durableSources.add(
          ImportedMediaSource(
            filePath: durablePath,
            displayName: source.displayName,
          ),
        );
      }
      final result = await ProjectCreationService.createProjectFromMedia(
        sources: durableSources,
        ownerUid:
            ownerUid ??
            (throw StateError('Sign in before creating a project.')),
        projectName: projectName,
        generateThumbnail: false,
      );
      await ProjectLocalStorage.saveProject(result);
      projectCommitted = true;
      if (user != null) {
        unawaited(_syncProjectToCloud(user.uid, result));
      }
      if (!mounted) return;
      result.cacheVideoAvailability(true);
      setState(() => _projects = [result, ..._projects]);
      await _openEditor(result);
    } catch (error) {
      if (!projectCommitted) {
        await Future.wait(
          importedCopies.map((copyPath) async {
            try {
              final copy = File(copyPath);
              if (await copy.exists()) await copy.delete();
            } on FileSystemException {
              // Keep the original creation error; cleanup is best-effort.
            }
          }),
        );
      }
      if (mounted) {
        SnackBarHelper.showError(context, 'Project creation failed: $error');
      }
    } finally {
      if (mounted) {
        setState(() => _isCreatingProject = false);
      }
    }
  }

  Future<void> _syncProjectToCloud(String uid, Project project) async {
    if (project.ownerUid != uid) return;
    try {
      await FirebaseService.saveProject(
        uid,
        project.id,
        project.toFirestore(),
      ).timeout(const Duration(seconds: 8));
    } catch (_) {
      // The local project remains authoritative and library refresh retries.
    }
  }

  Future<void> _openEditor(Project project) async {
    if (_isOpeningEditor) return;
    _isOpeningEditor = true;
    try {
      var projectToOpen = project;
      // No individual "primary" clip owns the project. Let partially missing
      // timelines open when any visual is still usable; unavailable clips can
      // then be replaced in context without blocking the whole edit.
      if (!project.videoAvailability.anySourceAvailable) {
        final relinked = await _pickAndRelinkProject(project);
        if (relinked == null || !mounted) {
          if (mounted) {
            SnackBarHelper.showInfo(
              context,
              'Relink the missing visual to open this project.',
            );
          }
          return;
        }
        projectToOpen = relinked;
      }
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => EditorScreen(project: projectToOpen)),
      );
      if (mounted && _activeOwnerUid != null) {
        await _loadData();
      }
    } catch (error) {
      if (mounted) {
        SnackBarHelper.showError(context, 'Could not open editor: $error');
      }
    } finally {
      _isOpeningEditor = false;
    }
  }

  Future<void> _persistProject(Project project) async {
    final user = ref.read(currentUserProvider);
    final ownerUid = user?.uid ?? widget.localOwnerUid;
    if (ownerUid == null) {
      throw StateError('Sign in before saving a project.');
    }
    if (project.ownerUid != null && project.ownerUid != ownerUid) {
      throw StateError('This project belongs to another account.');
    }
    final ownedProject = project.ownerUid == null
        ? project.copyWith(ownerUid: ownerUid)
        : project;
    await ProjectLocalStorage.saveProject(ownedProject);
    if (user != null) {
      try {
        await FirebaseService.saveProject(
          user.uid,
          ownedProject.id,
          ownedProject.toFirestore(),
        );
      } catch (_) {
        // Local changes remain available and will win on the next sync.
      }
    }
    if (!mounted) return;
    setState(() {
      final index = _projects.indexWhere((item) => item.id == ownedProject.id);
      if (index == -1) {
        _projects = [ownedProject, ..._projects];
      } else {
        final updated = [..._projects];
        updated[index] = ownedProject;
        _projects = updated;
      }
    });
  }

  Future<void> _toggleFavorite(Project project) async {
    final updated = project.copyWith(
      isFavorite: !project.isFavorite,
      lastModifiedAt: DateTime.now(),
    );
    await _persistProject(updated);
  }

  Future<void> _renameProject(Project project) async {
    final controller = TextEditingController(text: project.name);
    final nextName = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename project'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Project name'),
          onSubmitted: (value) {
            if (value.trim().isNotEmpty) {
              Navigator.pop(dialogContext, value.trim());
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final value = controller.text.trim();
              if (value.isNotEmpty) Navigator.pop(dialogContext, value);
            },
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (nextName == null || nextName == project.name) return;
    await _persistProject(
      project.copyWith(name: nextName, lastModifiedAt: DateTime.now()),
    );
  }

  Future<void> _duplicateProject(Project project) async {
    final now = DateTime.now();
    final duplicate = Project(
      id: const Uuid().v4(),
      ownerUid: project.ownerUid,
      projectSchemaVersion: project.projectSchemaVersion,
      name: '${project.name} copy',
      videoPath: project.videoPath,
      thumbnailBase64: project.thumbnailBase64,
      durationMs: project.durationMs,
      subtitles: project.subtitles,
      timeline: EditorTimeline.fromJson(project.timeline.toJson()),
      globalStyle: project.globalStyle,
      isFavorite: false,
      // An export belongs to the original project. Reusing its path would
      // make a fresh duplicate appear to have a completed export and could
      // open or overwrite output from the other project.
      lastExportPath: null,
      createdAt: now,
      lastModifiedAt: now,
    );
    duplicate.cacheVideoAvailabilityDetails(project.videoAvailability);
    await _persistProject(duplicate);
    if (mounted) {
      SnackBarHelper.showInfo(context, 'Project duplicated');
    }
  }

  Future<void> _relinkProject(Project project) async {
    await _pickAndRelinkProject(project);
  }

  Future<Project?> _pickAndRelinkProject(Project project) async {
    final mainVisuals = project.timeline.visualMediaClips.where((clip) {
      final track = project.timeline.tracks
          .where((candidate) => candidate.id == clip.trackId)
          .firstOrNull;
      return track?.section == TimelineTrackSection.baseVideo;
    }).toList()..sort((a, b) => a.startTime.compareTo(b.startTime));
    final allVisuals = project.timeline.visualMediaClips.toList()
      ..sort((a, b) => a.startTime.compareTo(b.startTime));
    final orderedVisuals = <TimelineClip>[
      ...mainVisuals,
      ...allVisuals.where(
        (clip) => !mainVisuals.any((candidate) => candidate.id == clip.id),
      ),
    ];
    bool clipIsAvailable(TimelineClip clip) {
      final asset = project.timeline.assetForClip(clip);
      if (asset?.isNetworkBacked == true) return true;
      final sourcePath = asset?.sourcePath;
      if (sourcePath?.trim().isNotEmpty == true) {
        return File(sourcePath!).existsSync();
      }
      return clip.type == TimelineTrackType.video &&
          project.videoPath.trim().isNotEmpty &&
          File(project.videoPath).existsSync();
    }

    final targetClip =
        orderedVisuals.where((clip) => !clipIsAvailable(clip)).firstOrNull ??
        orderedVisuals.firstOrNull;
    final targetAsset = targetClip == null
        ? null
        : project.timeline.assetForClip(targetClip);
    final picked = await FilePicker.platform.pickFiles(
      type: targetClip == null
          ? FileType.custom
          : targetClip.type == TimelineTrackType.video
          ? FileType.video
          : FileType.image,
      allowedExtensions: targetClip == null
          ? const [
              'png',
              'jpg',
              'jpeg',
              'webp',
              'gif',
              'mp4',
              'mov',
              'm4v',
              'webm',
              'mkv',
            ]
          : null,
    );
    // Some picker implementations return an empty list when the dialog is
    // cancelled. Treat that as a normal cancellation instead of throwing from
    // Iterable.single before the relink error boundary is entered.
    final pickedFile = picked?.files.firstOrNull;
    final selectedPath = pickedFile?.path;
    if (selectedPath == null) return null;

    try {
      final nextPath = await MediaImportService.persistFile(
        selectedPath,
        originalFileName: pickedFile!.name,
      );
      final extension = path.extension(nextPath).toLowerCase();
      final replacementClipType = switch (extension) {
        '.mp4' ||
        '.mov' ||
        '.m4v' ||
        '.webm' ||
        '.mkv' => TimelineTrackType.video,
        '.gif' => TimelineTrackType.gif,
        '.png' || '.jpg' || '.jpeg' || '.webp' => TimelineTrackType.image,
        _ => throw StateError('That visual format is not supported.'),
      };
      // Existing assets must be validated before relinking so the media-pool
      // checks can keep their dimensions, source windows, shared references,
      // and lock protections intact. New legacy clips only need a probe when
      // their duration is required to place them on the timeline.
      final shouldProbe =
          targetAsset != null ||
          replacementClipType == TimelineTrackType.video ||
          replacementClipType == TimelineTrackType.gif;
      final info = shouldProbe
          ? await FFmpegService.getMediaInfo(nextPath)
          : <String, dynamic>{};
      final replacementDurationMs = (info['durationMs'] as num?)?.toInt() ?? 0;
      if (replacementClipType == TimelineTrackType.video &&
          replacementDurationMs <= 0) {
        throw StateError('Could not read the selected video duration.');
      }
      final replacementAssetType = switch (replacementClipType) {
        TimelineTrackType.video => EditorAssetType.video,
        TimelineTrackType.gif => EditorAssetType.gif,
        TimelineTrackType.sticker => EditorAssetType.sticker,
        _ => EditorAssetType.image,
      };
      final replacementAsset = EditorAssetReference(
        type: replacementAssetType,
        label: path.basename(nextPath),
        sourcePath: nextPath,
        metadata: {
          ...?targetAsset?.metadata,
          ...info,
          if (replacementDurationMs > 0) 'durationMs': replacementDurationMs,
        },
      );
      if (targetAsset != null && targetAsset.type != replacementAssetType) {
        throw StateError(
          'Choose a replacement with the same media type to preserve this edit.',
        );
      }

      var nextTimeline = project.timeline;
      if (targetClip != null) {
        if (targetAsset != null) {
          // A project can use one asset in many clips, and older projects can
          // contain separate asset records for the same source path. Relink
          // the shared source atomically so no stale reference is left behind
          // and let the editor service validate locks, source bounds, and
          // companion audio before changing anything.
          nextTimeline = MediaPoolService.relink(
            timeline: nextTimeline,
            assetId: targetAsset.id,
            sourcePath: nextPath,
            mediaInfo: info,
          );
        } else {
          final nextTracks = nextTimeline.tracks.map((track) {
            return track.copyWith(
              clips: track.clips.map((clip) {
                if (clip.id != targetClip.id) return clip;
                return clip.copyWith(
                  type: replacementClipType,
                  label: replacementAsset.label,
                  assetId: replacementAsset.id,
                  sourceStartTime: Duration.zero,
                  sourceDuration: replacementDurationMs > 0
                      ? Duration(milliseconds: replacementDurationMs)
                      : clip.sourceDuration,
                );
              }).toList(),
            );
          }).toList();
          nextTimeline = nextTimeline.copyWith(
            tracks: nextTracks,
            assets: [...nextTimeline.assets, replacementAsset],
          );
        }
      } else {
        final clipDuration = replacementDurationMs > 0
            ? Duration(milliseconds: replacementDurationMs)
            : const Duration(seconds: 4);
        const section = TimelineTrackSection.baseVideo;
        final candidateTracks = nextTimeline.tracks.where(
          (track) =>
              track.section == section &&
              track.acceptsClipType(replacementClipType),
        );
        TimelineTrack? targetTrack;
        TimelineClip? newClip;
        for (final candidate in candidateTracks) {
          final probe = TimelineClip(
            trackId: candidate.id,
            type: replacementClipType,
            label: replacementAsset.label,
            assetId: replacementAsset.id,
            startTime: Duration.zero,
            endTime: clipDuration,
            sourceDuration: clipDuration,
          );
          if (candidate.canPlaceClip(probe)) {
            targetTrack = candidate;
            newClip = probe;
            break;
          }
        }
        targetTrack ??= TimelineTrack(
          name: 'Base layer',
          type: TimelineTrackType.video,
          section: section,
        );
        newClip ??= TimelineClip(
          trackId: targetTrack.id,
          type: replacementClipType,
          label: replacementAsset.label,
          assetId: replacementAsset.id,
          startTime: Duration.zero,
          endTime: clipDuration,
          sourceDuration: clipDuration,
        );
        final trackExists = nextTimeline.tracks.any(
          (track) => track.id == targetTrack!.id,
        );
        nextTimeline = trackExists
            ? nextTimeline.copyWith(
                assets: [...nextTimeline.assets, replacementAsset],
                tracks: nextTimeline.tracks.map((track) {
                  return track.id == targetTrack!.id
                      ? track.copyWith(clips: [...track.clips, newClip!])
                      : track;
                }).toList(),
              )
            : nextTimeline
                  .copyWith(assets: [...nextTimeline.assets, replacementAsset])
                  .insertTrackUsingEditorRules(
                    targetTrack.copyWith(clips: [newClip]),
                  );
      }

      final updated = project.copyWith(
        videoPath:
            targetClip == null ||
                targetClip.trackId ==
                    nextTimeline.tracks
                        .where(
                          (track) =>
                              track.section == TimelineTrackSection.baseVideo,
                        )
                        .firstOrNull
                        ?.id
            ? nextPath
            : project.videoPath,
        durationMs: math.max(
          project.durationMs,
          nextTimeline.duration.inMilliseconds,
        ),
        timeline: nextTimeline,
        lastModifiedAt: DateTime.now(),
      );
      await _cacheVideoAvailability([updated]);
      if (!updated.videoAvailability.anySourceAvailable) {
        throw StateError('The selected file could not repair this project.');
      }
      await _persistProject(updated);
      if (mounted) {
        SnackBarHelper.showInfo(context, 'Media relinked successfully');
      }
      return updated;
    } catch (error) {
      if (mounted) {
        SnackBarHelper.showError(context, 'Could not relink media: $error');
      }
      return null;
    }
  }

  Future<void> _openLastExport(Project project) async {
    final exportPath = project.lastExportPath;
    if (exportPath == null || !await File(exportPath).exists()) {
      if (mounted) {
        SnackBarHelper.showError(context, 'The last export is no longer here.');
      }
      return;
    }
    final result = await OpenFilex.open(exportPath);
    if (result.type != ResultType.done && mounted) {
      SnackBarHelper.showError(context, result.message);
    }
  }

  Future<void> _confirmDelete(Project project) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete project?'),
        content: Text(
          _isLocalDesktopMode
              ? '“${project.name}” will be removed from this PC. Imported media and exported files are not deleted.'
              : '“${project.name}” will be removed from this device and your synced project library. Imported media and exported files are not deleted.',
          style: const TextStyle(color: kTextSecondary, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep project'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kError),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final user = ref.read(currentUserProvider);
    await ProjectLocalStorage.deleteProject(
      project.id,
      ownerUid: user?.uid ?? widget.localOwnerUid,
    );
    if (user != null) {
      try {
        await FirebaseService.deleteProject(user.uid, project.id);
        await ProjectLocalStorage.clearProjectDeletion(project.id);
      } catch (_) {
        // A local tombstone will retry the remote delete on the next sync.
      }
    }
    if (!mounted) return;
    setState(
      () => _projects = _projects
          .where((candidate) => candidate.id != project.id)
          .toList(),
    );
    SnackBarHelper.showInfo(context, 'Project deleted');
  }

  Future<void> _handleProjectAction(
    Project project,
    _ProjectAction action,
  ) async {
    if (_busyProjectIds.contains(project.id)) return;
    if (mounted) setState(() => _busyProjectIds.add(project.id));
    try {
      await switch (action) {
        _ProjectAction.favorite => _toggleFavorite(project),
        _ProjectAction.rename => _renameProject(project),
        _ProjectAction.duplicate => _duplicateProject(project),
        _ProjectAction.relink => _relinkProject(project),
        _ProjectAction.openEditor => _openEditor(project),
        _ProjectAction.openExport => _openLastExport(project),
        _ProjectAction.delete => _confirmDelete(project),
      };
    } catch (error) {
      if (mounted) {
        SnackBarHelper.showError(
          context,
          'Project action failed: ${error.toString().replaceFirst('Exception: ', '')}',
        );
      }
    } finally {
      if (mounted) setState(() => _busyProjectIds.remove(project.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);

    return Scaffold(
      backgroundColor: kBackground,
      body: DecoratedBox(
        // One quiet light source above the studio; painted once.
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(-0.6, -1.25),
            radius: 1.25,
            colors: [Color(0xFF171D47), kBackground],
            stops: [0, 1],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final horizontalPadding = constraints.maxWidth >= 900
                  ? 32.0
                  : 16.0;
              final projects = _visibleProjects;
              return RefreshIndicator(
                onRefresh: _loadData,
                color: kAccent,
                backgroundColor: kSurfaceHigh,
                edgeOffset: 76,
                child: CustomScrollView(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  slivers: [
                    SliverToBoxAdapter(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1320),
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              horizontalPadding,
                              12,
                              horizontalPadding,
                              0,
                            ),
                            child: Column(
                              children: [
                                _buildTopBar(user),
                                if (_isCreatingProject) ...[
                                  const SizedBox(height: 12),
                                  const _NoticeBanner(
                                    icon: Icons.video_settings_rounded,
                                    color: kAccentSecondary,
                                    message:
                                        'Securing imported media and building the timeline…',
                                    action: SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: kAccentSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 18),
                                _buildCreateSection(constraints.maxWidth),
                                if (_guestProjectsToAdopt.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  _buildAdoptBanner(),
                                ],
                                if (_loadWarning != null) ...[
                                  const SizedBox(height: 12),
                                  _buildLoadWarning(),
                                ],
                                const SizedBox(height: 26),
                                _buildLibraryHeader(),
                                const SizedBox(height: 13),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (_isLoadingProjects)
                      _buildLoadingSliver(
                        constraints.maxWidth,
                        horizontalPadding,
                      )
                    else if (_projects.isEmpty)
                      SliverToBoxAdapter(child: _buildEmptyState())
                    else if (projects.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: _buildNoResults(),
                      )
                    else
                      _buildProjectsSliver(
                        projects,
                        constraints.maxWidth,
                        horizontalPadding,
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: 110)),
                  ],
                ),
              );
            },
          ),
        ),
      ),
      floatingActionButton: AnimatedScale(
        scale: _showFloatingCreate ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutBack,
        child: FloatingActionButton(
          key: const ValueKey('home_floating_new_project'),
          tooltip: 'New project',
          onPressed: _isCreatingProject || !_showFloatingCreate
              ? null
              : _importMedia,
          backgroundColor: kAccent,
          foregroundColor: kOnAccent,
          child: const Icon(Icons.add_rounded, size: 28),
        ),
      ),
    );
  }

  Widget _buildTopBar(dynamic user) {
    final displayName = (user?.displayName as String?)?.trim();
    final resolvedName = _isLocalMode
        ? 'Local creator'
        : displayName?.isNotEmpty == true
        ? displayName!
        : 'Creator';
    final modeLabel = _isLocalDesktopMode
        ? (Platform.isWindows
              ? 'WINDOWS · LOCAL ONLY'
              : Platform.isLinux
              ? 'LINUX · LOCAL ONLY'
              : Platform.isAndroid || Platform.isIOS
              ? 'OFFLINE · THIS DEVICE'
              : 'DESKTOP · LOCAL ONLY')
        : widget.isGuest
        ? 'ON THIS DEVICE'
        : 'SIGNED IN';
    return Row(
      children: [
        // On a narrow phone at a large text size the wordmark shrinks to fit
        // beside the buttons instead of pushing them off screen.
        const Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: CaptionCraftLockup(),
            ),
          ),
        ),
        if (MediaQuery.sizeOf(context).width >= 650)
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  resolvedName,
                  style: const TextStyle(
                    color: kTextPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                Text(modeLabel, style: AppTextStyles.label),
              ],
            ),
          ),
        IconButton(
          key: const ValueKey('home_settings_button'),
          tooltip: 'Connected services',
          onPressed: _openServices,
          icon: const Icon(Icons.tune_rounded, color: kTextSecondary),
        ),
        const SizedBox(width: 4),
        Tooltip(
          message: _isLocalDesktopMode
              ? 'About local desktop mode'
              : widget.isGuest
              ? 'Account options'
              : 'Profile and account',
          child: InkWell(
            onTap: _isLocalDesktopMode
                ? _showLocalDesktopModeInfo
                : widget.isGuest
                ? _showGuestAccountSheet
                : () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ProfileScreen()),
                  ),
            customBorder: const CircleBorder(),
            child: Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: kSurfaceElevated,
                shape: BoxShape.circle,
                border: Border.all(color: kBorder),
              ),
              child: widget.isGuest
                  ? const Icon(
                      Icons.person_outline_rounded,
                      color: kTextSecondary,
                      size: 20,
                    )
                  : Text(
                      resolvedName[0].toUpperCase(),
                      style: const TextStyle(
                        color: kAccentSecondary,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openServices() async {
    final vault = ApiKeys.active;
    if (vault == null) {
      SnackBarHelper.showInfo(
        context,
        'Services are still loading. Try again.',
      );
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ApiSettingsScreen(vault: vault)),
    );
  }

  void _showGuestAccountSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: kSurface,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'You are editing without an account',
                style: TextStyle(
                  color: kTextPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Projects and API keys stay on this device only. Sign in to '
                'back them up; you can bring the projects you made here into '
                'your account.',
                style: TextStyle(
                  color: kTextSecondary,
                  fontSize: 13.5,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const ValueKey('guest_sheet_sign_in'),
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    unawaited(ref.read(guestModeProvider.notifier).set(false));
                  },
                  icon: const Icon(Icons.login_rounded, size: 18),
                  label: const Text('Sign in or create account'),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    unawaited(_openServices());
                  },
                  icon: const Icon(Icons.key_rounded, size: 18),
                  label: const Text('Connected services'),
                ),
              ),
              const SizedBox(height: 4),
              Center(
                child: TextButton(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    showLicensePage(
                      context: context,
                      applicationName: 'CaptionCraft',
                    );
                  },
                  child: const Text('Open-source licenses'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAdoptBanner() {
    final count = _guestProjectsToAdopt.length;
    return _NoticeBanner(
      icon: Icons.drive_file_move_outline,
      color: kInfo,
      message: count == 1
          ? '1 project was made on this device before you signed in.'
          : '$count projects were made on this device before you signed in.',
      action: TextButton(
        key: const ValueKey('home_adopt_guest_projects'),
        onPressed: _isAdoptingGuestProjects ? null : _adoptGuestProjects,
        child: Text(_isAdoptingGuestProjects ? 'Moving…' : 'Add to account'),
      ),
    );
  }

  void _showLocalDesktopModeInfo() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Local desktop mode'),
        content: const Text(
          'Projects and autosaves stay on this PC. Add your own API keys in '
          'Settings to enable automatic captions and stock media. Cloud '
          'account sync is unavailable in local desktop mode.',
          style: TextStyle(color: kTextSecondary, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              showLicensePage(
                context: context,
                applicationName: 'CaptionCraft',
              );
            },
            child: const Text('Licenses'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  Widget _buildCreateSection(double width) {
    final latest = Project.mostRecentlyModified(_projects);
    final newProject = _NewProjectCard(
      busy: _isCreatingProject,
      onTap: _isCreatingProject ? null : _importMedia,
    );
    if (latest == null) return newProject;
    final resume = _ContinueCard(
      project: latest,
      subtitle: latest.isVideoAvailable
          ? 'Edited ${_relativeDate(latest.lastModifiedAt)}  ·  '
                '${_formatDuration(latest.durationMs)}'
          : 'Media offline — open to relink',
      offline: !latest.isVideoAvailable,
      onTap: _busyProjectIds.contains(latest.id)
          ? null
          : () => _openEditor(latest),
    );
    if (width >= 760) {
      return _EntranceReveal(
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: newProject),
              const SizedBox(width: 14),
              Expanded(child: resume),
            ],
          ),
        ),
      );
    }
    return _EntranceReveal(
      child: Column(children: [newProject, const SizedBox(height: 12), resume]),
    );
  }

  Widget _buildLibraryHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Projects',
                    style: TextStyle(
                      fontFamily: kDisplayFontFamily,
                      color: kTextPrimary,
                      fontSize: 22,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                    ),
                  ),
                  Text(
                    _query.trim().isEmpty
                        ? _countLabel(_projects.length, 'project')
                        : '${_visibleProjects.length} of '
                              '${_countLabel(_projects.length, 'project')}',
                    style: AppTextStyles.bodySmall,
                  ),
                ],
              ),
            ),
            if (MediaQuery.sizeOf(context).width >= 560) _buildViewToggle(),
          ],
        ),
        const SizedBox(height: 13),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _query = value),
                decoration: InputDecoration(
                  hintText: 'Search projects',
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            PopupMenuButton<_ProjectSort>(
              tooltip: 'Sort projects',
              initialValue: _sort,
              onSelected: (value) => setState(() => _sort = value),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: _ProjectSort.recent,
                  child: Text('Recently edited'),
                ),
                PopupMenuItem(
                  value: _ProjectSort.name,
                  child: Text('Project name'),
                ),
                PopupMenuItem(
                  value: _ProjectSort.duration,
                  child: Text('Longest first'),
                ),
              ],
              child: Container(
                height: 49,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: kSurfaceElevated,
                  borderRadius: BorderRadius.circular(kRadiusMedium),
                  border: Border.all(color: kBorder),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.swap_vert_rounded,
                      color: kTextSecondary,
                      size: 20,
                    ),
                    if (MediaQuery.sizeOf(context).width >= 700) ...[
                      const SizedBox(width: 7),
                      Text(
                        switch (_sort) {
                          _ProjectSort.recent => 'Recent',
                          _ProjectSort.name => 'Name',
                          _ProjectSort.duration => 'Duration',
                        },
                        style: const TextStyle(
                          color: kTextPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (MediaQuery.sizeOf(context).width < 560) ...[
              const SizedBox(width: 8),
              _buildViewToggle(),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildViewToggle() {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: kSurfaceSunken,
        borderRadius: BorderRadius.circular(kRadiusMedium),
        border: Border.all(color: kBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ViewButton(
            icon: Icons.grid_view_rounded,
            selected: _view == _ProjectView.grid,
            tooltip: 'Grid view',
            onTap: () => setState(() => _view = _ProjectView.grid),
          ),
          _ViewButton(
            icon: Icons.view_agenda_outlined,
            selected: _view == _ProjectView.list,
            tooltip: 'List view',
            onTap: () => setState(() => _view = _ProjectView.list),
          ),
        ],
      ),
    );
  }

  SliverPadding _buildProjectsSliver(
    List<Project> projects,
    double width,
    double horizontalPadding,
  ) {
    final contentWidth = math.min(1320.0, width) - (horizontalPadding * 2);
    final columns = _view == _ProjectView.list
        ? (contentWidth >= 900 ? 2 : 1)
        : _gridColumnsFor(contentWidth);
    const spacing = 12.0;
    final columnWidth = (contentWidth - spacing * (columns - 1)) / columns;
    // Thumbnails keep a true 16:9 frame at every width; the caption block is
    // a fixed height so names never collide with metadata.
    final extent = _view == _ProjectView.list
        ? 92.0
        : columnWidth * 9 / 16 + _gridInfoHeight;

    return SliverPadding(
      padding: EdgeInsets.fromLTRB(horizontalPadding, 0, horizontalPadding, 0),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final sideInset = math.max(
            0.0,
            (constraints.crossAxisExtent - math.min(1320.0, width)) / 2,
          );
          return SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: sideInset),
            sliver: SliverGrid(
              delegate: SliverChildBuilderDelegate(
                (context, index) => _buildProjectCard(
                  projects[index],
                  isList: _view == _ProjectView.list,
                ),
                childCount: projects.length,
              ),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: spacing,
                crossAxisSpacing: spacing,
                mainAxisExtent: extent,
              ),
            ),
          );
        },
      ),
    );
  }

  static const double _gridInfoHeight = 66;

  static int _gridColumnsFor(double contentWidth) => contentWidth >= 1120
      ? 5
      : contentWidth >= 880
      ? 4
      : contentWidth >= 600
      ? 3
      : 2;

  static String _countLabel(int count, String noun) =>
      '$count $noun${count == 1 ? '' : 's'}';

  SliverPadding _buildLoadingSliver(double width, double horizontalPadding) {
    final columns = _gridColumnsFor(width - horizontalPadding * 2);
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          mainAxisExtent: 170,
        ),
        delegate: SliverChildBuilderDelegate(
          (_, _) => Shimmer.fromColors(
            baseColor: kSurface,
            highlightColor: kSurfaceHigh,
            child: Container(
              decoration: BoxDecoration(
                color: kSurface,
                borderRadius: BorderRadius.circular(kRadiusLarge - 2),
                border: Border.all(color: kBorder),
              ),
            ),
          ),
          childCount: math.max(columns * 2, 4),
        ),
      ),
    );
  }

  Widget _buildProjectCard(Project project, {required bool isList}) {
    final isVideoMissing = !project.isVideoAvailable;
    final needsPrimaryRelink =
        !project.videoAvailability.primarySourceAvailable;
    final isBusy = _busyProjectIds.contains(project.id);
    final thumbnailBytes = project.thumbnailBytes;
    final hasExport = project.lastExportPath != null;
    final captionCount = project.subtitles.length;

    final thumbnail = Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: kSurfaceElevated,
          child: thumbnailBytes != null
              ? Image.memory(
                  thumbnailBytes,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                )
              : const _ThumbnailPlaceholder(),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Color(0x99050712)],
              stops: [0.5, 1],
            ),
          ),
        ),
        Positioned(
          right: 6,
          bottom: 6,
          child: _TinyBadge(label: _formatDuration(project.durationMs)),
        ),
        if (isVideoMissing)
          Positioned.fill(
            child: Material(
              color: kSurfaceSunken.withValues(alpha: 0.86),
              child: InkWell(
                onTap: isBusy
                    ? null
                    : () => unawaited(
                        _handleProjectAction(
                          project,
                          needsPrimaryRelink
                              ? _ProjectAction.relink
                              : _ProjectAction.openEditor,
                        ),
                      ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.link_off_rounded,
                      color: kWarning,
                      size: 20,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      needsPrimaryRelink ? 'Relink media' : 'Open to relink',
                      style: const TextStyle(
                        color: kWarning,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );

    final information = Padding(
      padding: EdgeInsets.fromLTRB(isList ? 14 : 11, 9, 4, 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              if (project.isFavorite)
                const Padding(
                  padding: EdgeInsets.only(right: 4),
                  child: Icon(
                    Icons.star_rounded,
                    color: kAccentSecondary,
                    size: 15,
                  ),
                ),
              Expanded(
                child: Text(
                  project.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: kTextPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    letterSpacing: -0.25,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Flexible(
                child: Text(
                  isVideoMissing
                      ? 'Offline'
                      : _relativeDate(project.lastModifiedAt, capitalize: true),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isVideoMissing ? kWarning : kTextSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
              if (captionCount > 0) ...[
                const Text(
                  '  ·  ',
                  style: TextStyle(color: kTextTertiary, fontSize: 12),
                ),
                const Icon(
                  Icons.closed_caption_outlined,
                  size: 13,
                  color: kTextSecondary,
                ),
                const SizedBox(width: 3),
                Text(
                  '$captionCount',
                  style: const TextStyle(color: kTextSecondary, fontSize: 12),
                ),
              ],
              if (hasExport) ...[
                const SizedBox(width: 6),
                const Tooltip(
                  message: 'Exported',
                  child: Icon(
                    Icons.check_circle_rounded,
                    size: 13,
                    color: kSuccess,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );

    final menu = PopupMenuButton<_ProjectAction>(
      key: ValueKey('project_menu_${project.id}'),
      tooltip: 'Project actions',
      enabled: !isBusy,
      icon: const Icon(
        Icons.more_vert_rounded,
        color: kTextSecondary,
        size: 20,
      ),
      onSelected: (action) => unawaited(_handleProjectAction(project, action)),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: _ProjectAction.favorite,
          child: _MenuLabel(
            icon: project.isFavorite
                ? Icons.star_outline_rounded
                : Icons.star_rounded,
            label: project.isFavorite ? 'Remove favorite' : 'Add to favorites',
          ),
        ),
        const PopupMenuItem(
          value: _ProjectAction.rename,
          child: _MenuLabel(icon: Icons.edit_outlined, label: 'Rename'),
        ),
        const PopupMenuItem(
          value: _ProjectAction.duplicate,
          child: _MenuLabel(icon: Icons.copy_rounded, label: 'Duplicate'),
        ),
        if (isVideoMissing)
          const PopupMenuItem(
            value: _ProjectAction.relink,
            child: _MenuLabel(icon: Icons.link_rounded, label: 'Relink media'),
          ),
        if (hasExport)
          const PopupMenuItem(
            value: _ProjectAction.openExport,
            child: _MenuLabel(
              icon: Icons.play_circle_outline_rounded,
              label: 'Open last export',
            ),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: _ProjectAction.delete,
          child: _MenuLabel(
            icon: Icons.delete_outline_rounded,
            label: 'Delete',
            destructive: true,
          ),
        ),
      ],
    );

    return _HoverLift(
      builder: (hovered) => Material(
        color: hovered ? kSurfaceElevated : kSurface,
        clipBehavior: Clip.antiAlias,
        animationDuration: AppMotion.fast,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kRadiusLarge - 2),
          side: BorderSide(color: hovered ? kBorderStrong : kBorder),
        ),
        child: InkWell(
          onTap: isBusy ? null : () => _openEditor(project),
          onLongPress: isBusy
              ? null
              : () => unawaited(_showProjectActionSheet(project)),
          child: isList
              ? Row(
                  children: [
                    AspectRatio(aspectRatio: 16 / 9, child: thumbnail),
                    Expanded(child: information),
                    menu,
                  ],
                )
              : Column(
                  children: [
                    Expanded(child: thumbnail),
                    SizedBox(
                      height: _gridInfoHeight,
                      child: Row(
                        children: [
                          Expanded(child: information),
                          menu,
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  /// Long-press on a project opens the same actions as its menu in a sheet
  /// that is comfortable to reach with one thumb.
  Future<void> _showProjectActionSheet(Project project) async {
    final isVideoMissing = !project.isVideoAvailable;
    final hasExport = project.lastExportPath != null;
    Widget item(
      _ProjectAction action,
      IconData icon,
      String label, {
      bool destructive = false,
    }) {
      final color = destructive ? kError : kTextPrimary;
      return ListTile(
        leading: Icon(icon, color: color),
        title: Text(label, style: TextStyle(color: color)),
        onTap: () => Navigator.pop(context, action),
      );
    }

    final action = await showModalBottomSheet<_ProjectAction>(
      context: context,
      showDragHandle: true,
      backgroundColor: kSurface,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                project.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: kTextPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            item(
              _ProjectAction.favorite,
              project.isFavorite
                  ? Icons.star_outline_rounded
                  : Icons.star_rounded,
              project.isFavorite ? 'Remove favorite' : 'Add to favorites',
            ),
            item(_ProjectAction.rename, Icons.edit_outlined, 'Rename'),
            item(_ProjectAction.duplicate, Icons.copy_rounded, 'Duplicate'),
            if (isVideoMissing)
              item(_ProjectAction.relink, Icons.link_rounded, 'Relink media'),
            if (hasExport)
              item(
                _ProjectAction.openExport,
                Icons.play_circle_outline_rounded,
                'Open last export',
              ),
            const Divider(height: 1),
            item(
              _ProjectAction.delete,
              Icons.delete_outline_rounded,
              'Delete',
              destructive: true,
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (action != null && mounted) {
      await _handleProjectAction(project, action);
    }
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(30, 36, 30, 90),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const _EmptyFilmFrame(),
              const SizedBox(height: 25),
              Text(
                'Your first frame starts here',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: kDisplayFontFamily,
                  color: kTextPrimary,
                  fontSize: 24,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.7,
                ),
              ),
              const SizedBox(height: 9),
              Text(
                'Bring in one clip or an entire sequence. CaptionCraft builds an editable multi-track timeline and leaves every creative choice to you.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: kTextSecondary,
                  fontSize: 14,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 24),
              AppButton(
                label: 'Import visual media',
                icon: Icons.add_rounded,
                onPressed: _isCreatingProject ? null : _importMedia,
                isLoading: _isCreatingProject,
                width: 220,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNoResults() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 100),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.search_off_rounded,
              color: kTextSecondary,
              size: 42,
            ),
            const SizedBox(height: 14),
            const Text(
              'No matching cuts',
              style: TextStyle(
                color: kTextPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 5),
            TextButton(
              onPressed: () {
                _searchController.clear();
                setState(() => _query = '');
              },
              child: const Text('Clear search'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadWarning() {
    return _NoticeBanner(
      icon: Icons.cloud_off_outlined,
      color: kWarning,
      message: _loadWarning!,
      action: TextButton(
        onPressed: () => unawaited(_loadData()),
        child: const Text('Retry'),
      ),
    );
  }

  static String _formatDuration(int durationMs) {
    final totalSeconds = (durationMs / 1000).round();
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:'
          '${minutes.toString().padLeft(2, '0')}:'
          '${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  static String _relativeDate(DateTime date, {bool capitalize = false}) {
    final difference = DateTime.now().difference(date);
    if (difference.inMinutes < 1) return capitalize ? 'Just now' : 'just now';
    if (difference.inHours < 1) return '${difference.inMinutes}m ago';
    if (difference.inDays < 1) return '${difference.inHours}h ago';
    if (difference.inDays < 7) return '${difference.inDays}d ago';
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
  }
}

class _ViewButton extends StatelessWidget {
  final IconData icon;
  final bool selected;
  final String tooltip;
  final VoidCallback onTap;

  const _ViewButton({
    required this.icon,
    required this.selected,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: AnimatedContainer(
          duration: AppMotion.fast,
          curve: AppMotion.standard,
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: selected ? kSurfaceHigh : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: selected ? kBorderStrong : Colors.transparent,
            ),
          ),
          child: Icon(
            icon,
            size: 17,
            color: selected ? kAccent : kTextSecondary,
          ),
        ),
      ),
    );
  }
}

class _TinyBadge extends StatelessWidget {
  final String label;

  const _TinyBadge({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: kSurfaceSunken.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(kRadiusXSmall),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontFamily: kMonoFontFamily,
          color: kTextPrimary,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// The primary action on Home: a large, thumb-friendly create target.
///
/// It is the one Marquee-gold surface on the screen. A faint ink timeline
/// sketched into its right side ties the call to action to what it opens.
class _NewProjectCard extends StatelessWidget {
  const _NewProjectCard({required this.busy, required this.onTap});

  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return _HoverLift(
      lift: 2,
      glow: true,
      builder: (hovered) => Material(
        key: const ValueKey('home_new_project'),
        borderRadius: BorderRadius.circular(kRadiusXLarge),
        clipBehavior: Clip.antiAlias,
        color: kAccent,
        child: InkWell(
          onTap: onTap,
          splashColor: kOnAccent.withValues(alpha: 0.12),
          highlightColor: kOnAccent.withValues(alpha: 0.06),
          child: Ink(
            decoration: const BoxDecoration(gradient: AppDecor.accentSweep),
            child: Stack(
              children: [
                const Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(painter: _MarqueeTimelinePainter()),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
                  child: Row(
                    children: [
                      Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: kOnAccent,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: kOnAccent.withValues(alpha: 0.16),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: busy
                            ? const Padding(
                                padding: EdgeInsets.all(16),
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.4,
                                  color: kAccent,
                                ),
                              )
                            : const Icon(
                                Icons.add_rounded,
                                color: kAccent,
                                size: 32,
                              ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              busy ? 'Building timeline…' : 'New project',
                              style: const TextStyle(
                                fontFamily: kDisplayFontFamily,
                                color: kOnAccent,
                                fontSize: 21,
                                height: 1.1,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.6,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              busy
                                  ? 'Copying media into your project'
                                  : 'Import videos, photos or GIFs',
                              style: TextStyle(
                                color: kOnAccent.withValues(alpha: 0.78),
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      AnimatedSlide(
                        duration: AppMotion.base,
                        curve: AppMotion.standard,
                        offset: Offset(hovered ? 0.12 : 0, 0),
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: kOnAccent.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: kOnAccent.withValues(alpha: 0.22),
                            ),
                          ),
                          child: const Icon(
                            Icons.arrow_forward_rounded,
                            color: kOnAccent,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Sketches three ink tracks and a playhead into the gold create card.
class _MarqueeTimelinePainter extends CustomPainter {
  const _MarqueeTimelinePainter();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 560) return;
    final ink = Paint()..color = kOnAccent.withValues(alpha: 0.07);
    final left = math.max(size.width * 0.52, 330.0);
    final right = size.width - 74;
    if (right - left < 60) return;
    const rowHeight = 9.0;
    const gap = 7.0;
    final top = (size.height - (rowHeight * 3 + gap * 2)) / 2;
    const rows = [
      [0.0, 0.34, 0.38, 0.72, 0.76, 1.0],
      [0.1, 0.46, 0.52, 0.88],
      [0.0, 0.58, 0.63, 1.0],
    ];
    for (var row = 0; row < rows.length; row++) {
      final y = top + row * (rowHeight + gap);
      final segments = rows[row];
      for (var i = 0; i + 1 < segments.length; i += 2) {
        final x0 = left + (right - left) * segments[i];
        final x1 = left + (right - left) * segments[i + 1];
        canvas.drawRRect(
          RRect.fromLTRBR(x0, y, x1, y + rowHeight, const Radius.circular(3)),
          ink,
        );
      }
    }
    final playheadX = left + (right - left) * 0.62;
    final playhead = Paint()
      ..color = kOnAccent.withValues(alpha: 0.16)
      ..strokeWidth = 2;
    canvas.drawLine(
      Offset(playheadX, top - 8),
      Offset(playheadX, top + rowHeight * 3 + gap * 2 + 8),
      playhead,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(playheadX, top - 9),
          width: 9,
          height: 6,
        ),
        const Radius.circular(1.5),
      ),
      Paint()..color = kOnAccent.withValues(alpha: 0.2),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// The one orchestrated moment on Home: the create row rises into place when
/// the studio opens. Skipped when the platform asks for reduced motion.
class _EntranceReveal extends StatelessWidget {
  const _EntranceReveal({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: AppMotion.emphasized,
      curve: AppMotion.emphasizedCurve,
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - value)),
          child: child,
        ),
      ),
    );
  }
}

/// Lifts a surface a few pixels under the pointer so desktop cards answer
/// hover. Touch devices never hover, so phones render the resting state.
class _HoverLift extends StatefulWidget {
  const _HoverLift({required this.builder, this.lift = 3, this.glow = false});

  final Widget Function(bool hovered) builder;
  final double lift;
  final bool glow;

  @override
  State<_HoverLift> createState() => _HoverLiftState();
}

class _HoverLiftState extends State<_HoverLift> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: AppMotion.base,
        curve: AppMotion.standard,
        transform: Matrix4.translationValues(0, _hovered ? -widget.lift : 0, 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(kRadiusXLarge),
          boxShadow: _hovered
              ? (widget.glow ? AppShadows.accentGlow(0.8) : AppShadows.raised)
              : const [],
        ),
        child: widget.builder(_hovered),
      ),
    );
  }
}

/// Jumps straight back into the most recently edited project.
class _ContinueCard extends StatelessWidget {
  const _ContinueCard({
    required this.project,
    required this.subtitle,
    required this.offline,
    required this.onTap,
  });

  final Project project;
  final String subtitle;
  final bool offline;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bytes = project.thumbnailBytes;
    return _HoverLift(
      lift: 2,
      builder: (hovered) => Material(
        key: const ValueKey('home_continue_editing'),
        color: hovered ? kSurfaceElevated : kSurface,
        borderRadius: BorderRadius.circular(kRadiusXLarge),
        clipBehavior: Clip.antiAlias,
        animationDuration: AppMotion.fast,
        child: InkWell(
          onTap: onTap,
          child: AnimatedContainer(
            duration: AppMotion.fast,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(kRadiusXLarge),
              border: Border.all(color: hovered ? kBorderStrong : kBorder),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(1.5),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: kBorderStrong),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 120,
                      height: 67.5,
                      child: bytes != null
                          ? Image.memory(bytes, fit: BoxFit.cover)
                          : const ColoredBox(
                              color: kSurfaceElevated,
                              child: _ThumbnailPlaceholder(compact: true),
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: kAccent,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Flexible(
                            child: Text(
                              'CONTINUE EDITING',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: kAccent,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.9,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        project.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: kDisplayFontFamily,
                          color: kTextPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: offline ? kWarning : kTextSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AnimatedContainer(
                  duration: AppMotion.base,
                  curve: AppMotion.standard,
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: hovered ? kAccent : kSurfaceHigh,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: hovered ? kAccent : kBorderStrong,
                    ),
                  ),
                  child: Icon(
                    Icons.play_arrow_rounded,
                    color: hovered ? kOnAccent : kTextPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuLabel extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool destructive;

  const _MenuLabel({
    required this.icon,
    required this.label,
    this.destructive = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = destructive ? kError : kTextPrimary;
    return Row(
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 11),
        Text(label, style: TextStyle(color: color)),
      ],
    );
  }
}

class _ThumbnailPlaceholder extends StatelessWidget {
  const _ThumbnailPlaceholder({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: const _PlaceholderPainter(),
      child: Center(
        child: Opacity(
          opacity: 0.5,
          child: CaptionCraftMark(
            size: compact ? 24 : 32,
            radius: compact ? 7 : 9,
          ),
        ),
      ),
    );
  }
}

/// A blank frame: ink gradient, title-safe guide and two caption bars, so an
/// unrendered project still reads as a captioned shot.
class _PlaceholderPainter extends CustomPainter {
  const _PlaceholderPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1B2246), Color(0xFF10142A)],
        ).createShader(rect),
    );
    final safe = rect.deflate(math.min(size.width, size.height) * 0.1);
    canvas.drawRRect(
      RRect.fromRectAndRadius(safe, const Radius.circular(3)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: 0.05),
    );
    if (size.width < 90) return;
    final barHeight = math.max(3.0, size.height * 0.045);
    final bar = Paint()..color = Colors.white.withValues(alpha: 0.11);
    final centerX = size.width / 2;
    final firstWidth = size.width * 0.46;
    final secondWidth = size.width * 0.3;
    final bottom = safe.bottom - barHeight * 1.2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(centerX, bottom - barHeight * 1.9),
          width: firstWidth,
          height: barHeight,
        ),
        Radius.circular(barHeight / 2),
      ),
      bar,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(centerX, bottom),
          width: secondWidth,
          height: barHeight,
        ),
        Radius.circular(barHeight / 2),
      ),
      bar,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _EmptyFilmFrame extends StatelessWidget {
  const _EmptyFilmFrame();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 148,
      height: 102,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Row(
        children: [
          _FilmPerforations(),
          Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 9),
              decoration: BoxDecoration(
                color: kSurfaceElevated,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Center(
                child: Icon(Icons.add_rounded, color: kAccent, size: 32),
              ),
            ),
          ),
          _FilmPerforations(),
        ],
      ),
    );
  }
}

class _FilmPerforations extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: List.generate(
        4,
        (_) => Container(
          width: 7,
          height: 10,
          decoration: BoxDecoration(
            color: kBackground,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }
}

class _InfoCallout extends StatelessWidget {
  final IconData icon;
  final String text;

  const _InfoCallout({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kInfo.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: kInfo.withValues(alpha: 0.18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: kInfo, size: 17),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: kTextSecondary,
                fontSize: 11.5,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String message;
  final Widget? action;

  const _NoticeBanner({
    required this.icon,
    required this.color,
    required this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: color, fontSize: 11.5, height: 1.4),
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}
