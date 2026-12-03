import 'dart:convert';
import 'dart:io';

import 'package:caption_craft/core/utils/timeline_export_service.dart';
import 'package:caption_craft/features/auth/providers/auth_provider.dart';
import 'package:caption_craft/features/editor/models/export_settings.dart';
import 'package:caption_craft/features/editor/models/subtitle_entry.dart';
import 'package:caption_craft/features/editor/models/subtitle_style_model.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/providers/editor_provider.dart';
import 'package:caption_craft/features/editor/providers/subtitle_provider.dart';
import 'package:caption_craft/features/editor/services/timeline_editor_controller.dart';
import 'package:caption_craft/features/editor/services/timeline_speed_ramp.dart';
import 'package:caption_craft/features/editor/widgets/speed_ramp_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

void main() {
  final video = TimelineClip(
    id: 'video',
    trackId: 'base',
    type: TimelineTrackType.video,
    label: 'Skate',
    startTime: Duration.zero,
    endTime: s(6),
    sourceStartTime: s(10),
    sourceDuration: s(6),
    assetId: 'asset',
    embeddedAudioSeparated: true,
    linkedClipId: 'audio',
  );
  final audio = TimelineClip(
    id: 'audio',
    trackId: 'voice',
    type: TimelineTrackType.audio,
    label: 'Skate audio',
    startTime: Duration.zero,
    endTime: s(6),
    sourceStartTime: s(10),
    sourceDuration: s(6),
    assetId: 'asset',
    linkedClipId: 'video',
    separatedFromClipId: 'video',
  );
  final outro = TimelineClip(
    id: 'outro',
    trackId: 'base',
    type: TimelineTrackType.video,
    label: 'Outro',
    startTime: s(6),
    endTime: s(8),
    sourceDuration: s(2),
  );
  final early = SubtitleEntry(
    id: 'early',
    startTime: s(1),
    endTime: s(2),
    text: 'drop in',
  );
  final late = SubtitleEntry(
    id: 'late',
    startTime: s(7),
    endTime: s(7.5),
    text: 'thanks',
  );

  EditorTimeline fixture({bool lockVoice = false}) =>
      EditorTimeline(
        tracks: [
          TimelineTrack(
            id: 'base',
            name: 'Video',
            type: TimelineTrackType.video,
            section: TimelineTrackSection.baseVideo,
            clips: [video, outro],
          ),
          TimelineTrack(
            id: 'voice',
            name: 'Voice',
            type: TimelineTrackType.audio,
            section: TimelineTrackSection.audio,
            isLocked: lockVoice,
            clips: [audio],
          ),
        ],
        markers: [TimelineMarker(id: 'm', position: s(7), label: 'end')],
      ).mergeSubtitleEntries(
        subtitles: [early, late],
        globalStyle: const SubtitleStyleModel(),
      );

  List<TimelineClip> clipsOn(EditorTimeline timeline, String trackId) =>
      timeline.tracks.firstWhere((track) => track.id == trackId).clips;

  test('presets interpolate between their control points', () {
    expect(SpeedRampPreset.flashIn.multiplierAt(0), 4);
    expect(SpeedRampPreset.flashIn.multiplierAt(1), 1);
    expect(SpeedRampPreset.glide.multiplierAt(0.5), closeTo(0.45, 1e-9));
    expect(SpeedRampPreset.flashOut.multiplierAt(0.525), closeTo(2.5, 1e-9));
  });

  test('ramps a clip into contiguous constant-speed pieces', () {
    final result = TimelineSpeedRamp.apply(
      timeline: fixture(),
      entries: [early, late],
      clipId: 'video',
      preset: SpeedRampPreset.hero,
    );
    expect(result.succeeded, isTrue, reason: result.error);
    final timeline = result.timeline!;
    final pieces = clipsOn(
      timeline,
      'base',
    ).where((clip) => clip.id != 'outro').toList();

    expect(pieces.length, greaterThan(2));
    expect(pieces.first.id, 'video');
    expect(pieces.first.startTime, Duration.zero);
    expect(pieces.map((p) => p.playbackRate).toSet().length, greaterThan(1));

    var sourceCursor = s(10);
    for (var i = 0; i < pieces.length; i++) {
      final piece = pieces[i];
      if (i > 0) expect(piece.startTime, pieces[i - 1].endTime);
      // Every source frame is used once, in order.
      expect(
        (piece.sourceStartTime - sourceCursor).inMilliseconds.abs(),
        lessThanOrEqualTo(1),
      );
      sourceCursor = piece.sourceStartTime + piece.sourceDuration;
      // Timeline length matches source length at the piece's speed.
      expect(
        (piece.duration.inMicroseconds -
                piece.sourceDuration.inMicroseconds / piece.playbackRate)
            .abs(),
        lessThan(2000),
      );
    }
    expect((sourceCursor - s(16)).inMilliseconds.abs(), lessThanOrEqualTo(1));

    // All pieces, picture and sound, move as one group.
    final group = timeline.groups.single;
    expect(group.name, 'Hero ramp');
    expect(group.clipIds, hasLength(pieces.length * 2));
    expect(pieces.every((p) => p.groupId == group.id), isTrue);

    // The preview the sheet shows is the length that gets applied.
    expect(
      TimelineSpeedRamp.previewDuration(video, SpeedRampPreset.hero),
      pieces.last.endTime,
    );
  });

  test('separated audio is ramped in lockstep and stays linked', () {
    final result = TimelineSpeedRamp.apply(
      timeline: fixture(),
      entries: [early, late],
      clipId: 'video',
      preset: SpeedRampPreset.montage,
    );
    final timeline = result.timeline!;
    final pieces = clipsOn(
      timeline,
      'base',
    ).where((clip) => clip.id != 'outro').toList();
    final sound = clipsOn(timeline, 'voice');
    expect(sound, hasLength(pieces.length));
    for (var i = 0; i < pieces.length; i++) {
      expect(sound[i].startTime, pieces[i].startTime);
      expect(sound[i].endTime, pieces[i].endTime);
      expect(sound[i].sourceStartTime, pieces[i].sourceStartTime);
      expect(sound[i].playbackRate, pieces[i].playbackRate);
      expect(pieces[i].linkedClipId, sound[i].id);
      expect(sound[i].separatedFromClipId, pieces[i].id);
    }
  });

  test('later media, captions and markers ripple by the change', () {
    final result = TimelineSpeedRamp.apply(
      timeline: fixture(),
      entries: [early, late],
      clipId: 'video',
      preset: SpeedRampPreset.flashIn,
    );
    final timeline = result.timeline!;
    final rampEnd = clipsOn(
      timeline,
      'base',
    ).where((clip) => clip.id != 'outro').last.endTime;
    final delta = rampEnd - s(6);
    expect(delta, isNot(Duration.zero));

    final movedOutro = clipsOn(
      timeline,
      'base',
    ).firstWhere((clip) => clip.id == 'outro');
    expect(movedOutro.startTime, rampEnd);
    expect(movedOutro.duration, s(2));
    expect(timeline.markers.single.position, s(7) + delta);

    final cues = {for (final cue in result.entries!) cue.id: cue};
    expect(cues['late']!.startTime, s(7) + delta);
    expect(cues['late']!.endTime, s(7.5) + delta);
    // A caption inside the ramp is squeezed with the fast opening.
    expect(cues['early']!.startTime, lessThan(s(1)));
    expect(cues['early']!.endTime, lessThan(s(2)));
  });

  test('refuses when a linked or rippled track is locked', () {
    final result = TimelineSpeedRamp.apply(
      timeline: fixture(lockVoice: true),
      entries: [early, late],
      clipId: 'video',
      preset: SpeedRampPreset.bullet,
    );
    expect(result.succeeded, isFalse);
    expect(result.error, contains('Unlock "Voice"'));
  });

  test('refuses clips too short to ramp', () {
    final tiny = video.copyWith(endTime: s(0.3), sourceDuration: s(0.3));
    final timeline = EditorTimeline(
      tracks: [
        TimelineTrack(
          id: 'base',
          name: 'Video',
          type: TimelineTrackType.video,
          section: TimelineTrackSection.baseVideo,
          clips: [tiny.copyWith(clearLinkedClipId: true)],
        ),
      ],
    );
    final result = TimelineSpeedRamp.apply(
      timeline: timeline,
      entries: const [],
      clipId: 'video',
      preset: SpeedRampPreset.bullet,
    );
    expect(result.error, contains('too short'));
  });

  test('the controller applies a ramp as one undoable step', () {
    final container = ProviderContainer(
      overrides: [currentUserProvider.overrideWithValue(null)],
    );
    addTearDown(container.dispose);
    final editor = container.read(editorProvider.notifier);
    final subtitles = container.read(subtitleProvider.notifier);
    subtitles.loadSubtitles([early, late]);
    editor.loadProject(
      videoPath: 'missing.mp4',
      projectId: 'ramp',
      projectName: 'Ramp',
      timeline: fixture(),
    );
    final controller = TimelineEditorController(
      editor: editor,
      subtitles: subtitles,
      playheadPosition: () => Duration.zero,
    );
    addTearDown(controller.dispose);

    final result = controller.applySpeedRamp('video', SpeedRampPreset.glide);
    expect(result.succeeded, isTrue, reason: result.error);
    final state = container.read(editorProvider);
    expect(state.selectedClipIds, containsAll(result.pieceIds));
    expect(state.timeline.duration, greaterThan(s(8)));

    editor.undo();
    final restored = container.read(editorProvider).timeline;
    expect(restored.duration, s(8));
    expect(clipsOn(restored, 'base').map((clip) => clip.id), [
      'video',
      'outro',
    ]);
    expect(restored.groups, isEmpty);
  });

  test('a ramped clip renders with real FFmpeg at the ramped length', () async {
    final directory = await Directory.systemTemp.createTemp('cc-ramp-');
    addTearDown(() => directory.delete(recursive: true));
    final source = p.join(directory.path, 'source.mp4');
    try {
      final made = await Process.run('ffmpeg', [
        '-y',
        '-f',
        'lavfi',
        '-i',
        'testsrc2=size=320x180:rate=30:duration=4',
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=440:duration=4',
        '-c:v',
        'libx264',
        '-c:a',
        'aac',
        '-shortest',
        source,
      ]);
      if (made.exitCode != 0) throw const ProcessException('ffmpeg', []);
    } on ProcessException {
      markTestSkipped('FFmpeg is unavailable.');
      return;
    }
    final clip = TimelineClip(
      id: 'clip',
      trackId: 'base',
      type: TimelineTrackType.video,
      label: 'Clip',
      startTime: Duration.zero,
      endTime: s(4),
      sourceDuration: s(4),
      assetId: 'asset',
    );
    final ramp = TimelineSpeedRamp.apply(
      timeline: EditorTimeline(
        tracks: [
          TimelineTrack(
            id: 'base',
            name: 'Video',
            type: TimelineTrackType.video,
            section: TimelineTrackSection.baseVideo,
            clips: [clip],
          ),
        ],
      ),
      entries: const [],
      clipId: 'clip',
      preset: SpeedRampPreset.hero,
    );
    final timeline = ramp.timeline!;
    final track = timeline.tracks.single;
    final asset = EditorAssetReference(
      id: 'asset',
      type: EditorAssetType.video,
      label: 'Clip',
      sourcePath: source,
    );
    const settings = ExportSettings(burnSubtitles: false);
    final output = p.join(directory.path, 'ramp.mp4');
    final args = TimelineExportService.buildFfmpegArguments(
      timeline: timeline,
      inputs: [
        for (var i = 0; i < track.clips.length; i++)
          TimelineRenderInput(
            index: i,
            trackIndex: 0,
            track: track,
            clip: track.clips[i],
            asset: asset,
            sourcePath: source,
            hasAudio: true,
          ),
      ],
      settings: settings,
      canvasSize: const ExportCanvasSize(
        width: 320,
        height: 180,
        framesPerSecond: 30,
      ),
      timelineDuration: timeline.duration,
      assPath: null,
      outputPath: output,
    );
    final result = await Process.run('ffmpeg', args);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    final probe = await Process.run('ffprobe', [
      '-v',
      'error',
      '-show_format',
      '-show_streams',
      '-of',
      'json',
      output,
    ]);
    final info = jsonDecode(probe.stdout as String) as Map<String, dynamic>;
    final streams = (info['streams'] as List).cast<Map<String, dynamic>>();
    expect(streams.map((stream) => stream['codec_type']), contains('audio'));
    expect(
      double.parse(info['format']['duration'] as String),
      closeTo(timeline.duration.inMilliseconds / 1000, 0.15),
    );
  });

  testWidgets('ramp sheet previews the new length and pops the preset', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SpeedRampPreset? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () async {
                picked = await showModalBottomSheet<SpeedRampPreset>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => SpeedRampSheet(clip: video),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('speed_ramp_glide')));
    await tester.pump();
    final expected = TimelineSpeedRamp.previewDuration(
      video,
      SpeedRampPreset.glide,
    )!;
    expect(
      find.text(
        '6.0s → ${(expected.inMilliseconds / 1000).toStringAsFixed(1)}s',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('speed_ramp_apply')));
    await tester.pumpAndSettle();
    expect(picked, SpeedRampPreset.glide);
  });
}
