import 'dart:io';

import 'package:caption_craft/app.dart';
import 'package:caption_craft/features/home/screens/home_screen.dart';
import 'package:caption_craft/main.dart' as startup;
import 'package:caption_craft/shared/models/project_model.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('unconfigured desktop platforms launch the local desktop library', () {
    for (final platform in TargetPlatform.values) {
      expect(
        startup.shouldLaunchLocalDesktop(
          platform: platform,
          firebaseConfigured: false,
        ),
        platform == TargetPlatform.windows ||
            platform == TargetPlatform.linux ||
            platform == TargetPlatform.macOS,
        reason: '$platform',
      );
      expect(
        startup.shouldLaunchLocalDesktop(
          platform: platform,
          firebaseConfigured: true,
        ),
        isFalse,
      );
    }
  });

  late Directory documentsDirectory;

  setUp(() async {
    await ProjectLocalStorage.waitForPendingSavesForTesting();
    documentsDirectory = await Directory.systemTemp.createTemp(
      'captioncraft_windows_startup_',
    );
    ProjectLocalStorage.setDocumentsDirectoryForTesting(documentsDirectory);
  });

  tearDown(() async {
    await ProjectLocalStorage.waitForPendingSavesForTesting();
    ProjectLocalStorage.setDocumentsDirectoryForTesting(null);
    if (await documentsDirectory.exists()) {
      await documentsDirectory.delete(recursive: true);
    }
  });

  testWidgets('Firebase startup failures render a recoverable app screen', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: CaptionCraftApp(
          launchMode: CaptionCraftLaunchMode.startupFailure,
        ),
      ),
    );

    expect(find.text('Account services are unavailable'), findsOneWidget);
    expect(find.textContaining('keep editing on this device'), findsOneWidget);

    // Local editing never depends on account services: the person can
    // continue into the on-device library instead of being stuck.
    await tester.tap(find.byKey(const ValueKey('startup_continue_offline')));
    for (var attempt = 0; attempt < 40; attempt++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('Your first frame starts here').evaluate().isNotEmpty) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('home_new_project')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Windows local mode opens an honest, usable project library', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1024, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const ProviderScope(
        child: CaptionCraftApp(launchMode: CaptionCraftLaunchMode.localDesktop),
      ),
    );
    for (var attempt = 0; attempt < 40; attempt++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('Your first frame starts here').evaluate().isNotEmpty) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }

    expect(find.text('Local creator'), findsOneWidget);
    expect(find.textContaining('LOCAL ONLY'), findsOneWidget);
    expect(find.byKey(const ValueKey('home_settings_button')), findsOneWidget);

    await tester.tap(find.byTooltip('About local desktop mode'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Local desktop mode'), findsOneWidget);
    expect(find.textContaining('Projects and autosaves stay'), findsOneWidget);

    await tester.tap(find.text('Got it'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Your first frame starts here'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // Pretending to be Linux on another host runs Linux-only plugins (the
  // D-Bus portal probe, XDG paths) that do not exist there, so this check
  // only runs on Linux hosts; Windows CI covers its own local mode above.
  testWidgets(
    'Linux local mode reaches the project library',
    skip: !Platform.isLinux,
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await tester.binding.setSurfaceSize(const Size(1024, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        const ProviderScope(
          child: CaptionCraftApp(
            launchMode: CaptionCraftLaunchMode.localDesktop,
          ),
        ),
      );
      for (var attempt = 0; attempt < 40; attempt++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('LINUX · LOCAL ONLY').evaluate().isNotEmpty) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      expect(find.text('Local creator'), findsOneWidget);
      expect(find.text('LINUX · LOCAL ONLY'), findsOneWidget);
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    },
  );
}
