import 'package:caption_craft/core/theme/app_theme.dart';
import 'package:caption_craft/features/auth/providers/auth_provider.dart';
import 'package:caption_craft/features/editor/models/subtitle_entry.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/models/word_timing.dart';
import 'package:caption_craft/features/editor/providers/editor_provider.dart';
import 'package:caption_craft/features/editor/providers/subtitle_provider.dart';
import 'package:caption_craft/features/editor/screens/editor_screen.dart';
import 'package:caption_craft/shared/models/project_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Timing source trim discards removed captions and restores on undo',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final video = TimelineClip(
        id: 'video',
        trackId: 'base',
        type: TimelineTrackType.video,
        label: 'Video',
        assetId: 'asset',
        startTime: Duration.zero,
        endTime: const Duration(seconds: 10),
        sourceDuration: const Duration(seconds: 10),
      );
      final entries = [
        SubtitleEntry(
          id: 'removed',
          startTime: const Duration(seconds: 1),
          endTime: const Duration(seconds: 2),
          text: 'Removed',
        ),
        SubtitleEntry(
          id: 'boundary',
          startTime: const Duration(milliseconds: 4500),
          endTime: const Duration(milliseconds: 5500),
          text: 'Boundary',
          confidenceScore: 0.4,
          words: const [
            WordTiming(
              word: 'removed',
              startTime: Duration(milliseconds: 4500),
              endTime: Duration(milliseconds: 4750),
            ),
            WordTiming(
              word: 'kept',
              startTime: Duration(milliseconds: 5000),
              endTime: Duration(milliseconds: 5500),
            ),
          ],
        ),
        SubtitleEntry(
          id: 'retained',
          startTime: const Duration(seconds: 8),
          endTime: const Duration(seconds: 9),
          text: 'Retained',
          words: const [
            WordTiming(
              word: 'Retained',
              startTime: Duration(milliseconds: 8250),
              endTime: Duration(milliseconds: 8750),
            ),
          ],
        ),
      ];
      final timeline = EditorTimeline(
        assets: [
          EditorAssetReference(
            id: 'asset',
            type: EditorAssetType.video,
            label: 'Video',
            sourcePath: 'missing.mp4',
            metadata: const {'durationMs': 10000},
          ),
        ],
        tracks: [
          TimelineTrack(
            id: 'captions',
            name: 'Captions',
            type: TimelineTrackType.subtitle,
            section: TimelineTrackSection.textSubtitle,
            clips: [
              for (final entry in entries)
                TimelineClip.fromSubtitleEntry(
                  entry,
                  trackId: 'captions',
                  linkedClipId: video.id,
                ),
            ],
          ),
          TimelineTrack(
            id: 'base',
            name: 'Base layer',
            type: TimelineTrackType.video,
            section: TimelineTrackSection.baseVideo,
            clips: [video],
          ),
        ],
      );
      final container = ProviderContainer(
        overrides: [currentUserProvider.overrideWithValue(null)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: EditorScreen.withoutPersistence(
              project: Project(
                id: 'source-trim',
                name: 'Source trim',
                videoPath: 'missing.mp4',
                durationMs: 10000,
                subtitles: entries,
                timeline: timeline,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 650));
      final editor = container.read(editorProvider.notifier);
      editor
        ..selectTrack('base')
        ..selectClip(video.id);
      await tester.pump();
      final timingCategory = find.byKey(const ValueKey('dock_primary_timing'));
      await tester.ensureVisible(timingCategory);
      await tester.tap(timingCategory);
      await tester.pumpAndSettle();
      final timingTool = find.byKey(const ValueKey('dock_tool_timing'));
      await tester.ensureVisible(timingTool);
      await tester.tap(timingTool);
      await tester.pumpAndSettle();
      final slider = tester.widget<RangeSlider>(find.byType(RangeSlider));
      slider.onChangeEnd!(const RangeValues(5000, 10000));
      await tester.pump();

      final trimmed = container
          .read(editorProvider)
          .timeline
          .tracks
          .expand((track) => track.clips)
          .singleWhere((clip) => clip.id == video.id);
      expect(trimmed.sourceStartTime, const Duration(seconds: 5));
      expect(trimmed.duration, const Duration(seconds: 5));
      final cues = container.read(subtitleProvider).entries;
      expect(cues.map((cue) => cue.id), ['boundary', 'retained']);
      expect(cues.first.startTime, Duration.zero);
      expect(cues.first.endTime, const Duration(milliseconds: 500));
      expect(cues.first.words!.single.word, 'kept');
      expect(cues.first.words!.single.startTime, Duration.zero);
      expect(cues.first.confidenceScore, 0.4);
      expect(cues.last.startTime, const Duration(seconds: 3));
      expect(
        cues.last.words!.single.startTime,
        const Duration(milliseconds: 3250),
      );
      editor.undo();
      await tester.pump();
      final restored = container.read(subtitleProvider).entries;
      expect(restored.map((cue) => cue.id), entries.map((cue) => cue.id));
      expect(restored[1].words, hasLength(2));
      expect(
        restored.last.words!.single.startTime,
        const Duration(milliseconds: 8250),
      );
      expect(
        container
            .read(editorProvider)
            .timeline
            .tracks
            .expand((track) => track.clips)
            .singleWhere((clip) => clip.id == video.id)
            .duration,
        const Duration(seconds: 10),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
