import 'package:caption_craft/core/theme/app_theme.dart';
import 'package:caption_craft/features/auth/providers/auth_provider.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/providers/editor_provider.dart';
import 'package:caption_craft/features/editor/screens/editor_screen.dart';
import 'package:caption_craft/features/editor/services/layout_templates.dart';
import 'package:caption_craft/features/editor/widgets/clip_color_label_sheet.dart';
import 'package:caption_craft/features/editor/widgets/framing_guides_sheet.dart';
import 'package:caption_craft/features/editor/widgets/layout_templates_sheet.dart';
import 'package:caption_craft/shared/models/project_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _duration = Duration(seconds: 6);

TimelineClip _video(String id, String track, String asset) => TimelineClip(
  id: id,
  trackId: track,
  type: TimelineTrackType.video,
  label: id == 'main' ? 'Interview' : 'Reaction',
  assetId: asset,
  startTime: Duration.zero,
  endTime: _duration,
  sourceDuration: _duration,
);

Project _project() {
  final timeline = EditorTimeline(
    canvasSettings: const CanvasSettings(
      aspectRatioPreset: CanvasAspectRatioPreset.ratio16x9,
    ),
    assets: [
      EditorAssetReference(
        id: 'main-asset',
        type: EditorAssetType.video,
        label: 'Interview',
        sourcePath: 'missing-main.mp4',
        metadata: const {'durationMs': 6000, 'width': 1920, 'height': 1080},
      ),
      EditorAssetReference(
        id: 'pip-asset',
        type: EditorAssetType.video,
        label: 'Reaction',
        sourcePath: 'missing-pip.mp4',
        metadata: const {'durationMs': 6000, 'width': 1080, 'height': 1920},
      ),
    ],
    tracks: [
      TimelineTrack(
        id: 'overlay',
        name: 'Overlay',
        type: TimelineTrackType.video,
        section: TimelineTrackSection.overlay,
        clips: [_video('pip', 'overlay', 'pip-asset')],
      ),
      TimelineTrack(
        id: 'base',
        name: 'Base',
        type: TimelineTrackType.video,
        section: TimelineTrackSection.baseVideo,
        clips: [_video('main', 'base', 'main-asset')],
      ),
    ],
  );
  return Project(
    id: 'layouts',
    name: 'Layouts',
    videoPath: 'missing-main.mp4',
    durationMs: _duration.inMilliseconds,
    subtitles: const [],
    timeline: timeline,
  )..cacheVideoAvailability(true);
}

void _failFfmpegKit(WidgetTester tester) {
  const methods = MethodChannel('flutter.arthenica.com/ffmpeg_kit');
  const events = MethodChannel('flutter.arthenica.com/ffmpeg_kit_event');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(events, (_) async => null);
  messenger.setMockMethodCallHandler(
    methods,
    (call) async => throw PlatformException(code: 'unavailable'),
  );
  addTearDown(() {
    messenger.setMockMethodCallHandler(events, null);
    messenger.setMockMethodCallHandler(methods, null);
  });
}

Future<void> _closeEditor(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(minutes: 1));
}

Future<ProviderContainer> _pumpEditor(WidgetTester tester) async {
  _failFfmpegKit(tester);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(() {
    tester.view.resetDevicePixelRatio();
    tester.view.resetPhysicalSize();
  });
  final container = ProviderContainer(
    overrides: [currentUserProvider.overrideWithValue(null)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        home: EditorScreen(project: _project()),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 650));
  return container;
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Opens the Arrange tools unless they are already showing.
Future<void> _openArrange(WidgetTester tester) async {
  if (find.byKey(const ValueKey('dock_tool_color_label')).evaluate().isEmpty) {
    await _tapKey(tester, 'dock_primary_arrange');
  }
}

TimelineClip _clip(ProviderContainer container, String id) => container
    .read(editorProvider)
    .timeline
    .tracks
    .expand((track) => track.clips)
    .firstWhere((clip) => clip.id == id);

void main() {
  testWidgets('Layout in the Transform tools arranges the selected clips side '
      'by side as one undoable edit', (tester) async {
    final container = await _pumpEditor(tester);
    container.read(editorProvider.notifier).selectClipIds(['main', 'pip']);
    await tester.pumpAndSettle();

    await _tapKey(tester, 'dock_primary_transform');
    await _tapKey(tester, 'dock_tool_layouts');
    expect(find.byType(LayoutTemplatesSheet), findsOneWidget);
    await _tapKey(tester, 'layout_apply');
    expect(find.byType(LayoutTemplatesSheet), findsNothing);

    final main = _clip(container, 'main');
    final pip = _clip(container, 'pip');
    expect(main.fitMode, ClipFitMode.contain);
    expect(main.transform.offsetX, lessThan(0));
    expect(pip.transform.offsetX, greaterThan(0));
    final pipRect = LayoutTemplates.renderedRect(
      transform: pip.transform,
      crop: pip.crop,
      fitMode: pip.fitMode,
      canvasAspect: 16 / 9,
      sourceAspect: 1080 / 1920,
      isBase: false,
    );
    expect(pipRect.left, closeTo(0.5, 0.01));
    expect(pipRect.width, closeTo(0.5, 0.01));
    expect(pipRect.height, closeTo(1, 0.01));
    expect(find.text('Arranged as Side by side'), findsOneWidget);

    container.read(editorProvider.notifier).undo();
    expect(_clip(container, 'main').transform.isIdentity, isTrue);
    expect(_clip(container, 'pip').transform.isIdentity, isTrue);
    expect(_clip(container, 'pip').crop.isIdentity, isTrue);
    expect(tester.takeException(), isNull);
    await _closeEditor(tester);
  });

  testWidgets('Layout with a single clip selected explains what to select', (
    tester,
  ) async {
    final container = await _pumpEditor(tester);
    container.read(editorProvider.notifier).selectClip('main');
    await tester.pumpAndSettle();

    await _tapKey(tester, 'dock_primary_transform');
    await tester.tap(find.byKey(const ValueKey('dock_tool_layouts')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(LayoutTemplatesSheet), findsNothing);
    expect(find.textContaining('Select 2 to 4'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _closeEditor(tester);
  });

  testWidgets('Guides in the Workspace tools turn on the centre cross live, '
      'and G hides and restores the guides without an undo step', (
    tester,
  ) async {
    final container = await _pumpEditor(tester);
    // New projects start with title/action safe on. (The overlay itself
    // is covered in framing_guides_test.dart; this preview has no media.)
    expect(
      container.read(editorProvider).timeline.canvasSettings.showSafeAreas,
      isTrue,
    );

    await _tapKey(tester, 'dock_primary_timeline');
    await _tapKey(tester, 'dock_primary_workspace');
    await _tapKey(tester, 'dock_tool_framing_guides');
    expect(find.byType(FramingGuidesSheet), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('guide_center')),
        matching: find.byType(Switch),
      ),
    );
    await tester.pumpAndSettle();
    final workspace = container.read(editorProvider).timeline.workspaceSettings;
    expect(workspace.showCenterCross, isTrue);
    expect(container.read(editorProvider).canUndo, isFalse);
    Navigator.of(tester.element(find.byType(FramingGuidesSheet))).pop();
    await tester.pumpAndSettle();

    // Phones only autofocus the shortcut region on desktop; focus it.
    final scaffold = find.descendant(
      of: find.byKey(const ValueKey('editor_keyboard_shortcut_focus')),
      matching: find.byType(Scaffold),
    );
    Focus.of(tester.element(scaffold)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.pumpAndSettle();
    var timeline = container.read(editorProvider).timeline;
    expect(timeline.workspaceSettings.showCenterCross, isFalse);
    expect(timeline.canvasSettings.showSafeAreas, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.pumpAndSettle();
    timeline = container.read(editorProvider).timeline;
    expect(timeline.workspaceSettings.showCenterCross, isTrue);
    expect(timeline.canvasSettings.showSafeAreas, isTrue);
    expect(container.read(editorProvider).canUndo, isFalse);
    expect(tester.takeException(), isNull);
    await _closeEditor(tester);
  });

  testWidgets('Label in the Arrange tools colours every selected clip as one '
      'undo step, and pasting attributes leaves labels alone', (tester) async {
    final container = await _pumpEditor(tester);
    final editor = container.read(editorProvider.notifier);
    editor.selectClipIds(['main', 'pip']);
    await tester.pumpAndSettle();

    await _tapKey(tester, 'dock_primary_arrange');
    await _tapKey(tester, 'dock_tool_color_label');
    expect(find.byType(ClipColorLabelSheet), findsOneWidget);
    await _tapKey(tester, 'color_label_red');
    expect(find.byType(ClipColorLabelSheet), findsNothing);
    expect(_clip(container, 'main').colorLabel, ClipColorLabel.red);
    expect(_clip(container, 'pip').colorLabel, ClipColorLabel.red);

    editor.undo();
    await tester.pumpAndSettle();
    expect(_clip(container, 'main').colorLabel, ClipColorLabel.none);
    expect(_clip(container, 'pip').colorLabel, ClipColorLabel.none);

    // Label only the main clip, copy its attributes onto the other.
    editor.selectClip('main');
    await tester.pumpAndSettle();
    await _openArrange(tester);
    await _tapKey(tester, 'dock_tool_color_label');
    await _tapKey(tester, 'color_label_teal');
    expect(_clip(container, 'main').colorLabel, ClipColorLabel.teal);
    await _openArrange(tester);
    await _tapKey(tester, 'dock_tool_copy_attrs');
    editor.selectClip('pip');
    await tester.pumpAndSettle();
    await _openArrange(tester);
    await _tapKey(tester, 'dock_tool_paste_attrs');
    expect(_clip(container, 'pip').colorLabel, ClipColorLabel.none);
    expect(tester.takeException(), isNull);
    await _closeEditor(tester);
  });
}
