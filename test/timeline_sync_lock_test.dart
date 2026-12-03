import 'package:caption_craft/features/auth/providers/auth_provider.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/providers/editor_provider.dart';
import 'package:caption_craft/features/editor/providers/subtitle_provider.dart';
import 'package:caption_craft/features/editor/services/timeline_editor_controller.dart';
import 'package:caption_craft/features/editor/services/timeline_ripple.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

TimelineClip clip(
  String id,
  String trackId,
  TimelineTrackType type,
  num start,
  num end,
) => TimelineClip(
  id: id,
  trackId: trackId,
  type: type,
  label: id,
  startTime: s(start),
  endTime: s(end),
  sourceStartTime: Duration.zero,
  sourceDuration: s(end - start),
);

void main() {
  late ProviderContainer container;
  late EditorNotifier editor;
  late TimelineEditorController commands;
  final feedback = <String>[];

  setUp(() {
    feedback.clear();
    container = ProviderContainer(
      overrides: [currentUserProvider.overrideWithValue(null)],
    );
    editor = container.read(editorProvider.notifier);
    commands = TimelineEditorController(
      editor: editor,
      subtitles: container.read(subtitleProvider.notifier),
      playheadPosition: () => Duration.zero,
      onFeedback: feedback.add,
    );
  });
  tearDown(() {
    commands.dispose();
    container.dispose();
  });

  /// Three video clips back to back, a title over the last one, and a music
  /// bed under everything.
  void load({
    bool titleSyncLock = true,
    bool titleLocked = false,
    List<TimelineClip>? music,
  }) {
    editor.loadProject(
      videoPath: 'missing.mp4',
      projectId: 'sync',
      projectName: 'Sync',
      timeline: EditorTimeline(
        tracks: [
          TimelineTrack(
            id: 'v',
            name: 'Video',
            type: TimelineTrackType.video,
            clips: [
              clip('a', 'v', TimelineTrackType.video, 0, 2),
              clip('b', 'v', TimelineTrackType.video, 2, 4),
              clip('c', 'v', TimelineTrackType.video, 4, 6),
            ],
          ),
          TimelineTrack(
            id: 't',
            name: 'Titles',
            type: TimelineTrackType.text,
            syncLocked: titleSyncLock,
            isLocked: titleLocked,
            clips: [clip('title', 't', TimelineTrackType.text, 4.5, 5.5)],
          ),
          TimelineTrack(
            id: 'm',
            name: 'Music',
            type: TimelineTrackType.audio,
            clips: music ?? [clip('bed', 'm', TimelineTrackType.audio, 0, 6)],
          ),
        ],
      ),
    );
    editor.selectTrack('v');
    editor.selectClip('b');
  }

  TimelineClip find(String id) => container
      .read(editorProvider)
      .timeline
      .tracks
      .expand((track) => track.clips)
      .firstWhere((clip) => clip.id == id);

  test('a music bed across the cut no longer blocks ripple delete', () {
    load();
    expect(commands.canExecute(TimelineEditorCommand.rippleDelete), isTrue);
    expect(commands.deleteSelection(ripple: true), isTrue);
    expect(find('c').startTime, s(2), reason: 'The gap closes.');
    expect(
      find('title').startTime,
      s(2.5),
      reason: 'Sync-locked titles follow.',
    );
    expect(find('bed').startTime, Duration.zero);
    expect(find('bed').endTime, s(6), reason: 'The bed plays on untouched.');
  });

  test('a track with sync lock off stays where it is', () {
    load(titleSyncLock: false);
    expect(commands.deleteSelection(ripple: true), isTrue);
    expect(find('c').startTime, s(2));
    expect(find('title').startTime, s(4.5));
  });

  test('a clip across the cut with a later clip behind it explains why', () {
    load(
      music: [
        clip('song1', 'm', TimelineTrackType.audio, 1, 3),
        clip('song2', 'm', TimelineTrackType.audio, 4, 6),
      ],
    );
    expect(commands.canExecute(TimelineEditorCommand.rippleDelete), isFalse);
    expect(commands.rippleDeleteBlocker, contains('Music'));
    expect(commands.deleteSelection(ripple: true), isFalse);
    expect(feedback.single, contains('sync lock'));

    final timeline = container.read(editorProvider).timeline;
    editor.setTimeline(
      timeline.copyWith(
        tracks: [
          for (final track in timeline.tracks)
            track.id == 'm' ? track.copyWith(syncLocked: false) : track,
        ],
      ),
    );
    editor.selectClip('b');
    expect(commands.deleteSelection(ripple: true), isTrue);
    expect(find('song2').startTime, s(4));
  });

  test('a locked track that would have to move blocks with a reason', () {
    load(titleLocked: true);
    expect(commands.canExecute(TimelineEditorCommand.rippleDelete), isFalse);
    expect(commands.rippleDeleteBlocker, contains('Titles is locked'));
  });

  test('in ripple mode a plain delete closes the gap', () {
    load();
    final timeline = container.read(editorProvider).timeline;
    editor.setTimeline(
      timeline.copyWith(
        workspaceSettings: timeline.workspaceSettings.copyWith(
          trimMode: TimelineTrimMode.ripple,
        ),
      ),
    );
    editor.selectClip('b');
    expect(commands.deleteSelection(), isTrue);
    expect(find('c').startTime, s(2));
  });

  test('in ripple mode a blocked delete still deletes and says why', () {
    load(
      music: [
        clip('song1', 'm', TimelineTrackType.audio, 1, 3),
        clip('song2', 'm', TimelineTrackType.audio, 4, 6),
      ],
    );
    final timeline = container.read(editorProvider).timeline;
    editor.setTimeline(
      timeline.copyWith(
        workspaceSettings: timeline.workspaceSettings.copyWith(
          trimMode: TimelineTrimMode.ripple,
        ),
      ),
    );
    editor.selectClip('b');
    expect(commands.deleteSelection(), isTrue);
    expect(find('c').startTime, s(4));
    expect(feedback.single, startsWith('Gap left open.'));
  });

  group('sync lock storage', () {
    test('is on for new tracks', () {
      expect(
        TimelineTrack(name: 'x', type: TimelineTrackType.video).syncLocked,
        isTrue,
      );
    });

    test('ignores the never-used legacy key and round-trips choices', () {
      final legacy = TimelineTrack(
        name: 'x',
        type: TimelineTrackType.video,
      ).toJson()..remove('syncLock');
      legacy['syncLocked'] = false;
      expect(TimelineTrack.fromJson(legacy).syncLocked, isTrue);

      final off = TimelineTrack(
        name: 'x',
        type: TimelineTrackType.video,
        syncLocked: false,
      );
      expect(TimelineTrack.fromJson(off.toJson()).syncLocked, isFalse);
    });

    test('trim mode round-trips and defaults to standard', () {
      const settings = TimelineWorkspaceSettings(
        trimMode: TimelineTrimMode.roll,
      );
      expect(
        TimelineWorkspaceSettings.fromJson(settings.toJson()).trimMode,
        TimelineTrimMode.roll,
      );
      expect(
        TimelineWorkspaceSettings.fromJson(const {}).trimMode,
        TimelineTrimMode.standard,
      );
    });
  });

  group('TimelineRipple', () {
    test('markers in a removed span are dropped, later ones move', () {
      final markers = [
        TimelineMarker(id: 'before', position: s(1), label: ''),
        TimelineMarker(id: 'inside', position: s(3), label: ''),
        TimelineMarker(id: 'after', position: s(5), label: ''),
      ];
      final result = TimelineRipple.shiftMarkers(markers, s(4), -s(2));
      expect(result.map((m) => m.id), ['before', 'after']);
      expect(result.last.position, s(3));
    });

    test('finds touching neighbours either side', () {
      final track = TimelineTrack(
        id: 'v',
        name: 'V',
        type: TimelineTrackType.video,
        clips: [
          clip('a', 'v', TimelineTrackType.video, 0, 2),
          clip('b', 'v', TimelineTrackType.video, 2, 4),
          clip('c', 'v', TimelineTrackType.video, 5, 6),
        ],
      );
      final b = track.clips[1];
      expect(TimelineRipple.touchingNeighbour(track, b, before: true)?.id, 'a');
      expect(TimelineRipple.touchingNeighbour(track, b, before: false), isNull);
    });
  });
}
