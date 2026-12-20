import 'package:caption_craft/core/theme/app_theme.dart';
import 'package:caption_craft/features/auth/providers/auth_provider.dart';
import 'package:caption_craft/features/home/screens/home_screen.dart';
import 'package:caption_craft/shared/models/project_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Continue editing stays available while search filters the grid',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1180, 820);
      addTearDown(() {
        tester.view.resetDevicePixelRatio();
        tester.view.resetPhysicalSize();
      });

      final project = Project(
        id: 'visible-project',
        ownerUid: 'account-a',
        name: 'Visible cut',
        videoPath: '/visible.mp4',
        durationMs: 1000,
      )..cacheVideoAvailability(true);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [currentUserProvider.overrideWithValue(null)],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: HomeScreen(initialProjects: [project]),
          ),
        ),
      );
      await tester.pump();

      final continueCard = find.byKey(const ValueKey('home_continue_editing'));
      expect(continueCard, findsOneWidget);
      expect(
        find.descendant(of: continueCard, matching: find.text('Visible cut')),
        findsOneWidget,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Search projects'),
        'does not exist',
      );
      await tester.pump();
      // Continue editing always points at the latest project; search only
      // filters the library grid below it.
      expect(continueCard, findsOneWidget);
      expect(find.text('No matching cuts'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the top bar fits a narrow phone at a large text size', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [currentUserProvider.overrideWithValue(null)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const HomeScreen(initialProjects: []),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('home_settings_button')), findsOneWidget);
  });
}
