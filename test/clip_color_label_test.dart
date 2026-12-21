import 'dart:convert';

import 'package:caption_craft/core/utils/timeline_preview_composite_service.dart';
import 'package:caption_craft/features/auth/providers/auth_provider.dart';
import 'package:caption_craft/features/editor/providers/editor_provider.dart';
import 'package:caption_craft/features/editor/services/clip_color_labels.dart';
import 'package:caption_craft/features/editor/widgets/timeline_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:caption_craft/features/editor/models/subtitle_style_model.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:flutter_test/flutter_test.dart';

TimelineClip _clip({ClipColorLabel colorLabel = ClipColorLabel.none}) =>
    TimelineClip(
      id: 'clip',
      trackId: 'base',
      type: TimelineTrackType.video,
      label: 'Clip',
      assetId: 'asset',
      startTime: Duration.zero,
      endTime: const Duration(seconds: 2),
      colorLabel: colorLabel,
    );

void main() {
  group('model', () {
    test('an unlabelled clip writes no new key, so its JSON is unchanged', () {
      final json = _clip().toJson();
      expect(json.containsKey('colorLabel'), isFalse);
      // Byte-identical to a clip built before labels existed.
      final legacy = TimelineClip.fromJson(
        Map<String, dynamic>.from(json)..remove('colorLabel'),
      );
      expect(jsonEncode(legacy.toJson()), jsonEncode(json));
    });

    test('every label round-trips; unknown names fall back to none', () {
      for (final label in ClipColorLabel.values) {
        final restored = TimelineClip.fromJson(
          _clip(colorLabel: label).toJson(),
        );
        expect(restored.colorLabel, label);
      }
      final json = _clip().toJson()..['colorLabel'] = 'chartreuse';
      expect(TimelineClip.fromJson(json).colorLabel, ClipColorLabel.none);
    });

    test('copyWith sets and keeps the label', () {
      final labelled = _clip().copyWith(colorLabel: ClipColorLabel.teal);
      expect(labelled.colorLabel, ClipColorLabel.teal);
      expect(
        labelled.copyWith(label: 'Renamed').colorLabel,
        ClipColorLabel.teal,
      );
      expect(
        labelled.copyWith(colorLabel: ClipColorLabel.none).toJson(),
        isNot(contains('colorLabel')),
      );
    });

    test('every label but none has a name and an opaque colour', () {
      for (final label in ClipColorLabel.values) {
        expect(label.displayName, isNotEmpty);
        if (label == ClipColorLabel.none) continue;
        expect(label.color.a, 1);
      }
    });
  });

  test('labelling a clip does not invalidate the cached preview render', () {
    EditorTimeline timeline(ClipColorLabel label) => EditorTimeline(
      assets: [
        EditorAssetReference(
          id: 'asset',
          type: EditorAssetType.video,
          label: 'Clip',
          sourcePath: '/tmp/clip.mp4',
          metadata: const {'durationMs': 2000, 'width': 1920, 'height': 1080},
        ),
        EditorAssetReference(
          id: 'top',
          type: EditorAssetType.image,
          label: 'Top',
          sourcePath: '/tmp/top.png',
        ),
      ],
      tracks: [
        TimelineTrack(
          id: 'overlay',
          name: 'Overlay',
          type: TimelineTrackType.image,
          section: TimelineTrackSection.overlay,
          clips: [
            TimelineClip(
              id: 'top',
              trackId: 'overlay',
              type: TimelineTrackType.image,
              label: 'Top',
              assetId: 'top',
              startTime: Duration.zero,
              endTime: const Duration(seconds: 2),
              // A blend mode makes the preview use a cached render.
              blendMode: ClipBlendMode.multiply,
              colorLabel: label,
            ),
          ],
        ),
        TimelineTrack(
          id: 'base',
          name: 'Base',
          type: TimelineTrackType.video,
          section: TimelineTrackSection.baseVideo,
          clips: [_clip(colorLabel: label)],
        ),
      ],
    );
    String? fingerprint(EditorTimeline timeline) =>
        TimelinePreviewCompositeService.buildPlan(
          timeline: timeline,
          subtitleEntries: const [],
          globalSubtitleStyle: const SubtitleStyleModel(),
          fileExists: (_) => true,
          sourceVersion: (_) => '1',
        )?.fingerprint;
    final plain = fingerprint(timeline(ClipColorLabel.none));
    expect(plain, isNotNull);
    expect(fingerprint(timeline(ClipColorLabel.red)), plain);
  });

  group('apply to a selection', () {
    EditorTimeline fixture({bool lockOverlay = false}) => EditorTimeline(
      tracks: [
        TimelineTrack(
          id: 'overlay',
          name: 'Overlay',
          type: TimelineTrackType.video,
          section: TimelineTrackSection.overlay,
          isLocked: lockOverlay,
          clips: [
            TimelineClip(
              id: 'b',
              trackId: 'overlay',
              type: TimelineTrackType.video,
              label: 'B',
              startTime: Duration.zero,
              endTime: const Duration(seconds: 1),
            ),
          ],
        ),
        TimelineTrack(
          id: 'base',
          name: 'Base',
          type: TimelineTrackType.video,
          section: TimelineTrackSection.baseVideo,
          clips: [_clip()],
        ),
      ],
    );

    ClipColorLabel labelOf(EditorTimeline timeline, String id) => timeline
        .tracks
        .expand((track) => track.clips)
        .firstWhere((clip) => clip.id == id)
        .colorLabel;

    test('labels every selected clip, as one undo step', () {
      final container = ProviderContainer(
        overrides: [currentUserProvider.overrideWithValue(null)],
      );
      addTearDown(container.dispose);
      final editor = container.read(editorProvider.notifier);
      editor.loadProject(
        videoPath: 'missing.mp4',
        projectId: 'labels',
        projectName: 'Labels',
        timeline: fixture(),
      );
      final result = ClipColorLabels.apply(
        container.read(editorProvider).timeline,
        clipIds: const {'clip', 'b'},
        label: ClipColorLabel.purple,
      );
      expect(result.changed, 2);
      expect(result.locked, 0);
      editor.setTimeline(result.timeline);
      final labelled = container.read(editorProvider).timeline;
      expect(labelOf(labelled, 'clip'), ClipColorLabel.purple);
      expect(labelOf(labelled, 'b'), ClipColorLabel.purple);

      editor.undo();
      final restored = container.read(editorProvider).timeline;
      expect(labelOf(restored, 'clip'), ClipColorLabel.none);
      expect(labelOf(restored, 'b'), ClipColorLabel.none);
      expect(container.read(editorProvider).canUndo, isFalse);
    });

    test('leaves clips on locked tracks alone and counts them', () {
      final result = ClipColorLabels.apply(
        fixture(lockOverlay: true),
        clipIds: const {'clip', 'b'},
        label: ClipColorLabel.red,
      );
      expect(result.changed, 1);
      expect(result.locked, 1);
      expect(labelOf(result.timeline, 'b'), ClipColorLabel.none);
      expect(labelOf(result.timeline, 'clip'), ClipColorLabel.red);
    });

    test('re-applying the same label changes nothing and adds no undo', () {
      final once = ClipColorLabels.apply(
        fixture(),
        clipIds: const {'clip', 'b'},
        label: ClipColorLabel.teal,
      );
      final again = ClipColorLabels.apply(
        once.timeline,
        clipIds: const {'clip', 'b'},
        label: ClipColorLabel.teal,
      );
      expect(again.changed, 0);
      expect(identical(again.timeline, once.timeline), isTrue);
    });

    test('the common label of a selection, or null when mixed', () {
      final timeline = ClipColorLabels.apply(
        fixture(),
        clipIds: const {'clip'},
        label: ClipColorLabel.green,
      ).timeline;
      expect(
        ClipColorLabels.commonLabel(timeline, const {'clip'}),
        ClipColorLabel.green,
      );
      expect(
        ClipColorLabels.commonLabel(timeline, const {'clip', 'b'}),
        isNull,
      );
    });
  });

  group('timeline', () {
    Future<void> pumpTimeline(WidgetTester tester, ClipColorLabel label) async {
      await tester.binding.setSurfaceSize(const Size(520, 340));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final container = ProviderContainer(
        overrides: [currentUserProvider.overrideWithValue(null)],
      );
      addTearDown(container.dispose);
      container
          .read(editorProvider.notifier)
          .loadProject(
            videoPath: 'missing.mp4',
            projectId: 'labels',
            projectName: 'Labels',
            timeline: EditorTimeline(
              tracks: [
                TimelineTrack(
                  id: 'base',
                  name: 'Base',
                  type: TimelineTrackType.video,
                  section: TimelineTrackSection.baseVideo,
                  clips: [_clip(colorLabel: label)],
                ),
              ],
            ),
          );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: const Scaffold(body: TimelinePanel()),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final band = find.byKey(const ValueKey('timeline_clip_color_label_clip'));

    testWidgets('draws a band in the label colour on a labelled clip', (
      tester,
    ) async {
      await pumpTimeline(tester, ClipColorLabel.orange);
      expect(band, findsOneWidget);
      final box = tester.widget<ColoredBox>(
        find.descendant(of: band, matching: find.byType(ColoredBox)),
      );
      expect(box.color, ClipColorLabel.orange.color);
      expect(tester.getSize(band).height, greaterThanOrEqualTo(3));
      expect(find.bySemanticsLabel(RegExp('Orange label')), findsOneWidget);
    });

    testWidgets('draws no band on an unlabelled clip', (tester) async {
      await pumpTimeline(tester, ClipColorLabel.none);
      expect(band, findsNothing);
    });
  });
}
