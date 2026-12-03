import 'dart:io';

import 'package:caption_craft/core/constants/app_mode_constants.dart';
import 'package:caption_craft/core/utils/app_preferences.dart';
import 'package:caption_craft/shared/models/project_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;

  setUp(() async {
    await ProjectLocalStorage.waitForPendingSavesForTesting();
    directory = await Directory.systemTemp.createTemp('captioncraft_guest_');
    ProjectLocalStorage.setDocumentsDirectoryForTesting(directory);
  });

  tearDown(() async {
    await ProjectLocalStorage.waitForPendingSavesForTesting();
    ProjectLocalStorage.setDocumentsDirectoryForTesting(null);
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  Project project(String id, String owner) => Project(
    id: id,
    ownerUid: owner,
    name: 'Made as guest',
    videoPath: '/clip.mp4',
    durationMs: 1000,
  );

  test('guest projects move into an account explicitly', () async {
    await ProjectLocalStorage.saveProject(project('g1', localDesktopOwnerUid));

    final moved = await ProjectLocalStorage.transferOwnership(
      projectId: 'g1',
      fromOwnerUid: localDesktopOwnerUid,
      toOwnerUid: 'account-a',
    );

    expect(moved?.ownerUid, 'account-a');
    final account = await ProjectLocalStorage.loadProjects(
      ownerUid: 'account-a',
    );
    expect(account.map((p) => p.id), ['g1']);
    final guest = await ProjectLocalStorage.loadProjects(
      ownerUid: localDesktopOwnerUid,
    );
    expect(guest, isEmpty);
    // A stale backup must not resurrect the previous owner.
    final files = directory
        .listSync(recursive: true)
        .whereType<File>()
        .map((f) => f.path)
        .where((path) => path.endsWith('.bak'));
    expect(files, isEmpty);
  });

  test('ownership transfer refuses another account\'s project', () async {
    await ProjectLocalStorage.saveProject(project('a1', 'account-b'));

    final moved = await ProjectLocalStorage.transferOwnership(
      projectId: 'a1',
      fromOwnerUid: localDesktopOwnerUid,
      toOwnerUid: 'account-a',
    );

    expect(moved, isNull);
    expect(
      (await ProjectLocalStorage.loadProject('a1'))!.ownerUid,
      'account-b',
    );
  });

  test('guest mode preference persists and tolerates corruption', () async {
    final store = AppPreferencesStore(directory: () async => directory);
    expect(await store.read(), isEmpty);
    await store.write('guestMode', true);
    expect((await store.read())['guestMode'], isTrue);

    await File(
      '${directory.path}/app_preferences.json',
    ).writeAsString('{not json');
    expect(await store.read(), isEmpty);
    await store.write('guestMode', false);
    expect((await store.read())['guestMode'], isFalse);
  });
}
