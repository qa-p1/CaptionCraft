import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:caption_craft/core/utils/timeline_preview_composite_service.dart';
import 'package:caption_craft/features/editor/models/editor_effect_models.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/providers/editor_provider.dart';
import 'package:caption_craft/features/editor/providers/playback_provider.dart';
import 'package:caption_craft/features/editor/widgets/video_preview_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final effects = <String, EditorEffect>{
    'glow': EditorEffect(type: EditorEffectType.glow),
    'partial intensity': EditorEffect(
      type: EditorEffectType.gaussianBlur,
      intensity: 0.5,
    ),
    'masked effect': EditorEffect(
      type: EditorEffectType.gaussianBlur,
      mask: const EditorEffectMask(),
    ),
  };
  for (final entry in effects.entries) {
    testWidgets('project ${entry.key} keeps one animated media owner', (
      tester,
    ) async {
      final directory = Directory.systemTemp.createTempSync('cc_ownership_');
      final gif = File('${directory.path}/fixture.gif')
        ..writeAsBytesSync(
          base64Decode(
            'R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7',
          ),
        );
      addTearDown(() => directory.deleteSync(recursive: true));
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final clip = TimelineClip(
        id: 'gif',
        trackId: 'base',
        type: TimelineTrackType.gif,
        label: 'GIF',
        assetId: 'asset',
        startTime: Duration.zero,
        endTime: const Duration(seconds: 3),
      );
      container
          .read(editorProvider.notifier)
          .loadProject(
            videoPath: '',
            projectId: 'ownership',
            projectName: 'Ownership',
            timeline: EditorTimeline(
              assets: [
                EditorAssetReference(
                  id: 'asset',
                  type: EditorAssetType.gif,
                  label: 'GIF',
                  sourcePath: gif.path,
                ),
              ],
              tracks: [
                TimelineTrack(
                  id: 'base',
                  name: 'Base',
                  type: TimelineTrackType.video,
                  section: TimelineTrackSection.baseVideo,
                  clips: [clip],
                ),
              ],
              projectEffectStack: EditorEffectStack(effects: [entry.value]),
            ),
          );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: VideoPreviewPanel(videoPath: '')),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('exact preview rendering starts while playback stays active', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('cc_playing_render_');
    final gif = File('${directory.path}/fixture.gif')
      ..writeAsBytesSync(
        base64Decode(
          'R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7',
        ),
      );
    addTearDown(() => directory.deleteSync(recursive: true));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container
        .read(editorProvider.notifier)
        .loadProject(
          videoPath: '',
          projectId: 'playing-render',
          projectName: 'Playing render',
          timeline: EditorTimeline(
            assets: [
              EditorAssetReference(
                id: 'asset',
                type: EditorAssetType.gif,
                label: 'GIF',
                sourcePath: gif.path,
              ),
            ],
            tracks: [
              TimelineTrack(
                id: 'base',
                name: 'Base',
                type: TimelineTrackType.video,
                section: TimelineTrackSection.baseVideo,
                clips: [
                  TimelineClip(
                    id: 'gif',
                    trackId: 'base',
                    type: TimelineTrackType.gif,
                    label: 'GIF',
                    assetId: 'asset',
                    startTime: Duration.zero,
                    endTime: const Duration(seconds: 30),
                  ),
                ],
              ),
            ],
            projectEffectStack: EditorEffectStack(
              effects: [EditorEffect(type: EditorEffectType.pixelate)],
            ),
          ),
        );
    final rendering = Completer<PreviewCompositeResult>();
    var calls = 0;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: VideoPreviewPanel(
              videoPath: '',
              previewCompositeRenderer: (_) {
                calls++;
                return rendering.future;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip('Play'));
    await tester.pump(const Duration(milliseconds: 1300));
    expect(container.read(playbackProvider).isPlaying, isTrue);
    expect(calls, 1);
    expect(find.text('Rendering complete preview…'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
