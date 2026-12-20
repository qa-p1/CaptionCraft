import 'dart:convert';
import 'dart:io';

import 'package:caption_craft/features/editor/models/subtitle_entry.dart';
import 'package:caption_craft/features/editor/models/subtitle_style_model.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/shared/models/project_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('project persistence', () {
    late Directory documentsDirectory;

    setUp(() async {
      documentsDirectory = await Directory.systemTemp.createTemp(
        'captioncraft_project_persistence_',
      );
      ProjectLocalStorage.setDocumentsDirectoryForTesting(documentsDirectory);
    });

    tearDown(() async {
      ProjectLocalStorage.setDocumentsDirectoryForTesting(null);
      if (await documentsDirectory.exists()) {
        await documentsDirectory.delete(recursive: true);
      }
    });

    test('deletion rejects a stale action from a different account', () async {
      final now = DateTime.utc(2026, 9, 9);
      final project = _project(
        captionText: 'Owned caption',
        lastModifiedAt: now,
        captionsModifiedAt: now,
      ).copyWith(ownerUid: 'alice');
      await ProjectLocalStorage.saveProject(project);
      await expectLater(
        ProjectLocalStorage.deleteProject(project.id, ownerUid: 'bob'),
        throwsStateError,
      );
      expect(
        (await ProjectLocalStorage.loadProject(project.id))!.ownerUid,
        'alice',
      );
      expect(await ProjectLocalStorage.loadDeletedProjectIds('bob'), isEmpty);
    });

    test(
      'a deleted project cannot reappear from a leftover recovery file',
      () async {
        final now = DateTime.utc(2026, 9, 9);
        final project = _project(
          captionText: 'Deleted caption',
          lastModifiedAt: now,
          captionsModifiedAt: now,
        ).copyWith(ownerUid: 'alice');
        await ProjectLocalStorage.saveProject(project);
        await ProjectLocalStorage.deleteProject(project.id, ownerUid: 'alice');
        await expectLater(
          ProjectLocalStorage.saveProject(project),
          throwsStateError,
        );
        final backup = File(
          p.join(
            documentsDirectory.path,
            'caption_craft_projects',
            '${project.id}.json.bak',
          ),
        );
        await backup.writeAsString(jsonEncode(project.toJson()));
        expect(await ProjectLocalStorage.loadProject(project.id), isNull);
        expect(
          await ProjectLocalStorage.loadProjects(ownerUid: 'alice'),
          isEmpty,
        );
        expect(
          await ProjectLocalStorage.loadDeletedProjectIds('alice'),
          contains(project.id),
        );
      },
    );

    test(
      'saves and retrieves the latest timeline and captions locally',
      () async {
        final createdAt = DateTime.utc(2026, 7, 29, 8);
        final initial = _project(
          captionText: 'Initial caption',
          lastModifiedAt: createdAt,
          captionsModifiedAt: createdAt,
        );
        await ProjectLocalStorage.saveProject(initial);

        final updatedAt = createdAt.add(const Duration(minutes: 3));
        final updated = _project(
          captionText: 'Locally persisted caption',
          lastModifiedAt: updatedAt,
          captionsModifiedAt: updatedAt,
          showGrid: true,
        );
        await ProjectLocalStorage.saveProject(updated);

        final restored = await ProjectLocalStorage.loadProject(initial.id);
        final library = await ProjectLocalStorage.loadProjects();

        expect(restored, isNotNull);
        expect(restored!.subtitles.single.text, 'Locally persisted caption');
        expect(restored.timeline.canvasSettings.showGrid, isTrue);
        expect(
          restored.timeline.subtitleEntries.single.text,
          restored.subtitles.single.text,
        );
        expect(restored.lastModifiedAt, updatedAt);
        expect(restored.captionsModifiedAt, updatedAt);
        expect(library.map((project) => project.id), contains(initial.id));
        expect(
          library.single.subtitles.single.text,
          'Locally persisted caption',
        );
      },
    );

    test(
      'does not let a stale asynchronous save replace newer progress',
      () async {
        final newerAt = DateTime.utc(2026, 7, 29, 10);
        final newer = _project(
          captionText: 'Newest caption',
          lastModifiedAt: newerAt,
          captionsModifiedAt: newerAt,
          showGrid: true,
        );
        final stale = _project(
          captionText: 'Stale caption',
          lastModifiedAt: newerAt.subtract(const Duration(minutes: 5)),
          captionsModifiedAt: newerAt.subtract(const Duration(minutes: 5)),
        );

        await ProjectLocalStorage.saveProject(newer);
        await ProjectLocalStorage.saveProject(stale);

        final restored = await ProjectLocalStorage.loadProject(newer.id);
        expect(restored!.subtitles.single.text, 'Newest caption');
        expect(restored.timeline.canvasSettings.showGrid, isTrue);
        expect(restored.lastModifiedAt, newerAt);
      },
    );

    test('recovers the newest valid atomic-save candidate', () async {
      final initialAt = DateTime.utc(2026, 7, 29, 11);
      final initial = _project(
        captionText: 'Committed caption',
        lastModifiedAt: initialAt,
        captionsModifiedAt: initialAt,
      );
      await ProjectLocalStorage.saveProject(initial);

      final recoveredAt = initialAt.add(const Duration(minutes: 1));
      final recovered = _project(
        captionText: 'Recovered caption',
        lastModifiedAt: recoveredAt,
        captionsModifiedAt: recoveredAt,
      );
      final temporaryFile = File(
        p.join(
          documentsDirectory.path,
          'caption_craft_projects',
          '${initial.id}.json.tmp',
        ),
      );
      await temporaryFile.writeAsString(
        jsonEncode(recovered.toJson()),
        flush: true,
      );

      final restored = await ProjectLocalStorage.loadProject(initial.id);
      final library = await ProjectLocalStorage.loadProjects();

      expect(restored!.subtitles.single.text, 'Recovered caption');
      expect(restored.lastModifiedAt, recoveredAt);
      expect(library.single.subtitles.single.text, 'Recovered caption');
    });

    for (final damage in [
      'clip',
      'keyframe',
      'effect',
      'mask point',
      'mask tracking',
      'curve point',
      'LUT',
      'effect parameters',
      'caption',
      'future',
    ]) {
      test('recovers intact backup after nested $damage damage', () async {
        final initialAt = DateTime.utc(2026, 7, 29, 11);
        final initial = _project(
          captionText: 'Intact caption',
          lastModifiedAt: initialAt,
          captionsModifiedAt: initialAt,
        );
        await ProjectLocalStorage.saveProject(initial);
        final path = p.join(
          documentsDirectory.path,
          'caption_craft_projects',
          '${initial.id}.json',
        );
        await File(path).copy('$path.bak');
        final damaged =
            jsonDecode(jsonEncode(initial.toJson())) as Map<String, dynamic>;
        damaged['lastModifiedAt'] = initialAt
            .add(const Duration(minutes: 1))
            .toIso8601String();
        final timeline = damaged['timeline'] as Map<String, dynamic>;
        final track =
            (timeline['tracks'] as List).first as Map<String, dynamic>;
        final clip = (track['clips'] as List).first as Map<String, dynamic>;
        switch (damage) {
          case 'clip':
            clip['endTimeMs'] = clip['startTimeMs'];
          case 'keyframe':
            clip['keyframes'] = [
              {'timeMs': 0, 'property': 'opacity', 'value': 'damaged'},
            ];
          case 'effect':
            clip['effectStack'] = {
              'effects': ['damaged'],
            };
          case 'mask point':
          case 'mask tracking':
            clip['effectStack'] = {
              'effects': [
                {
                  'type': 'gaussianBlur',
                  'mask': {
                    damage == 'mask point' ? 'points' : 'trackingKeyframes': [
                      'damaged',
                    ],
                  },
                },
              ],
            };
          case 'curve point':
            (clip['colorAdjustments'] as Map)['rgbCurve'] = {
              'points': [
                {'input': 0, 'output': 0},
                'damaged',
                {'input': 1, 'output': 1},
              ],
            };
          case 'LUT':
            (timeline['colorManagement'] as Map)['luts'] = ['damaged'];
          case 'effect parameters':
            clip['effectStack'] = {
              'effects': [
                {'type': 'gaussianBlur', 'parameters': 'damaged'},
              ],
            };
          case 'caption':
            (damaged['subtitles'] as List).add('damaged');
          case 'future':
            timeline['schemaVersion'] = EditorTimeline.currentSchemaVersion + 1;
        }
        await File(path).writeAsString(jsonEncode(damaged), flush: true);

        final recovered = await ProjectLocalStorage.loadProject(initial.id);
        expect(recovered, isNotNull);
        expect(recovered!.lastModifiedAt, initialAt);
        expect(
          recovered.timeline.tracks.expand((track) => track.clips).length,
          initial.timeline.tracks.expand((track) => track.clips).length,
        );
        await ProjectLocalStorage.saveProject(
          recovered.copyWith(
            name: 'Recovered edit',
            lastModifiedAt: initialAt.add(const Duration(minutes: 2)),
          ),
        );
        final backup = Project.fromJson(
          jsonDecode(await File('$path.bak').readAsString())
              as Map<String, dynamic>,
        );
        expect(
          backup.timeline.tracks.expand((track) => track.clips).length,
          initial.timeline.tracks.expand((track) => track.clips).length,
        );
        expect(backup.subtitles.single.text, 'Intact caption');
        expect(
          (await ProjectLocalStorage.loadProject(initial.id))!.name,
          'Recovered edit',
        );
      });
    }

    test(
      'loads legacy nested effects with numeric strings and omitted lists',
      () async {
        final at = DateTime.utc(2026, 7, 29, 11);
        final initial = _project(
          captionText: 'Legacy caption',
          lastModifiedAt: at,
          captionsModifiedAt: at,
        );
        await ProjectLocalStorage.saveProject(initial);
        final data = initial.toJson();
        final clip =
            (((data['timeline'] as Map)['tracks'] as List).first['clips']
                        as List)
                    .first
                as Map;
        clip['effectStack'] = {
          'effects': [
            {
              'type': 'gaussianBlur',
              'intensity': '0.75',
              'parameters': {'radius': '12'},
              'mask': {'x': '0.2', 'width': '0.5'},
              'keyframes': [
                {'parameter': 'radius', 'timeMs': '250', 'value': '20'},
              ],
            },
          ],
        };
        (clip['colorAdjustments'] as Map)['rgbCurve'] = {
          'points': [
            {'input': '0', 'output': '0'},
            {'input': '1', 'output': '0.9'},
          ],
        };
        final path = p.join(
          documentsDirectory.path,
          'caption_craft_projects',
          '${initial.id}.json',
        );
        await File(path).writeAsString(jsonEncode(data));
        final restored = (await ProjectLocalStorage.loadProject(initial.id))!;
        final restoredClip = restored.timeline.tracks.first.clips.first;
        final effect = restoredClip.effectStack.effects.single;
        expect(effect.intensity, 0.75);
        expect(effect.mask!.x, 0.2);
        expect(effect.mask!.trackingKeyframes, isEmpty);
        expect(effect.keyframes.single.time, const Duration(milliseconds: 250));
        expect(effect.keyframes.single.value, 20);
        expect(restoredClip.colorAdjustments.rgbCurve.points.last.output, 0.9);
      },
    );

    test('preserves damaged-only files instead of overwriting them', () async {
      final initialAt = DateTime.utc(2026, 7, 29, 11);
      final project = _project(
        captionText: 'Caption',
        lastModifiedAt: initialAt,
        captionsModifiedAt: initialAt,
      );
      await ProjectLocalStorage.saveProject(project);
      final path = p.join(
        documentsDirectory.path,
        'caption_craft_projects',
        '${project.id}.json',
      );
      final damaged = project.toJson();
      damaged['timeline'] = {
        'tracks': ['damaged'],
      };
      final content = jsonEncode(damaged);
      await File(path).writeAsString(content, flush: true);
      expect(await ProjectLocalStorage.loadProject(project.id), isNull);
      await expectLater(
        ProjectLocalStorage.saveProject(project),
        throwsStateError,
      );
      expect(await File(path).readAsString(), content);
    });

    test(
      'delete preserves another account project and every recovery copy',
      () async {
        final at = DateTime.utc(2026, 7, 29, 11);
        final project = _project(
          captionText: 'Owned caption',
          lastModifiedAt: at,
          captionsModifiedAt: at,
        ).copyWith(ownerUid: 'account-a');
        await ProjectLocalStorage.saveProject(project);
        final path = p.join(
          documentsDirectory.path,
          'caption_craft_projects',
          '${project.id}.json',
        );
        await File(path).copy('$path.bak');
        await File(path).copy('$path.tmp');
        await expectLater(
          ProjectLocalStorage.deleteProject(project.id, ownerUid: 'account-b'),
          throwsStateError,
        );
        await expectLater(
          ProjectLocalStorage.deleteProject(project.id),
          throwsStateError,
        );
        for (final suffix in ['', '.bak', '.tmp']) {
          expect(await File('$path$suffix').exists(), isTrue);
        }
        expect(
          await ProjectLocalStorage.loadDeletedProjectIds('account-b'),
          isEmpty,
        );
        expect(
          (await ProjectLocalStorage.loadProject(
            project.id,
            ownerUid: 'account-a',
          ))!.subtitles.single.text,
          'Owned caption',
        );
        await ProjectLocalStorage.deleteProject(
          project.id,
          ownerUid: 'account-a',
        );
        for (final suffix in ['', '.bak', '.tmp']) {
          expect(await File('$path$suffix').exists(), isFalse);
        }
        expect(
          await ProjectLocalStorage.loadDeletedProjectIds('account-a'),
          contains(project.id),
        );
      },
    );

    test(
      'delete checks backup ownership before removing a colliding primary',
      () async {
        final at = DateTime.utc(2026, 7, 29, 11);
        final project = _project(
          captionText: 'Owned caption',
          lastModifiedAt: at,
          captionsModifiedAt: at,
        ).copyWith(ownerUid: 'account-a');
        await ProjectLocalStorage.saveProject(project);
        final path = p.join(
          documentsDirectory.path,
          'caption_craft_projects',
          '${project.id}.json',
        );
        await File(path).copy('$path.bak');
        await File(path).writeAsString(
          jsonEncode(project.copyWith(ownerUid: 'account-b').toJson()),
        );
        await expectLater(
          ProjectLocalStorage.deleteProject(project.id, ownerUid: 'account-b'),
          throwsStateError,
        );
        expect(await File(path).exists(), isTrue);
        expect(await File('$path.bak').exists(), isTrue);
        expect(
          await ProjectLocalStorage.loadDeletedProjectIds('account-b'),
          isEmpty,
        );
      },
    );

    test(
      'delete preserves a foreign backup with damaged ID metadata',
      () async {
        final at = DateTime.utc(2026, 7, 29, 11);
        final project = _project(
          captionText: 'Caller caption',
          lastModifiedAt: at,
          captionsModifiedAt: at,
        ).copyWith(ownerUid: 'account-b');
        await ProjectLocalStorage.saveProject(project);
        final path = p.join(
          documentsDirectory.path,
          'caption_craft_projects',
          '${project.id}.json',
        );
        final foreignBackup = project.copyWith(ownerUid: 'account-a').toJson()
          ..remove('id');
        await File('$path.bak').writeAsString(jsonEncode(foreignBackup));
        await expectLater(
          ProjectLocalStorage.deleteProject(project.id, ownerUid: 'account-b'),
          throwsStateError,
        );
        expect(await File(path).exists(), isTrue);
        expect(await File('$path.bak').exists(), isTrue);
        expect(
          await ProjectLocalStorage.loadDeletedProjectIds('account-b'),
          isEmpty,
        );
      },
    );

    test(
      'continues loading intact legacy projects with absent optional fields',
      () async {
        final dir = Directory(
          p.join(documentsDirectory.path, 'caption_craft_projects'),
        );
        await dir.create(recursive: true);
        await File(p.join(dir.path, 'legacy.json')).writeAsString(
          jsonEncode({
            'id': 'legacy',
            'videoPath': '/media/legacy.mp4',
            'durationMs': 5000,
            'subtitles': [],
            'createdAt': '2026-07-29T11:00:00Z',
            'lastModifiedAt': '2026-07-29T11:00:00Z',
          }),
        );
        final restored = await ProjectLocalStorage.loadProject('legacy');
        expect(restored, isNotNull);
        expect(restored!.timeline.visualMediaClips, hasLength(1));
      },
    );
  });

  group('local and database reconciliation', () {
    test('Firestore payload round-trips captions and caption metadata', () {
      final modifiedAt = DateTime.utc(2026, 7, 29, 12);
      final project = _project(
        captionText: 'Database caption',
        lastModifiedAt: modifiedAt,
        captionsModifiedAt: modifiedAt,
      );

      final payload = project.toFirestore();
      final restored = Project.fromFirestore(payload);

      expect(payload['captionCount'], 1);
      expect(payload['subtitles'], isA<List<dynamic>>());
      expect(restored.subtitles.single.text, 'Database caption');
      expect(restored.timeline.subtitleEntries.single.text, 'Database caption');
      expect(restored.captionsModifiedAt.isAtSameMomentAs(modifiedAt), isTrue);
    });

    test('keeps local progress while accepting newer database captions', () {
      final baseAt = DateTime.utc(2026, 7, 29, 13);
      final local = _project(
        captionText: 'Older local caption',
        lastModifiedAt: baseAt.add(const Duration(minutes: 4)),
        captionsModifiedAt: baseAt,
        showGrid: true,
      );
      final remote = _project(
        captionText: 'Newer database caption',
        lastModifiedAt: baseAt.add(const Duration(minutes: 2)),
        captionsModifiedAt: baseAt.add(const Duration(minutes: 3)),
      );

      final merged = Project.mergePersistedCopies(local: local, remote: remote);

      expect(merged.timeline.canvasSettings.showGrid, isTrue);
      expect(merged.subtitles.single.text, 'Newer database caption');
      expect(
        merged.timeline.subtitleEntries.single.text,
        'Newer database caption',
      );
      expect(merged.lastModifiedAt, local.lastModifiedAt);
      expect(merged.captionsModifiedAt, remote.captionsModifiedAt);
    });

    test('missing creation times follow the modification time', () {
      final modifiedAt = DateTime.utc(2026, 7, 29, 15);
      final project = Project.fromFirestore({
        'id': 'partial-cloud-project',
        'name': 'Partial cloud project',
        'lastModifiedAt': modifiedAt,
        'durationMs': 5000,
      });

      expect(project.createdAt.isAtSameMomentAs(modifiedAt), isTrue);
      expect(project.lastModifiedAt.isAtSameMomentAs(modifiedAt), isTrue);
      expect(project.durationMs, 5000);

      final local = Project.fromJson({
        'id': 'partial-local-project',
        'name': 'Partial local project',
        'videoPath': '',
        'durationMs': 0,
        'lastModifiedAt': modifiedAt.toIso8601String(),
      });
      expect(local.createdAt.isAtSameMomentAs(modifiedAt), isTrue);
      expect(local.captionsModifiedAt.isAtSameMomentAs(modifiedAt), isTrue);
    });
  });
}

Project _project({
  required String captionText,
  required DateTime lastModifiedAt,
  required DateTime captionsModifiedAt,
  bool showGrid = false,
}) {
  final caption = SubtitleEntry(
    id: 'caption_1',
    startTime: const Duration(milliseconds: 250),
    endTime: const Duration(milliseconds: 2250),
    text: captionText,
  );
  const style = SubtitleStyleModel(fontSize: 12, textColor: Color(0xFFFFFFFF));
  final timeline =
      EditorTimeline(
        canvasSettings: CanvasSettings(showGrid: showGrid),
      ).syncLegacySubtitles(
        subtitles: [caption],
        globalStyle: style,
        videoPath: '/media/source.mp4',
        durationMs: 5000,
      );

  return Project(
    id: 'project_1',
    name: 'Persistence test',
    videoPath: '/media/source.mp4',
    durationMs: 5000,
    subtitles: [caption],
    timeline: timeline,
    globalStyle: style,
    createdAt: DateTime.utc(2026, 7, 29, 7),
    lastModifiedAt: lastModifiedAt,
    captionsModifiedAt: captionsModifiedAt,
  );
}
