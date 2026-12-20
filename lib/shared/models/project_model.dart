import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:path/path.dart' as p;
import '../../core/utils/project_parse_diagnostics.dart';
import '../../features/editor/models/subtitle_entry.dart';
import '../../features/editor/models/subtitle_style_model.dart';
import '../../features/editor/models/timeline_models.dart';
import '../../core/utils/platform_info.dart';

/// Project data model — represents a subtitling project.
class Project {
  static const int currentSchemaVersion = 3;

  final String id;
  final String? ownerUid;
  final int projectSchemaVersion;
  final String name;
  final String videoPath;
  final String? thumbnailBase64;
  final int durationMs;
  final List<SubtitleEntry> subtitles;
  final EditorTimeline timeline;
  SubtitleStyleModel globalStyle;
  final bool isFavorite;
  final String? lastExportPath;
  final DateTime? lastExportedAt;
  final DateTime createdAt;
  DateTime lastModifiedAt;
  final DateTime captionsModifiedAt;
  Uint8List? _thumbnailBytesCache;
  bool _thumbnailDecoded = false;
  ProjectVideoAvailability? _videoAvailabilityCache;

  Project({
    required this.id,
    this.ownerUid,
    this.projectSchemaVersion = currentSchemaVersion,
    required this.name,
    required this.videoPath,
    this.thumbnailBase64,
    required this.durationMs,
    this.subtitles = const [],
    this.timeline = const EditorTimeline(),
    this.globalStyle = const SubtitleStyleModel(),
    this.isFavorite = false,
    this.lastExportPath,
    this.lastExportedAt,
    DateTime? createdAt,
    DateTime? lastModifiedAt,
    DateTime? captionsModifiedAt,
  }) : createdAt = createdAt ?? DateTime.now(),
       lastModifiedAt = lastModifiedAt ?? DateTime.now(),
       captionsModifiedAt =
           captionsModifiedAt ?? lastModifiedAt ?? DateTime.now();

  /// Whether every visual asset required by the project still exists.
  bool get isVideoAvailable {
    return videoAvailability.allRequiredSourcesAvailable;
  }

  ProjectVideoAvailability get videoAvailability {
    final cached = _videoAvailabilityCache;
    if (cached != null) return cached;

    final availability = evaluateVideoAvailability(
      pathExists: (mediaPath) => File(mediaPath).existsSync(),
    );
    _videoAvailabilityCache = availability;
    return availability;
  }

  /// Local video candidates that can make this project editable.
  Iterable<String> get mediaPaths sync* {
    final seen = <String>{};
    if (videoPath.isNotEmpty && seen.add(videoPath)) {
      yield videoPath;
    }
    for (final asset in timeline.assets) {
      final sourcePath = asset.sourcePath;
      if ((asset.type == EditorAssetType.video ||
              asset.type == EditorAssetType.image ||
              asset.type == EditorAssetType.gif ||
              asset.type == EditorAssetType.sticker) &&
          !asset.isNetworkBacked &&
          sourcePath != null &&
          sourcePath.isNotEmpty &&
          seen.add(sourcePath)) {
        yield sourcePath;
      }
    }
  }

  Uint8List? get thumbnailBytes {
    if (_thumbnailDecoded) return _thumbnailBytesCache;

    _thumbnailDecoded = true;
    final encodedThumbnail = thumbnailBase64;
    if (encodedThumbnail == null || encodedThumbnail.isEmpty) {
      return null;
    }

    try {
      _thumbnailBytesCache = base64Decode(encodedThumbnail);
    } catch (_) {
      _thumbnailBytesCache = null;
    }

    return _thumbnailBytesCache;
  }

  void cacheVideoAvailability(bool isAvailable) {
    _videoAvailabilityCache = ProjectVideoAvailability(
      allRequiredSourcesAvailable: isAvailable,
      primarySourceAvailable: isAvailable,
      anySourceAvailable: isAvailable,
    );
  }

  void cacheVideoAvailabilityDetails(ProjectVideoAvailability availability) {
    _videoAvailabilityCache = availability;
  }

  ProjectVideoAvailability evaluateVideoAvailability({
    required bool Function(String path) pathExists,
  }) {
    final assetsById = {for (final asset in timeline.assets) asset.id: asset};
    final visualClips = timeline.visualMediaClips.toList();
    if (visualClips.isEmpty) {
      final available = videoPath.isNotEmpty && pathExists(videoPath);
      return ProjectVideoAvailability(
        allRequiredSourcesAvailable: available,
        primarySourceAvailable: available,
        anySourceAvailable: available,
      );
    }

    final mainCandidates =
        timeline.tracks
            .where((track) => track.section == TimelineTrackSection.baseVideo)
            .expand((track) => track.clips)
            .where((clip) => clip.type.isVisualMedia)
            .toList()
          ..sort((a, b) => a.startTime.compareTo(b.startTime));
    final primaryClip = mainCandidates.isNotEmpty
        ? mainCandidates.first
        : (visualClips..sort((a, b) => a.startTime.compareTo(b.startTime)))
              .first;

    bool sourceIsAvailable(TimelineClip clip) {
      final asset = assetsById[clip.assetId];
      if (asset != null) {
        if (asset.isNetworkBacked) return true;
        final sourcePath = asset.sourcePath;
        return sourcePath != null &&
            sourcePath.isNotEmpty &&
            pathExists(sourcePath);
      }
      if (clip.type == TimelineTrackType.video &&
          clip.assetId == null &&
          identical(clip, primaryClip) &&
          videoPath.isNotEmpty) {
        return pathExists(videoPath);
      }
      return false;
    }

    var allAvailable = true;
    var anyAvailable = false;
    for (final clip in visualClips) {
      final available = sourceIsAvailable(clip);
      allAvailable = allAvailable && available;
      anyAvailable = anyAvailable || available;
    }
    return ProjectVideoAvailability(
      allRequiredSourcesAvailable: allAvailable,
      primarySourceAvailable: sourceIsAvailable(primaryClip),
      anySourceAvailable: anyAvailable,
    );
  }

  Duration get duration => Duration(milliseconds: durationMs);

  static Project? mostRecentlyModified(Iterable<Project> projects) {
    Project? latest;
    for (final project in projects) {
      if (latest == null ||
          project.lastModifiedAt.isAfter(latest.lastModifiedAt)) {
        latest = project;
      }
    }
    return latest;
  }

  /// Applies one-time editor-default migrations only to persisted legacy data.
  /// A current project may intentionally use the old default values.
  SubtitleStyleModel get editorGlobalStyle {
    if (projectSchemaVersion < currentSchemaVersion &&
        globalStyle.fontSize == 24 &&
        globalStyle.maxWidthFactor == 0.85) {
      return globalStyle.copyWith(fontSize: 10, maxWidthFactor: 1);
    }
    return globalStyle;
  }

  Map<String, dynamic> toFirestore() {
    return {
      'id': id,
      'ownerUid': ownerUid,
      'name': name,
      'videoPath': videoPath,
      'thumbnailBase64': thumbnailBase64,
      'durationMs': durationMs,
      'subtitles': subtitles.map((e) => e.toJson()).toList(),
      'timeline': timeline.toJson(),
      'globalStyle': globalStyle.toJson(),
      'isFavorite': isFavorite,
      'lastExportPath': lastExportPath,
      'lastExportedAt': lastExportedAt == null
          ? null
          : Timestamp.fromDate(lastExportedAt!),
      'createdAt': Timestamp.fromDate(createdAt),
      'lastModifiedAt': Timestamp.fromDate(lastModifiedAt),
      'captionsModifiedAt': Timestamp.fromDate(captionsModifiedAt),
      'captionCount': subtitles.length,
      'projectSchemaVersion': projectSchemaVersion,
    };
  }

  factory Project.fromFirestore(
    Map<String, dynamic> data, {
    String? fallbackOwnerUid,
  }) {
    if (((data['projectSchemaVersion'] as num?)?.toInt() ?? 1) >
        currentSchemaVersion) {
      recordProjectParseLoss('Unsupported future project schema.');
    }
    final subtitles = _subtitlesFromData(data);
    final globalStyle = _styleFromData(data['globalStyle']);
    final videoPath = data['videoPath'] as String? ?? '';
    final durationMs = (data['durationMs'] as num?)?.toInt() ?? 0;
    final now = DateTime.now();
    final lastModifiedAt = _firestoreDate(
      data['lastModifiedAt'],
      fallback: now,
    );
    // A missing createdAt should never make a recovered project look newer
    // than its last modification time. This matters when sorting a mixed
    // legacy/current library after a partial cloud write.
    final createdAt = _firestoreDate(
      data['createdAt'],
      fallback: lastModifiedAt,
    );

    return Project(
      id: data['id'] as String? ?? '',
      ownerUid: data['ownerUid'] as String? ?? fallbackOwnerUid,
      projectSchemaVersion:
          (data['projectSchemaVersion'] as num?)?.toInt() ?? 1,
      name: data['name'] as String? ?? 'Untitled',
      videoPath: videoPath,
      thumbnailBase64: data['thumbnailBase64'] as String?,
      durationMs: durationMs,
      subtitles: subtitles,
      timeline: _timelineFromData(
        data['timeline'],
        subtitles: subtitles,
        globalStyle: globalStyle,
        videoPath: videoPath,
        durationMs: durationMs,
      ),
      globalStyle: globalStyle,
      isFavorite: data['isFavorite'] as bool? ?? false,
      lastExportPath: data['lastExportPath'] as String?,
      lastExportedAt: data['lastExportedAt'] == null
          ? null
          : _firestoreDate(data['lastExportedAt']),
      createdAt: createdAt,
      lastModifiedAt: lastModifiedAt,
      captionsModifiedAt: _firestoreDate(
        data['captionsModifiedAt'],
        fallback: lastModifiedAt,
      ),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'ownerUid': ownerUid,
      'name': name,
      'videoPath': videoPath,
      'thumbnailBase64': thumbnailBase64,
      'durationMs': durationMs,
      'subtitles': subtitles.map((e) => e.toJson()).toList(),
      'timeline': timeline.toJson(),
      'globalStyle': globalStyle.toJson(),
      'isFavorite': isFavorite,
      'lastExportPath': lastExportPath,
      'lastExportedAt': lastExportedAt?.toIso8601String(),
      'createdAt': createdAt.toIso8601String(),
      'lastModifiedAt': lastModifiedAt.toIso8601String(),
      'captionsModifiedAt': captionsModifiedAt.toIso8601String(),
      'projectSchemaVersion': projectSchemaVersion,
    };
  }

  factory Project.fromJson(Map<String, dynamic> data) {
    if (((data['projectSchemaVersion'] as num?)?.toInt() ?? 1) >
        currentSchemaVersion) {
      recordProjectParseLoss('Unsupported future project schema.');
    }
    final subtitles = _subtitlesFromData(data);
    final globalStyle = _styleFromData(data['globalStyle']);
    final videoPath = data['videoPath'] as String? ?? '';
    final durationMs = (data['durationMs'] as num?)?.toInt() ?? 0;
    final now = DateTime.now();
    final lastModifiedAt =
        DateTime.tryParse(data['lastModifiedAt'] as String? ?? '') ?? now;
    final createdAt =
        DateTime.tryParse(data['createdAt'] as String? ?? '') ?? lastModifiedAt;

    return Project(
      id: data['id'] as String,
      ownerUid: data['ownerUid'] as String?,
      projectSchemaVersion:
          (data['projectSchemaVersion'] as num?)?.toInt() ?? 1,
      name: data['name'] as String? ?? 'Untitled',
      videoPath: videoPath,
      thumbnailBase64: data['thumbnailBase64'] as String?,
      durationMs: durationMs,
      subtitles: subtitles,
      timeline: _timelineFromData(
        data['timeline'],
        subtitles: subtitles,
        globalStyle: globalStyle,
        videoPath: videoPath,
        durationMs: durationMs,
      ),
      globalStyle: globalStyle,
      isFavorite: data['isFavorite'] as bool? ?? false,
      lastExportPath: data['lastExportPath'] as String?,
      lastExportedAt: DateTime.tryParse(
        data['lastExportedAt'] as String? ?? '',
      ),
      createdAt: createdAt,
      lastModifiedAt: lastModifiedAt,
      captionsModifiedAt:
          DateTime.tryParse(data['captionsModifiedAt'] as String? ?? '') ??
          lastModifiedAt,
    );
  }

  Project copyWith({
    String? ownerUid,
    int? projectSchemaVersion,
    String? name,
    String? videoPath,
    int? durationMs,
    List<SubtitleEntry>? subtitles,
    EditorTimeline? timeline,
    SubtitleStyleModel? globalStyle,
    bool? isFavorite,
    String? lastExportPath,
    DateTime? lastExportedAt,
    bool clearLastExportPath = false,
    DateTime? lastModifiedAt,
    DateTime? captionsModifiedAt,
    String? thumbnailBase64,
  }) {
    return Project(
      id: id,
      ownerUid: ownerUid ?? this.ownerUid,
      projectSchemaVersion: projectSchemaVersion ?? this.projectSchemaVersion,
      name: name ?? this.name,
      videoPath: videoPath ?? this.videoPath,
      thumbnailBase64: thumbnailBase64 ?? this.thumbnailBase64,
      durationMs: durationMs ?? this.durationMs,
      subtitles: subtitles ?? this.subtitles,
      timeline: timeline ?? this.timeline,
      globalStyle: globalStyle ?? this.globalStyle,
      isFavorite: isFavorite ?? this.isFavorite,
      lastExportPath: clearLastExportPath
          ? null
          : (lastExportPath ?? this.lastExportPath),
      lastExportedAt: lastExportedAt ?? this.lastExportedAt,
      createdAt: createdAt,
      lastModifiedAt: lastModifiedAt ?? this.lastModifiedAt,
      captionsModifiedAt: captionsModifiedAt ?? this.captionsModifiedAt,
    );
  }

  /// Reconciles two persisted copies without letting newer caption edits be
  /// replaced by unrelated project metadata from the other copy.
  static Project mergePersistedCopies({
    required Project local,
    required Project remote,
  }) {
    if (local.ownerUid != null &&
        remote.ownerUid != null &&
        local.ownerUid != remote.ownerUid) {
      throw StateError('Cannot merge projects owned by different accounts.');
    }
    final base = remote.lastModifiedAt.isAfter(local.lastModifiedAt)
        ? remote
        : local;
    final captionSource =
        remote.captionsModifiedAt.isAfter(local.captionsModifiedAt)
        ? remote
        : local;

    final remoteExportAt =
        remote.lastExportedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final localExportAt =
        local.lastExportedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final exportSource = remoteExportAt.isAtSameMomentAs(localExportAt)
        ? base
        : remoteExportAt.isAfter(localExportAt)
        ? remote
        : local;

    final resolvedOwnerUid = local.ownerUid ?? remote.ownerUid;
    // The schema follows the caption/style source because that is the part
    // whose legacy defaults require migration in the editor.
    final resolvedSchemaVersion = captionSource.projectSchemaVersion;

    if (identical(base, captionSource) &&
        base.ownerUid == resolvedOwnerUid &&
        base.projectSchemaVersion == resolvedSchemaVersion &&
        base.lastExportPath == exportSource.lastExportPath &&
        base.lastExportedAt == exportSource.lastExportedAt) {
      return base;
    }

    return base.copyWith(
      ownerUid: resolvedOwnerUid,
      projectSchemaVersion: resolvedSchemaVersion,
      lastExportPath: exportSource.lastExportPath,
      clearLastExportPath: exportSource.lastExportPath == null,
      lastExportedAt: exportSource.lastExportedAt,
      subtitles: List<SubtitleEntry>.from(captionSource.subtitles),
      globalStyle: captionSource.globalStyle,
      timeline: base.timeline.mergeSubtitleEntries(
        subtitles: captionSource.subtitles,
        globalStyle: captionSource.globalStyle,
      ),
      captionsModifiedAt: captionSource.captionsModifiedAt,
    );
  }

  static EditorTimeline _timelineFromData(
    Object? value, {
    required List<SubtitleEntry> subtitles,
    required SubtitleStyleModel globalStyle,
    required String videoPath,
    required int durationMs,
  }) {
    if (value is Map) {
      try {
        return EditorTimeline.fromJson(
          Map<String, dynamic>.from(value),
        ).syncLegacySubtitles(
          subtitles: subtitles,
          globalStyle: globalStyle,
          videoPath: videoPath,
          durationMs: durationMs,
        );
      } catch (_) {
        recordProjectParseLoss('Could not restore the project timeline.');
        // Fall through to a safe single-source timeline. Keeping a project
        // editable is preferable to dropping it because one nested item is
        // from an older or partially-written schema.
      }
    }

    if (value != null && value is! Map) {
      recordProjectParseLoss('Expected a project timeline map.');
    }
    return const EditorTimeline().syncLegacySubtitles(
      subtitles: subtitles,
      globalStyle: globalStyle,
      videoPath: videoPath,
      durationMs: durationMs,
    );
  }

  static List<SubtitleEntry> _subtitlesFromData(Map<String, dynamic> data) {
    Object? value = data['subtitles'];
    if (value == null) {
      final captions = data['captions'];
      value = captions is Map ? captions['entries'] : captions;
    }
    if (value is! List) {
      if (value != null) recordProjectParseLoss('Expected a subtitle list.');
      return const [];
    }

    final subtitles = <SubtitleEntry>[];
    for (final entry in value) {
      if (entry is! Map) {
        recordProjectParseLoss('Invalid item in the subtitle list.');
        continue;
      }
      try {
        subtitles.add(SubtitleEntry.fromJson(Map<String, dynamic>.from(entry)));
      } catch (_) {
        recordProjectParseLoss('Could not restore a subtitle.');
        // Preserve the rest of the caption track if one cue is damaged.
      }
    }
    return subtitles;
  }

  static SubtitleStyleModel _styleFromData(Object? value) {
    if (value is Map) {
      try {
        return SubtitleStyleModel.fromJson(Map<String, dynamic>.from(value));
      } catch (_) {
        recordProjectParseLoss('Could not restore the project subtitle style.');
        // Legacy or malformed style data should fall back to editor defaults.
      }
    }
    if (value != null && value is! Map) {
      recordProjectParseLoss('Expected a project subtitle style map.');
    }
    return const SubtitleStyleModel();
  }

  static DateTime _firestoreDate(Object? value, {DateTime? fallback}) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) {
      return DateTime.tryParse(value) ?? fallback ?? DateTime.now();
    }
    if (value is num) {
      try {
        return DateTime.fromMillisecondsSinceEpoch(value.toInt());
      } catch (_) {
        return fallback ?? DateTime.now();
      }
    }
    return fallback ?? DateTime.now();
  }
}

class ProjectVideoAvailability {
  final bool allRequiredSourcesAvailable;
  final bool primarySourceAvailable;
  final bool anySourceAvailable;

  const ProjectVideoAvailability({
    required this.allRequiredSourcesAvailable,
    required this.primarySourceAvailable,
    required this.anySourceAvailable,
  });

  bool get isPartiallyAvailable =>
      anySourceAvailable && !allRequiredSourcesAvailable;
}

/// Service for local JSON project persistence (offline fallback).
class ProjectLocalStorage {
  ProjectLocalStorage._();

  static final Map<String, Future<void>> _saveQueues = {};
  static Directory? _documentsDirectoryOverride;

  /// Overrides the app documents directory for isolated persistence tests.
  static void setDocumentsDirectoryForTesting(Directory? directory) {
    if (_saveQueues.isNotEmpty) {
      throw StateError('Cannot change the storage directory during a save.');
    }
    _documentsDirectoryOverride = directory;
  }

  /// Waits until every currently queued project write has released its file.
  ///
  /// Widget tests use this after disposing an editor because [State.dispose]
  /// cannot await its final best-effort snapshot. Production callers should
  /// await the explicit editor close/save flow instead.
  static Future<void> waitForPendingSavesForTesting() async {
    while (_saveQueues.isNotEmpty) {
      final pending = _saveQueues.values.toList(growable: false);
      await Future.wait(
        pending.map((save) async {
          try {
            await save;
          } catch (_) {
            // A failed test save still has to leave the queue before the next
            // test can install its isolated documents directory.
          }
        }),
      );
    }
  }

  /// Resolves the single application-documents root used by project data and
  /// its recovery log. Keeping both stores on the same root also lets tests
  /// isolate every write without invoking a platform plugin.
  static Future<Directory> get applicationDocumentsDirectory async =>
      _documentsDirectoryOverride ?? await appDataDirectory();

  static Future<String> get _projectsDir async {
    final appDir = await applicationDocumentsDirectory;
    final dir = Directory(p.join(appDir.path, 'caption_craft_projects'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir.path;
  }

  /// Save a project as a local JSON file.
  static Future<void> saveProject(Project project) =>
      _enqueueProjectWrite(project);

  /// Adds render history without promoting the captured render document over
  /// newer editor saves. Metadata and document revisions have separate clocks.
  static Future<void> recordExport({
    required Project renderedProject,
    required String outputPath,
  }) => _enqueueProjectWrite(renderedProject, exportPath: outputPath);

  static Future<void> _enqueueProjectWrite(
    Project project, {
    String? exportPath,
  }) async {
    final projectId = _safeFileId(project.id);
    final previousSave = _saveQueues[projectId] ?? Future<void>.value();
    final nextSave = () async {
      try {
        await previousSave;
      } catch (_) {
        // A later valid snapshot should still be allowed to repair the file.
      }
      await _writeProject(project, projectId, exportPath: exportPath);
    }();
    _saveQueues[projectId] = nextSave;

    try {
      await nextSave;
    } finally {
      if (identical(_saveQueues[projectId], nextSave)) {
        _saveQueues.remove(projectId);
      }
    }
  }

  static Future<void> _writeProject(
    Project project,
    String projectId, {
    String? exportPath,
  }) async {
    final dir = await _projectsDir;
    if (await File(p.join(dir, '$projectId.deleted')).exists()) {
      throw StateError('This project was deleted and cannot be saved.');
    }
    final file = File(p.join(dir, '$projectId.json'));
    final temporaryFile = File('${file.path}.tmp');
    final backupFile = File('${file.path}.bak');
    final persistedProject = await _readLatestProject(file.path);
    if (persistedProject == null &&
        (await file.exists() ||
            await temporaryFile.exists() ||
            await backupFile.exists())) {
      throw StateError(
        'Cannot overwrite a project without an intact recovery snapshot.',
      );
    }
    if (exportPath != null &&
        persistedProject != null &&
        persistedProject.ownerUid != project.ownerUid) {
      throw StateError('Cannot record an export for another account.');
    }
    var projectToWrite = exportPath == null
        ? project
        : (persistedProject ?? project).copyWith(
            lastExportPath: exportPath,
            lastExportedAt: DateTime.now(),
          );
    if (persistedProject != null && exportPath == null) {
      projectToWrite = Project.mergePersistedCopies(
        local: persistedProject,
        remote: project,
      );
      if (identical(projectToWrite, persistedProject)) return;
    }

    await temporaryFile.writeAsString(
      jsonEncode(projectToWrite.toJson()),
      flush: true,
    );

    // The primary may be damaged or missing while the selected backup or
    // temporary candidate is intact. Preserve that document before replacing it.
    if (persistedProject != null) {
      await backupFile.writeAsString(
        jsonEncode(persistedProject.toJson()),
        flush: true,
      );
    }
    if (await file.exists()) await file.delete();

    try {
      await temporaryFile.rename(file.path);
    } catch (_) {
      if (await backupFile.exists() && !await file.exists()) {
        await backupFile.copy(file.path);
      }
      rethrow;
    }
  }

  /// Explicitly moves an on-device project from [fromOwnerUid] to
  /// [toOwnerUid], for example when someone who started without an account
  /// signs in and chooses to keep their work. Ordinary saves deliberately
  /// refuse to merge different owners, so this is the only ownership path.
  static Future<Project?> transferOwnership({
    required String projectId,
    required String fromOwnerUid,
    required String toOwnerUid,
  }) async {
    final safeId = _safeFileId(projectId);
    final previousSave = _saveQueues[safeId] ?? Future<void>.value();
    Project? transferred;
    final transfer = () async {
      try {
        await previousSave;
      } catch (_) {}
      final dir = await _projectsDir;
      final file = File(p.join(dir, '$safeId.json'));
      final current = await _readLatestProject(file.path);
      if (current == null || current.ownerUid != fromOwnerUid) return;
      final moved = current.copyWith(ownerUid: toOwnerUid);
      final temporaryFile = File('${file.path}.tmp');
      await temporaryFile.writeAsString(
        jsonEncode(moved.toJson()),
        flush: true,
      );
      final backupFile = File('${file.path}.bak');
      if (await backupFile.exists()) await backupFile.delete();
      if (await file.exists()) {
        await file.copy(backupFile.path);
        await file.delete();
      }
      await temporaryFile.rename(file.path);
      // The backup still names the previous owner; it has served its purpose.
      if (await backupFile.exists()) await backupFile.delete();
      transferred = moved;
    }();
    _saveQueues[safeId] = transfer;
    try {
      await transfer;
    } finally {
      if (identical(_saveQueues[safeId], transfer)) _saveQueues.remove(safeId);
    }
    return transferred;
  }

  /// Load all projects from local JSON.
  static Future<List<Project>> loadProjects({
    String? ownerUid,
    bool claimUnowned = false,
  }) async {
    final dir = await _projectsDir;
    final directory = Directory(dir);

    if (!await directory.exists()) return [];

    final entities = await directory.list().toList();
    final projectPaths = <String>{};
    for (final file in entities.whereType<File>()) {
      final basePath = _baseProjectPath(file.path);
      if (basePath != null) projectPaths.add(basePath);
    }

    final loadedProjects = await Future.wait(
      projectPaths.map(_readLatestProject),
    );

    var projects = loadedProjects.whereType<Project>().toList();

    if (ownerUid != null) {
      final ownedProjects = <Project>[];
      final claimedProjects = <Project>[];
      for (final project in projects) {
        if (project.ownerUid == ownerUid) {
          ownedProjects.add(project);
        } else if (claimUnowned && project.ownerUid == null) {
          final claimed = project.copyWith(ownerUid: ownerUid);
          ownedProjects.add(claimed);
          claimedProjects.add(claimed);
        }
      }
      projects = ownedProjects;
      if (claimedProjects.isNotEmpty) {
        await Future.wait(claimedProjects.map(saveProject));
      }
    }

    projects.sort((a, b) => b.lastModifiedAt.compareTo(a.lastModifiedAt));
    return projects;
  }

  static Future<Project?> loadProject(
    String projectId, {
    String? ownerUid,
    bool claimUnowned = false,
  }) async {
    final dir = await _projectsDir;
    final basePath = p.join(dir, '${_safeFileId(projectId)}.json');
    final project = await _readLatestProject(basePath);
    if (project == null || ownerUid == null) return project;
    if (project.ownerUid == ownerUid) return project;
    if (project.ownerUid == null && claimUnowned) {
      final claimed = project.copyWith(ownerUid: ownerUid);
      await saveProject(claimed);
      return claimed;
    }
    return null;
  }

  /// Delete a project's local JSON file.
  static Future<void> deleteProject(
    String projectId, {
    String? ownerUid,
  }) async {
    final safeProjectId = _safeFileId(projectId);
    final previousSave = _saveQueues[safeProjectId] ?? Future<void>.value();
    final deletion = () async {
      try {
        await previousSave;
      } catch (_) {
        // Deletion still needs to remove any partial save artifacts.
      }
      final dir = await _projectsDir;
      final basePath = p.join(dir, '$safeProjectId.json');
      final candidates = [
        File(basePath),
        File('$basePath.tmp'),
        File('$basePath.bak'),
      ];
      var hasSnapshot = false;
      var verifiedOwnership = false;
      String? recordedOwnerUid;
      // Check every readable recovery copy before deleting anything. Even a
      // damaged nested timeline can still identify its owner at the top level.
      for (final candidate in candidates) {
        if (!await candidate.exists()) continue;
        hasSnapshot = true;
        Object? data;
        try {
          data = jsonDecode(await candidate.readAsString());
        } catch (_) {
          continue;
        }
        if (data is! Map) continue;
        final storedOwner = data['ownerUid'];
        if (storedOwner != null && storedOwner != ownerUid) {
          throw StateError('Cannot delete a project owned by another account.');
        }
        if (storedOwner is String) recordedOwnerUid ??= storedOwner;
        // Damage to an ID must never hide a still-readable foreign owner.
        if (data['id'] is String) verifiedOwnership = true;
      }
      if (hasSnapshot && !verifiedOwnership) {
        throw StateError('Cannot verify ownership of the damaged project.');
      }
      // Persist deletion intent before removing any recoverable snapshots.
      // A crash or disk error must not restore a deleted project from .bak.
      final tombstone = File(p.join(dir, '$safeProjectId.deleted'));
      await tombstone.writeAsString(
        jsonEncode({
          'projectId': projectId,
          'ownerUid': ownerUid ?? recordedOwnerUid,
          'deletedAt': DateTime.now().toUtc().toIso8601String(),
        }),
        flush: true,
      );
      for (final candidate in candidates) {
        if (await candidate.exists()) await candidate.delete();
      }
    }();
    _saveQueues[safeProjectId] = deletion;
    try {
      await deletion;
    } finally {
      if (identical(_saveQueues[safeProjectId], deletion)) {
        _saveQueues.remove(safeProjectId);
      }
    }
  }

  static Future<Set<String>> loadDeletedProjectIds(String ownerUid) async {
    final dir = await _projectsDir;
    final markers = await Directory(dir)
        .list()
        .where((entity) => entity is File && entity.path.endsWith('.deleted'))
        .cast<File>()
        .toList();
    final ids = <String>{};
    for (final marker in markers) {
      try {
        final data =
            jsonDecode(await marker.readAsString()) as Map<String, dynamic>;
        final projectId = data['projectId'] as String?;
        final markerOwner = data['ownerUid'] as String?;
        if (markerOwner == ownerUid &&
            projectId != null &&
            projectId.isNotEmpty) {
          ids.add(projectId);
        }
      } catch (_) {
        // A malformed marker cannot identify a safe remote deletion target.
      }
    }
    return ids;
  }

  static Future<void> clearProjectDeletion(String projectId) async {
    final dir = await _projectsDir;
    final tombstone = File(p.join(dir, '${_safeFileId(projectId)}.deleted'));
    if (await tombstone.exists()) await tombstone.delete();
  }

  static Future<Project> _readProjectFile(File file) async {
    final content = await file.readAsString();
    final data = jsonDecode(content) as Map<String, dynamic>;
    return parseIntactProjectSnapshot(() => Project.fromJson(data));
  }

  static Future<Project?> _readLatestProject(String basePath) async {
    if (await File(
      '${basePath.substring(0, basePath.length - 5)}.deleted',
    ).exists()) {
      return null;
    }
    Project? latest;
    for (final candidate in [
      File(basePath),
      File('$basePath.tmp'),
      File('$basePath.bak'),
    ]) {
      if (!await candidate.exists()) continue;
      try {
        final project = await _readProjectFile(candidate);
        final current = latest;
        if (current == null ||
            project.lastModifiedAt.isAfter(current.lastModifiedAt) ||
            (project.lastModifiedAt.isAtSameMomentAs(current.lastModifiedAt) &&
                (project.captionsModifiedAt.isAfter(
                      current.captionsModifiedAt,
                    ) ||
                    (project.captionsModifiedAt.isAtSameMomentAs(
                          current.captionsModifiedAt,
                        ) &&
                        (project.lastExportedAt ??
                                DateTime.fromMillisecondsSinceEpoch(0))
                            .isAfter(
                              current.lastExportedAt ??
                                  DateTime.fromMillisecondsSinceEpoch(0),
                            ))))) {
          latest = project;
        }
      } catch (_) {
        // A valid temporary or backup snapshot can still recover the project.
      }
    }
    return latest;
  }

  static String? _baseProjectPath(String candidatePath) {
    if (candidatePath.endsWith('.json')) return candidatePath;
    if (candidatePath.endsWith('.json.tmp') ||
        candidatePath.endsWith('.json.bak')) {
      return candidatePath.substring(0, candidatePath.length - 4);
    }
    return null;
  }

  static String _safeFileId(String projectId) {
    final safe = projectId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return safe.isEmpty ? 'project' : safe;
  }
}
