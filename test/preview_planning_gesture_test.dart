import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/providers/editor_provider.dart';
import 'package:caption_craft/features/editor/widgets/video_preview_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('audio plan builds once after a stream of gesture updates', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(editorProvider.notifier);
    notifier.loadProject(
      videoPath: '',
      projectId: 'planning',
      projectName: 'Planning',
      timeline: EditorTimeline(
        tracks: [
          TimelineTrack(
            id: 'text',
            name: 'Text',
            type: TimelineTrackType.text,
            section: TimelineTrackSection.textSubtitle,
            clips: [
              TimelineClip(
                id: 'title',
                trackId: 'text',
                type: TimelineTrackType.text,
                label: 'Title',
                text: 'Title',
                startTime: Duration.zero,
                endTime: const Duration(seconds: 3),
              ),
            ],
          ),
        ],
      ),
    );
    var plans = 0;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: VideoPreviewPanel(
              videoPath: '',
              previewAudioPlanner: (_) {
                plans++;
                return null;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    final initialPlans = plans;
    expect(initialPlans, greaterThan(0));
    notifier.beginTimelineGestureEdit();
    for (var index = 0; index < 20; index++) {
      final timeline = container.read(editorProvider).timeline;
      final track = timeline.tracks.single;
      notifier.setTimeline(
        timeline.copyWith(
          tracks: [
            track.copyWith(
              clips: [track.clips.single.copyWith(label: 'Title $index')],
            ),
          ],
        ),
        recordHistory: false,
        gestureUpdate: true,
      );
      await tester.pump();
    }
    expect(plans, initialPlans);
    notifier.endTimelineGestureEdit();
    await tester.pump();
    expect(plans, initialPlans + 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
