// Visual review harness.
//
// Renders every primary screen and editor tool surface with the bundled
// fonts so designers and reviewers can inspect real layouts instead of the
// Ahem placeholder glyphs that golden tests use.
//
// Run with:
//   flutter test test/ui_review --dart-define=CAPTURE_UI=true
// Images are written to build/ui-review/<scene>.png. Without CAPTURE_UI the
// tests still pump every scene and fail on layout exceptions, which keeps the
// harness from rotting.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:caption_craft/app.dart';
import 'package:caption_craft/core/theme/app_theme.dart';
import 'package:caption_craft/features/profile/screens/profile_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:caption_craft/core/utils/api_key_vault.dart';
import 'package:caption_craft/features/auth/providers/auth_provider.dart';
import 'package:caption_craft/features/auth/screens/login_screen.dart';
import 'package:caption_craft/features/editor/models/subtitle_entry.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/providers/editor_provider.dart';
import 'package:caption_craft/features/editor/screens/editor_screen.dart';
import 'package:caption_craft/features/editor/services/timeline_range_removal.dart';
import 'package:caption_craft/features/editor/services/auto_reframe_planner.dart';
import 'package:caption_craft/features/editor/widgets/auto_reframe_sheet.dart';
import 'package:caption_craft/features/editor/widgets/speed_ramp_sheet.dart';
import 'package:caption_craft/features/editor/widgets/text_to_speech_sheet.dart';
import 'package:caption_craft/features/editor/widgets/translate_captions_sheet.dart';
import 'package:caption_craft/features/editor/widgets/export_dialog.dart';
import 'package:caption_craft/features/editor/widgets/remove_pauses_sheet.dart';
import 'package:caption_craft/features/home/screens/home_screen.dart';
import 'package:caption_craft/features/home/screens/processing_screen.dart';
import 'package:caption_craft/features/settings/screens/api_settings_screen.dart';
import 'package:caption_craft/shared/models/processing_state.dart';
import 'package:caption_craft/shared/models/project_model.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:caption_craft/features/editor/models/discover_models.dart';
import 'package:caption_craft/features/editor/providers/discover_provider.dart';
import 'package:caption_craft/features/editor/widgets/discover_sheet.dart';
import 'package:caption_craft/features/editor/widgets/source_media_dialog.dart';
import 'package:caption_craft/features/editor/screens/teleprompter_screen.dart';
import 'dart:convert';
import 'package:caption_craft/features/editor/widgets/asset_pack_download_panel.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../api_key_vault_test.dart' show MemoryVaultStorage;
import '../support/discover_fakes.dart';

const _capture = bool.fromEnvironment('CAPTURE_UI');
const _phone = Size(390, 844);

void main() {
  setUpAll(() async {
    if (!_capture) return;
    for (final font in {
      'Inter': 'assets/fonts/Inter-Variable.ttf',
      'Ahem': 'assets/fonts/Inter-Variable.ttf',
      'Roboto': 'assets/fonts/Roboto-Variable.ttf',
      'Space Mono': 'assets/fonts/SpaceMono-Regular.ttf',
      'SpaceMono': 'assets/fonts/SpaceMono-Regular.ttf',
      'Poppins': 'assets/fonts/Poppins-Regular.ttf',
      'Montserrat': 'assets/fonts/Montserrat-Variable.ttf',
      'Playfair Display': 'assets/fonts/PlayfairDisplay-Variable.ttf',
      'MaterialIcons': 'fonts/MaterialIcons-Regular.otf',
    }.entries) {
      final loader = FontLoader(font.key)..addFont(rootBundle.load(font.value));
      await loader.load();
    }
  });

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget home, {
    Size size = _phone,
    List<Override> overrides = const [],
  }) async {
    useViewSize(tester, size);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [currentUserProvider.overrideWithValue(null), ...overrides],
        child: RepaintBoundary(
          key: _rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkTheme,
            home: KeyedSubtree(key: UniqueKey(), child: home),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('login', (tester) async {
    await pumpScreen(tester, const LoginScreen());
    await shot(tester, 'login-phone');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -700));
    await tester.pump(const Duration(milliseconds: 300));
    await shot(tester, 'login-phone-scrolled');
    await pumpScreen(tester, const LoginScreen(), size: const Size(1280, 800));
    await shot(tester, 'login-desktop');
  });

  testWidgets('home', (tester) async {
    await pumpScreen(tester, HomeScreen(initialProjects: sampleProjects()));
    await shot(tester, 'home-phone');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -700));
    await tester.pump(const Duration(milliseconds: 300));
    await shot(tester, 'home-phone-scrolled');
    await pumpScreen(tester, const HomeScreen(initialProjects: []));
    await shot(tester, 'home-phone-empty');
    await pumpScreen(
      tester,
      HomeScreen(initialProjects: sampleProjects()),
      size: const Size(1280, 800),
    );
    await shot(tester, 'home-desktop');
  });

  testWidgets('profile', (tester) async {
    await pumpScreen(
      tester,
      const ProfileScreen(),
      overrides: [currentUserProvider.overrideWithValue(_FakeUser())],
    );
    await shot(tester, 'profile-phone');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -700));
    await tester.pump(const Duration(milliseconds: 300));
    await shot(tester, 'profile-phone-scrolled');
  });

  testWidgets('guest home and offline startup', (tester) async {
    await pumpScreen(
      tester,
      HomeScreen(
        initialProjects: sampleProjects().take(2).toList(),
        localOwnerUid: 'local',
        isGuest: true,
      ),
    );
    await shot(tester, 'home-guest-phone');
    useViewSize(tester, _phone);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        child: const RepaintBoundary(
          key: _rootKey2,
          child: CaptionCraftApp(
            launchMode: CaptionCraftLaunchMode.startupFailure,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await shot(tester, 'startup-failure-phone', key: _rootKey2);
  });

  testWidgets('connected services', (tester) async {
    final vault = ApiKeyVault(
      uid: 'local',
      cloud: false,
      storage: MemoryVaultStorage(),
    );
    await vault.initialize();
    await pumpScreen(tester, ApiSettingsScreen(vault: vault));
    await tester.pumpAndSettle();
    await shot(tester, 'services-phone');
  });

  testWidgets('processing', (tester) async {
    final progress = StreamController<ProcessingProgress>();
    addTearDown(progress.close);
    await pumpScreen(
      tester,
      ProcessingScreen(progressStream: progress.stream, onCancel: () {}),
    );
    progress.add(
      const ProcessingProgress(
        stage: ProcessingStage.transcribing,
        progress: 0.58,
        message: 'Recognizing speech…',
        currentChunk: 2,
        totalChunks: 5,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await shot(tester, 'processing-phone');
  });

  testWidgets('export dialog', (tester) async {
    useViewSize(tester, _phone);
    await tester.pumpWidget(
      RepaintBoundary(
        key: _rootKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: ExportDialog(onExport: (_) {}, hasWorkArea: true),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await shot(tester, 'export-dialog');
    await tester.tap(find.byKey(const ValueKey('export_customize')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.drag(
      find.byType(SingleChildScrollView).last,
      const Offset(0, -900),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await shot(tester, 'export-dialog-bottom');
  });

  testWidgets('remove pauses sheet', (tester) async {
    useViewSize(tester, _phone);
    await tester.pumpWidget(
      RepaintBoundary(
        key: _rootKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.darkTheme,
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Align(
              alignment: Alignment.bottomCenter,
              child: RemovePausesSheet(
                clipLabel: 'Interview take 3',
                detect: (_) async => const [
                  TimelineSpan(Duration(seconds: 1), Duration(seconds: 2)),
                  TimelineSpan(Duration(seconds: 5), Duration(seconds: 8)),
                  TimelineSpan(Duration(seconds: 9), Duration(seconds: 10)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 600));
    await shot(tester, 'editor-remove-pauses');
  });

  testWidgets('speed ramp sheet', (tester) async {
    useViewSize(tester, _phone);
    await tester.pumpWidget(
      RepaintBoundary(
        key: _rootKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.darkTheme,
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Align(
              alignment: Alignment.bottomCenter,
              child: SpeedRampSheet(
                clip: TimelineClip(
                  id: 'clip',
                  trackId: 'base',
                  type: TimelineTrackType.video,
                  label: 'Skate line',
                  startTime: Duration.zero,
                  endTime: const Duration(seconds: 6),
                  sourceDuration: const Duration(seconds: 6),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 600));
    await shot(tester, 'editor-speed-ramp');
  });

  testWidgets('translate captions sheet', (tester) async {
    useViewSize(tester, _phone);
    await tester.pumpWidget(
      RepaintBoundary(
        key: _rootKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.darkTheme,
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Align(
              alignment: Alignment.bottomCenter,
              child: TranslateCaptionsSheet(
                cueCount: 48,
                translate: (language, onProgress) async => const [],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 600));
    await shot(tester, 'editor-translate-captions');
  });

  testWidgets('text to speech sheet', (tester) async {
    useViewSize(tester, _phone);
    await tester.pumpWidget(
      RepaintBoundary(
        key: _rootKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.darkTheme,
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Align(
              alignment: Alignment.bottomCenter,
              child: TextToSpeechSheet(
                initialText:
                    'Three edits that make any vlog feel cinematic. '
                    'Number one: cut on the action.',
                placementLabel: 'at 00:04',
                synthesize: (text, voice, onProgress) async =>
                    (path: '', duration: Duration.zero),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 600));
    await shot(tester, 'editor-text-to-speech');
  });

  testWidgets('editor surfaces', (tester) async {
    final project = sampleProjects().first;
    final container = ProviderContainer(
      overrides: [currentUserProvider.overrideWithValue(null)],
    );
    addTearDown(container.dispose);
    useViewSize(tester, _phone);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: _rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkTheme,
            home: EditorScreen(project: project),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 650));
    await shot(tester, 'editor-empty-selection');

    Future<void> openCategory(String key, String name) async {
      final finder = find.byKey(ValueKey(key));
      if (finder.evaluate().isEmpty) return;
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pump(const Duration(milliseconds: 400));
      await shot(tester, name);
      final back = find.byKey(const ValueKey('dock_back'));
      if (back.evaluate().isNotEmpty) {
        await tester.tap(back.first);
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    Future<void> openSheet(String key, String name) async {
      final finder = find.byKey(ValueKey(key));
      expect(finder, findsOneWidget, reason: key);
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await shot(tester, name);
      tester.state<NavigatorState>(find.byType(Navigator).last).pop();
      await tester.pump(const Duration(milliseconds: 500));
    }

    await openSheet('dock_primary_media', 'editor-sheet-media');
    await openSheet('dock_primary_add_audio', 'editor-sheet-audio');
    for (final entry in const {
      'Music': 'editor-sheet-music',
      'Voiceover': 'editor-sheet-voiceover',
    }.entries) {
      await tester.tap(find.byKey(const ValueKey('dock_primary_add_audio')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text(entry.key));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      await shot(tester, entry.value);
      tester.state<NavigatorState>(find.byType(Navigator).last).pop();
      await tester.pump(const Duration(milliseconds: 600));
    }
    await openCategory('dock_primary_visual', 'editor-root-visual');
    await openCategory('dock_primary_timeline', 'editor-root-timeline');

    container.read(editorProvider.notifier)
      ..selectTrack('video_0')
      ..selectClip('clip_0');
    await tester.pump(const Duration(milliseconds: 300));
    await shot(tester, 'editor-clip-selected');
    for (final category in [
      'timing',
      'transform',
      'visual',
      'audio',
      'keyframe',
      'arrange',
    ]) {
      await openCategory('dock_primary_$category', 'editor-clip-$category');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('caption surfaces', (tester) async {
    final project = sampleProjects().first;
    final container = ProviderContainer(
      overrides: [currentUserProvider.overrideWithValue(null)],
    );
    addTearDown(container.dispose);
    useViewSize(tester, _phone);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: _rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkTheme,
            home: EditorScreen(project: project),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 650));
    final timeline = container.read(editorProvider).timeline;
    final cueTrack = timeline.tracks.firstWhere(
      (track) => track.type == TimelineTrackType.subtitle,
    );
    final cue = cueTrack.clips.first;
    container.read(editorProvider.notifier)
      ..selectTrack(cueTrack.id)
      ..selectClip(cue.id);
    await tester.pump(const Duration(milliseconds: 400));
    await shot(tester, 'captions-cue-selected');

    await tester.tap(find.byKey(const ValueKey('dock_primary_edit_caption')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const ValueKey('caption_edit_next')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.byKey(const ValueKey('caption_edit_text')),
      'Today we are trying something completely new on the channel',
    );
    await tester.pump(const Duration(milliseconds: 300));
    await shot(tester, 'captions-edit');
    await tester.tap(find.byKey(const ValueKey('caption_edit_done')));
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.byKey(const ValueKey('dock_primary_subtitles')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await shot(tester, 'captions-style-panel');
    for (final page in [2, 3, 4]) {
      await tester.drag(find.byType(ListView).last, const Offset(0, -520));
      await tester.pump(const Duration(milliseconds: 300));
      await shot(tester, 'captions-style-panel-$page');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('caption lab', (tester) async {
    final project = sampleProjects()[3];
    final container = ProviderContainer(
      overrides: [currentUserProvider.overrideWithValue(null)],
    );
    addTearDown(container.dispose);
    useViewSize(tester, _phone);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: _rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkTheme,
            home: EditorScreen(project: project),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 650));
    final lab = find.byKey(const ValueKey('dock_primary_studio'));
    await tester.ensureVisible(lab);
    await tester.tap(lab);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await shot(tester, 'lab-review');
    await tester.drag(find.byType(Scrollable).at(1), const Offset(0, -600));
    await tester.pump(const Duration(milliseconds: 300));
    await shot(tester, 'lab-review-2');
    for (final tab in ['Fix', 'Create']) {
      await tester.tap(find.text(tab).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await shot(tester, 'lab-${tab.toLowerCase()}');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('text clip editor', (tester) async {
    final project = sampleProjects()[2];
    final container = ProviderContainer(
      overrides: [currentUserProvider.overrideWithValue(null)],
    );
    addTearDown(container.dispose);
    useViewSize(tester, _phone);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: _rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkTheme,
            home: EditorScreen(project: project),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 650));
    final add = find.byKey(const ValueKey('dock_primary_add_text'));
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await shot(tester, 'text-add');
    await tester.tap(find.byKey(const ValueKey('text_editor_tab_style')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await shot(tester, 'text-style');
    await tester.drag(
      find.byKey(const PageStorageKey('text_editor_style_panel')),
      const Offset(0, -400),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await shot(tester, 'text-style-2');
    await tester.tap(find.byKey(const ValueKey('text_editor_tab_animation')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await shot(tester, 'text-animate');
    expect(tester.takeException(), isNull);
  });

  testWidgets('timeline trim modes', (tester) async {
    final project = sampleProjects()[2];
    final container = ProviderContainer(
      overrides: [currentUserProvider.overrideWithValue(null)],
    );
    addTearDown(container.dispose);
    useViewSize(tester, _phone);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: _rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkTheme,
            home: EditorScreen(project: project),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 650));
    final trimMode = find.byKey(const ValueKey('timeline_trim_mode'));
    await tester.ensureVisible(trimMode);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(trimMode);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await shot(tester, 'timeline-trim-modes');
    await tester.tap(find.byKey(const ValueKey('timeline_trim_mode_ripple')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final lane = find.byWidgetPredicate(
      (widget) =>
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith(
            'timeline_track_',
          ) &&
          widget is GestureDetector,
    );
    final label = tester.widget<GestureDetector>(lane.first);
    label.onTap?.call();
    await tester.pump();
    label.onTap?.call();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await shot(tester, 'timeline-track-menu');
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop editor', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final project = sampleProjects()[2];
      final container = ProviderContainer(
        overrides: [currentUserProvider.overrideWithValue(null)],
      );
      addTearDown(container.dispose);
      tester.view.devicePixelRatio = 1.5;
      tester.view.physicalSize = const Size(1440, 900) * 1.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: RepaintBoundary(
            key: _rootKey,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.darkTheme,
              home: EditorScreen(project: project),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 650));
      await shot(tester, 'desktop-editor');
      final timeline = container.read(editorProvider).timeline;
      final video = timeline.tracks
          .expand((track) => track.clips)
          .firstWhere((clip) => clip.type == TimelineTrackType.video);
      container.read(editorProvider.notifier)
        ..selectTrack(video.trackId)
        ..selectClip(video.id);
      await tester.pump(const Duration(milliseconds: 400));
      await shot(tester, 'desktop-editor-clip');
      final caption = timeline.tracks
          .expand((track) => track.clips)
          .firstWhere((clip) => clip.type == TimelineTrackType.subtitle);
      container.read(editorProvider.notifier)
        ..selectTrack(caption.trackId)
        ..selectClip(caption.id);
      await tester.pump(const Duration(milliseconds: 400));
      await shot(tester, 'desktop-editor-caption');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('elements and motion', (tester) async {
    final project = sampleProjects()[2];
    final container = ProviderContainer(
      overrides: [currentUserProvider.overrideWithValue(null)],
    );
    addTearDown(container.dispose);
    useViewSize(tester, _phone);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: _rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkTheme,
            home: EditorScreen(project: project),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 650));
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    final elements = find.byKey(const ValueKey('dock_primary_elements'));
    await tester.ensureVisible(elements);
    await tester.tap(elements);
    await settle();
    await shot(tester, 'elements');
    for (final nav in ['overlays', 'luts', 'background-videos', 'giphy']) {
      final tab = find.byKey(ValueKey('element-library-nav-$nav'));
      if (tab.evaluate().isEmpty) continue;
      await tester.ensureVisible(tab);
      await tester.tap(tab);
      await settle();
      await shot(tester, 'elements-$nav');
    }
    await tester.tapAt(const Offset(195, 40));
    await settle();
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    navigator.popUntil((route) => route.isFirst);
    await settle();

    final video = container
        .read(editorProvider)
        .timeline
        .tracks
        .expand((track) => track.clips)
        .firstWhere((clip) => clip.type == TimelineTrackType.video);
    container.read(editorProvider.notifier)
      ..selectTrack(video.trackId)
      ..selectClip(video.id);
    await settle();
    final animate = find.byKey(const ValueKey('dock_primary_animation'));
    await tester.ensureVisible(animate);
    await tester.tap(animate);
    await settle();
    await shot(tester, 'motion');
    await tester.tap(find.byKey(const ValueKey('motion_preset_gentlePush')));
    await settle();
    await tester.tap(find.byKey(const ValueKey('clip_animation_in_fade')));
    await settle();
    await tester.drag(
      find.byKey(const ValueKey('motion_preset_float')),
      const Offset(0, -450),
    );
    await settle();
    await shot(tester, 'motion-2');
    navigator.popUntil((route) => route.isFirst);
    await settle();

    final keyframe = find.byKey(const ValueKey('dock_primary_keyframe'));
    await tester.ensureVisible(keyframe);
    await tester.tap(keyframe);
    await settle();
    await shot(tester, 'keyframe-tools');
    await tester.tap(find.byKey(const ValueKey('dock_tool_graph')));
    await settle();
    await shot(tester, 'keyframe-graph');
    await tester.tap(find.byKey(const ValueKey('keyframe_graph_select_all')));
    await settle();
    await shot(tester, 'keyframe-graph-selected');
  });

  testWidgets('discover', (tester) async {
    final now = DateTime(2026, 12, 1, 10);
    final facade = FakeDiscoverFacade(
      initialItems: [
        fakeDownloadItem(
          id: 'beach',
          status: DiscoverDownloadStatus.downloading,
          now: now,
          receivedBytes: 3200000,
          totalBytes: 8400000,
        ),
        fakeDownloadItem(
          id: 'interview',
          status: DiscoverDownloadStatus.completed,
          now: now,
          localPath: '/tmp/interview.mp4',
          receivedBytes: 12000000,
          totalBytes: 12000000,
        ),
        fakeDownloadItem(
          id: 'broll',
          status: DiscoverDownloadStatus.failed,
          now: now,
          errorMessage: 'The server closed the connection.',
        ),
      ],
    );
    addTearDown(facade.dispose);
    await pumpScreen(
      tester,
      DiscoverSheet(
        browserControllerOverride: FakeDiscoverBrowser(),
        browserSurfaceBuilder: (_, _) => const ColoredBox(color: kBackground),
        onAddToTimeline: (_) async {},
      ),
      overrides: [discoverDownloadFacadeProvider.overrideWithValue(facade)],
    );
    await tester.pumpAndSettle();
    await shot(tester, 'discover-browser');
    await tester.tap(find.byKey(const ValueKey('discover-nav-youtube')));
    await tester.pumpAndSettle();
    await shot(tester, 'discover-youtube');
    await tester.enterText(
      find.byKey(const ValueKey('discover-youtube-url')),
      'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
    );
    await tester.tap(find.byKey(const ValueKey('discover-youtube-inspect')));
    await tester.pumpAndSettle();
    await shot(tester, 'discover-youtube-options');
    await tester.tap(find.byKey(const ValueKey('discover-nav-instagram')));
    await tester.pumpAndSettle();
    await shot(tester, 'discover-instagram');
    await tester.tap(find.byKey(const ValueKey('discover-nav-downloads')));
    await tester.pumpAndSettle();
    await shot(tester, 'discover-downloads');
  });

  testWidgets('visual and color', (tester) async {
    // The colour sheet asks for a cache folder for its proxy renders.
    final support = Directory.systemTemp.createTempSync('ui_review_support');
    addTearDown(() => support.deleteSync(recursive: true));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => support.path,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      ),
    );
    final project = sampleProjects()[2];
    final container = ProviderContainer(
      overrides: [currentUserProvider.overrideWithValue(null)],
    );
    addTearDown(container.dispose);
    useViewSize(tester, _phone);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: _rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkTheme,
            home: EditorScreen(project: project),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 650));
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    Future<void> tapKey(String key) async {
      final target = find.byKey(ValueKey(key));
      await tester.ensureVisible(target);
      await tester.tap(target);
      await settle();
    }

    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    final video = container
        .read(editorProvider)
        .timeline
        .tracks
        .expand((track) => track.clips)
        .firstWhere((clip) => clip.type == TimelineTrackType.video);
    container.read(editorProvider.notifier)
      ..selectTrack(video.trackId)
      ..selectClip(video.id);
    await settle();
    await tapKey('dock_primary_visual');
    await shot(tester, 'visual-tools');
    await tapKey('dock_tool_effect_stack');
    await shot(tester, 'effect-stack');
    navigator.popUntil((route) => route.isFirst);
    await settle();
    await tapKey('dock_primary_color');
    await shot(tester, 'color-tools');
    await tapKey('dock_tool_adjust');
    await tester.drag(find.byType(Slider).at(1), const Offset(70, 0));
    await settle();
    await shot(tester, 'color-adjust');
    double exposure() => container
        .read(editorProvider)
        .timeline
        .tracks
        .expand((track) => track.clips)
        .firstWhere((clip) => clip.id == video.id)
        .colorAdjustments
        .exposure;
    expect(exposure(), isNot(0));
    await tester.tap(find.byTooltip('Reset Exposure'));
    await settle();
    expect(exposure(), 0);
    expect(find.byTooltip('Reset Exposure'), findsNothing);
    await tester.drag(find.byType(Slider).at(1), const Offset(70, 0));
    await settle();
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -500));
    await settle();
    await shot(tester, 'color-adjust-2');
    for (final page in [3, 4, 5]) {
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -520));
      await settle();
      await shot(tester, 'color-adjust-$page');
    }
  });

  testWidgets('source media and teleprompter', (tester) async {
    final directory = Directory.systemTemp.createTempSync('ui_review_source');
    addTearDown(() => directory.deleteSync(recursive: true));
    final still = File('${directory.path}/still.png')
      ..writeAsBytesSync(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=',
        ),
      );
    await pumpScreen(
      tester,
      Scaffold(
        body: SourceMediaDialog(
          asset: EditorAssetReference(
            type: EditorAssetType.video,
            label: 'Interview A-cam',
            sourcePath: '${directory.path}/missing.mp4',
            metadata: const {'durationMs': 94000},
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
    await shot(tester, 'source-offline');
    await pumpScreen(
      tester,
      Scaffold(
        body: SourceMediaDialog(
          asset: EditorAssetReference(
            type: EditorAssetType.image,
            label: 'Product still',
            sourcePath: still.path,
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
    await shot(tester, 'source-still');

    await pumpScreen(
      tester,
      TeleprompterScreen(
        projectName: 'Product reel',
        entries: [
          for (final (i, text) in const [
            'Welcome back to the channel.',
            'Today we are trying the new camera rig on a real shoot.',
            'Let me show you the three settings that matter most.',
            'First, lock your exposure before you hit record.',
          ].indexed)
            SubtitleEntry(
              id: 't$i',
              text: text,
              startTime: Duration(seconds: i * 4),
              endTime: Duration(seconds: i * 4 + 3),
            ),
        ],
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await shot(tester, 'teleprompter');
  });

  testWidgets('asset pack panel', (tester) async {
    const base = AssetPackDownloadViewModel(
      packId: 'overlays',
      title: 'Overlays',
      description: 'Light leaks, film grain and dust for any edit.',
      stage: AssetPackPanelStage.available,
      version: '2026.11',
      assetCount: 148,
      downloadBytes: 412000000,
      temporarySpaceBytes: 980000000,
      icon: Icons.layers_outlined,
    );
    final states = {
      'available': base,
      'downloading': AssetPackDownloadViewModel(
        packId: base.packId,
        title: base.title,
        description: base.description,
        stage: AssetPackPanelStage.downloading,
        version: base.version,
        assetCount: base.assetCount,
        downloadBytes: base.downloadBytes,
        receivedBytes: 168000000,
        totalBytes: 412000000,
        partIndex: 1,
        partCount: 3,
        icon: base.icon,
      ),
      'failed': AssetPackDownloadViewModel(
        packId: base.packId,
        title: base.title,
        description: base.description,
        stage: AssetPackPanelStage.failed,
        version: base.version,
        errorMessage: 'The download was interrupted. Check your connection.',
        icon: base.icon,
      ),
    };
    for (final entry in states.entries) {
      await pumpScreen(
        tester,
        Scaffold(
          body: AssetPackDownloadPanel(
            model: entry.value,
            onDownload: () {},
            onStop: () {},
            onRetry: () {},
          ),
        ),
      );
      await shot(tester, 'asset-pack-${entry.key}');
    }
  });

  testWidgets('auto reframe', (tester) async {
    final project = sampleProjects()[2];
    final container = ProviderContainer(
      overrides: [currentUserProvider.overrideWithValue(null)],
    );
    addTearDown(container.dispose);
    useViewSize(tester, _phone);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: _rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkTheme,
            home: EditorScreen(project: project),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 650));
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    final video = container
        .read(editorProvider)
        .timeline
        .tracks
        .expand((track) => track.clips)
        .firstWhere((clip) => clip.type == TimelineTrackType.video);
    container.read(editorProvider.notifier)
      ..selectTrack(video.trackId)
      ..selectClip(video.id);
    await settle();
    final transform = find.byKey(const ValueKey('dock_primary_transform'));
    await tester.ensureVisible(transform);
    await tester.tap(transform);
    await settle();
    expect(find.byKey(const ValueKey('dock_tool_reframe')), findsOneWidget);
    await shot(tester, 'transform-tools');

    // A drawn stand-in for a video frame: a person right of centre.
    final frameBytes = await tester.runAsync(() async {
      const size = Size(640, 360);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF3B5B7A), Color(0xFFB98E6B)],
          ).createShader(Offset.zero & size),
      );
      canvas.drawRect(
        const Rect.fromLTWH(0, 250, 640, 110),
        Paint()..color = const Color(0xFF3E4A3A),
      );
      final person = Paint()..color = const Color(0xFF1C1F24);
      canvas.drawCircle(const Offset(400, 120), 30, person);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(362, 155, 76, 150),
          const Radius.circular(28),
        ),
        person,
      );
      final image = await recorder.endRecording().toImage(640, 360);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    });
    final frame = MemoryImage(frameBytes!);
    final pending = Completer<List<AutoReframeSample>>();
    Future<void> showSheet({AutoReframeTracker? track}) async {
      await pumpScreen(
        tester,
        Scaffold(
          backgroundColor: Colors.black,
          body: Align(
            alignment: Alignment.bottomCenter,
            child: AutoReframeSheet(
              clip: video,
              sourceAspect: 16 / 9,
              currentCanvas: CanvasAspectRatioPreset.original,
              frame: Future.value(frame),
              track: track,
              frameTimeLabel: 'Frame at 00:02.400 into the clip',
            ),
          ),
        ),
      );
      await tester.runAsync(
        () =>
            precacheImage(frame, tester.element(find.byType(AutoReframeSheet))),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    await showSheet(
      track: (_, onProgress) {
        onProgress(0.42);
        return pending.future;
      },
    );
    final box = find.byKey(const ValueKey('auto_reframe_box'));
    final gesture = await tester.startGesture(tester.getCenter(box));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(9, -1));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();
    await shot(tester, 'auto-reframe');

    final apply = find.byKey(const ValueKey('auto_reframe_apply'));
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('auto_reframe_progress')), findsOneWidget);
    await shot(tester, 'auto-reframe-tracking');
    // Left pending: completing it would pop the scene's only route.

    await showSheet();
    await tester.tap(
      find.byKey(const ValueKey('auto_reframe_target_ratio1x1')),
    );
    await tester.pump();
    await shot(tester, 'auto-reframe-square');
  });
}

final _rootKey = GlobalKey();

/// Sets real view metrics so MediaQuery reports the phone size; a surface
/// size alone leaves MediaQuery at the default 800x600 test window.
void useViewSize(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = size * 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

const _rootKey2 = GlobalObjectKey('root2');

Future<void> shot(WidgetTester tester, String name, {GlobalKey? key}) async {
  final error = tester.takeException();
  if (error is FlutterError && const bool.fromEnvironment('DEBUG_OVERFLOW')) {
    for (final object in tester.allRenderObjects) {
      if (object is RenderFlex &&
          object.toStringShort().contains('OVERFLOWING')) {
        final creator = object.debugCreator;
        debugPrint('OVERFLOW: ${object.toStringShort()} <- $creator');
      }
    }
  }
  if (error != null) {
    fail(
      'layout error in $name: '
      '${error is FlutterError ? error.toStringDeep() : error}',
    );
  }
  if (!_capture) return;
  final boundary =
      (key ?? _rootKey).currentContext!.findRenderObject()!
          as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory('build/ui-review').create(recursive: true);
    await File(
      'build/ui-review/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

List<Project> sampleProjects() {
  final now = DateTime.now();
  const names = [
    'Summer launch',
    'City stories',
    'Product reel',
    'Late night cut',
    'Travel diary',
  ];
  return List.generate(names.length, (index) {
    final duration = Duration(seconds: 42 + index * 37);
    final videoAsset = EditorAssetReference(
      id: 'asset_$index',
      type: EditorAssetType.video,
      label: 'Source ${index + 1}',
      sourcePath: 'sample_$index.mp4',
      metadata: {
        'durationMs': duration.inMilliseconds,
        'width': 1920,
        'height': 1080,
        'hasAudio': true,
        'frameRate': 30,
      },
    );
    final subtitles = List.generate(
      3 + index,
      (caption) => SubtitleEntry(
        id: 'subtitle_${index}_$caption',
        startTime: Duration(seconds: caption * 3),
        endTime: Duration(seconds: caption * 3 + 2),
        text: const [
          'Welcome back to the channel',
          'Today we are trying something new',
          'Let me show you how it works',
          'This part is my favourite',
          'Stay until the end',
          'See you in the next one',
          'Thanks for watching',
        ][caption % 7],
      ),
    );
    final timeline = EditorTimeline(
      assets: [videoAsset],
      tracks: [
        TimelineTrack(
          id: 'video_$index',
          name: 'Video 1',
          type: TimelineTrackType.video,
          section: TimelineTrackSection.baseVideo,
          clips: [
            TimelineClip(
              id: 'clip_$index',
              trackId: 'video_$index',
              type: TimelineTrackType.video,
              label: 'Source ${index + 1}',
              assetId: videoAsset.id,
              startTime: Duration.zero,
              endTime: duration,
            ),
          ],
        ),
      ],
    );
    final project = Project(
      id: 'project_$index',
      name: names[index],
      videoPath: 'sample_$index.mp4',
      durationMs: duration.inMilliseconds,
      subtitles: subtitles,
      timeline: timeline,
      isFavorite: index == 0 || index == 3,
      lastExportPath: index == 1 ? 'last_export.mp4' : null,
      createdAt: now.subtract(Duration(days: index + 1)),
      lastModifiedAt: now.subtract(Duration(hours: index * 9 + 1)),
    );
    project.cacheVideoAvailability(index != 4);
    return project;
  });
}

class _FakeUser implements User {
  @override
  String get uid => 'user-1';
  @override
  String? get displayName => 'Aadi Sharma';
  @override
  String? get email => 'creator@example.com';
  @override
  String? get photoURL => null;
  @override
  List<UserInfo> get providerData => const [];
  @override
  UserMetadata get metadata => UserMetadata(
    DateTime(2026, 7, 1).millisecondsSinceEpoch,
    DateTime(2026, 12, 1).millisecondsSinceEpoch,
  );
  @override
  bool get emailVerified => true;
  @override
  bool get isAnonymous => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
