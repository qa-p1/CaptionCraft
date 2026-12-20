import 'dart:convert';
import 'dart:io';

import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/shared/models/project_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory directory;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'captioncraft_export_history_',
    );
    ProjectLocalStorage.setDocumentsDirectoryForTesting(directory);
  });
  tearDown(() async {
    await ProjectLocalStorage.waitForPendingSavesForTesting();
    ProjectLocalStorage.setDocumentsDirectoryForTesting(null);
    await directory.delete(recursive: true);
  });

  Project snapshot(DateTime revision, {bool withOverlay = false}) => Project(
    id: 'export-project',
    ownerUid: 'owner',
    name: 'Export project',
    videoPath: '',
    durationMs: 1000,
    lastModifiedAt: revision,
    captionsModifiedAt: revision,
    timeline: EditorTimeline(
      tracks: [
        TimelineTrack(
          id: 'text',
          name: 'Text',
          type: TimelineTrackType.text,
          section: TimelineTrackSection.textSubtitle,
          clips: [
            if (withOverlay)
              TimelineClip(
                id: 'new-overlay',
                trackId: 'text',
                type: TimelineTrackType.text,
                label: 'Keep',
                text: 'Keep',
                startTime: Duration.zero,
                endTime: const Duration(seconds: 1),
              ),
          ],
        ),
      ],
    ),
  );

  test(
    'export history preserves newer edits and rejects a queued old snapshot',
    () async {
      final captured = snapshot(DateTime.utc(2026, 10, 3));
      final newer = snapshot(
        captured.lastModifiedAt.add(const Duration(minutes: 1)),
        withOverlay: true,
      );
      await ProjectLocalStorage.saveProject(captured);
      await ProjectLocalStorage.saveProject(newer);
      await ProjectLocalStorage.recordExport(
        renderedProject: captured,
        outputPath: '/exports/final.mp4',
      );
      await ProjectLocalStorage.saveProject(captured);
      var restored = (await ProjectLocalStorage.loadProject(
        captured.id,
        ownerUid: 'owner',
      ))!;
      expect(
        restored.timeline.tracks.expand((track) => track.clips).single.id,
        'new-overlay',
      );
      expect(restored.lastModifiedAt, newer.lastModifiedAt);
      expect(restored.captionsModifiedAt, newer.captionsModifiedAt);
      expect(restored.lastExportPath, '/exports/final.mp4');
      expect(restored.lastExportedAt, isNotNull);
      // An editor snapshot captured before completion must retain export history.
      await ProjectLocalStorage.saveProject(
        newer.copyWith(
          lastModifiedAt: newer.lastModifiedAt.add(const Duration(minutes: 1)),
        ),
      );
      restored = (await ProjectLocalStorage.loadProject(captured.id))!;
      expect(restored.lastExportPath, '/exports/final.mp4');
      expect(
        Project.fromFirestore(restored.toFirestore()).lastExportedAt,
        restored.lastExportedAt,
      );
    },
  );

  test(
    'recovery selects newer export metadata when document clocks tie',
    () async {
      final original = snapshot(DateTime.utc(2026, 10, 3));
      await ProjectLocalStorage.saveProject(original);
      final latest = original.copyWith(
        lastExportPath: '/exports/recovered.mp4',
        lastExportedAt: DateTime.utc(2026, 10, 3, 1),
      );
      final primary = p.join(
        directory.path,
        'caption_craft_projects',
        '${original.id}.json',
      );
      await File('$primary.tmp').writeAsString(jsonEncode(latest.toJson()));
      expect(
        (await ProjectLocalStorage.loadProject(original.id))!.lastExportPath,
        '/exports/recovered.mp4',
      );
    },
  );

  test('export metadata cannot overwrite another owner', () async {
    final original = snapshot(DateTime.utc(2026, 10, 3));
    await ProjectLocalStorage.saveProject(original);
    await expectLater(
      ProjectLocalStorage.recordExport(
        renderedProject: original.copyWith(ownerUid: 'foreign'),
        outputPath: '/exports/foreign.mp4',
      ),
      throwsStateError,
    );
    expect(
      (await ProjectLocalStorage.loadProject(
        original.id,
        ownerUid: 'owner',
      ))!.lastExportPath,
      isNull,
    );
  });

  test('export completion cannot recreate a deleted project', () async {
    final captured = snapshot(DateTime.utc(2026, 10, 3));
    await ProjectLocalStorage.saveProject(captured);
    await ProjectLocalStorage.deleteProject(captured.id, ownerUid: 'owner');
    await expectLater(
      ProjectLocalStorage.recordExport(
        renderedProject: captured,
        outputPath: '/exports/late.mp4',
      ),
      throwsStateError,
    );
    expect(await ProjectLocalStorage.loadProject(captured.id), isNull);
    expect(
      await ProjectLocalStorage.loadDeletedProjectIds('owner'),
      contains(captured.id),
    );
  });
}
