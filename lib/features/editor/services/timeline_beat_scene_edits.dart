import 'dart:math' as math;
import 'dart:ui';

import '../models/timeline_models.dart';
import '../providers/editor_provider.dart';
import 'timeline_editor_controller.dart';

/// Which clips "Cut clips to beats" would split, and where.
class BeatCutPlan {
  const BeatCutPlan({
    required this.splits,
    required this.usedSelection,
    this.lockedClips = 0,
    this.error,
  });

  /// Timeline split positions per clip id, ascending.
  final Map<String, List<Duration>> splits;

  /// Whether the selected clips were cut (otherwise the base video track).
  final bool usedSelection;

  /// Target clips left alone because their track is locked.
  final int lockedClips;

  /// Why nothing can be cut, when [splits] is empty.
  final String? error;

  int get cutCount =>
      splits.values.fold(0, (total, points) => total + points.length);
}

/// Timeline edits behind "Detect beats" and "Split scenes": beat markers and
/// splitting clips at many points as one undo step.
final class TimelineBeatSceneEdits {
  const TimelineBeatSceneEdits._();

  static const Color beatMarkerColor = Color(0xFF67E8F9);

  /// The split command refuses pieces shorter than this.
  static const Duration splitFloor = Duration(milliseconds: 100);

  /// Shortest piece a multi-split may leave: two frames, and never below
  /// what a single split allows.
  static Duration minimumPiece(int frameRate) {
    final twoFrames = Duration(
      microseconds: (2 * 1e6 / math.max(1, frameRate)).round(),
    );
    return twoFrames > splitFloor ? twoFrames : splitFloor;
  }

  /// Replaces the beat markers in [from]–[to] (inclusive) with [beats];
  /// other markers stay.
  static EditorTimeline replaceBeatMarkers(
    EditorTimeline timeline, {
    required Duration from,
    required Duration to,
    required List<Duration> beats,
  }) {
    final kept = timeline.markers.where(
      (marker) =>
          marker.type != TimelineMarkerType.beat ||
          marker.position < from ||
          marker.position > to,
    );
    final sorted = [...beats]..sort();
    final added = [
      for (var i = 0; i < sorted.length; i++)
        TimelineMarker(
          position: sorted[i],
          label: 'Beat ${i + 1}',
          type: TimelineMarkerType.beat,
          color: beatMarkerColor,
        ),
    ];
    return timeline.copyWith(
      markers: [...kept, ...added]
        ..sort((a, b) => a.position.compareTo(b.position)),
    );
  }

  /// The [points] strictly inside [clip] that leave every piece at least
  /// [minimumPiece] long, earliest first.
  static List<Duration> splitPointsFor(
    TimelineClip clip,
    Iterable<Duration> points, {
    required Duration minimumPiece,
  }) {
    final sorted = points.toSet().toList()..sort();
    final result = <Duration>[];
    var last = clip.startTime;
    for (final point in sorted) {
      if (point - last < minimumPiece) continue;
      if (clip.endTime - point < minimumPiece) break;
      result.add(point);
      last = point;
    }
    return result;
  }

  /// Plans "Cut clips to beats": the selected video and image clips on other
  /// tracks than [music], or, when none are selected, the base video clips
  /// under the music. Locked tracks and the video that carries the music
  /// are never cut.
  static BeatCutPlan planBeatCuts({
    required EditorTimeline timeline,
    required TimelineClip music,
    required List<Duration> beats,
    required Set<String> selectedClipIds,
  }) {
    final excluded = {
      music.id,
      ?music.linkedClipId,
      ?music.separatedFromClipId,
    };
    bool isTarget(TimelineTrack track, TimelineClip clip) =>
        track.id != music.trackId &&
        !excluded.contains(clip.id) &&
        clip.linkedClipId != music.id &&
        (clip.type == TimelineTrackType.video ||
            clip.type == TimelineTrackType.image);

    final selected = <(TimelineTrack, TimelineClip)>[];
    final underMusic = <(TimelineTrack, TimelineClip)>[];
    for (final track in timeline.tracks) {
      for (final clip in track.clips) {
        if (!isTarget(track, clip)) continue;
        if (selectedClipIds.contains(clip.id)) selected.add((track, clip));
        if (track.section == TimelineTrackSection.baseVideo &&
            clip.startTime < music.endTime &&
            clip.endTime > music.startTime) {
          underMusic.add((track, clip));
        }
      }
    }
    final usedSelection = selected.isNotEmpty;
    final targets = usedSelection ? selected : underMusic;
    if (targets.isEmpty) {
      return const BeatCutPlan(
        splits: {},
        usedSelection: false,
        error:
            'No video or image clips to cut. Select the clips to cut, or '
            'put video on the base track under the music.',
      );
    }
    final minimum = minimumPiece(timeline.workspaceSettings.frameRate);
    final splits = <String, List<Duration>>{};
    var locked = 0;
    for (final (track, clip) in targets) {
      if (track.isLocked) {
        locked++;
        continue;
      }
      final points = splitPointsFor(clip, beats, minimumPiece: minimum);
      if (points.isNotEmpty) splits[clip.id] = points;
    }
    String? error;
    if (splits.isEmpty) {
      error = locked == targets.length
          ? 'Those clips are on locked tracks. Unlock them to cut.'
          : 'No beats fall inside those clips.';
    }
    return BeatCutPlan(
      splits: splits,
      usedSelection: usedSelection,
      lockedClips: locked,
      error: error,
    );
  }

  /// Splits each clip at its points with the editor's own split command
  /// (keyframes, effects, separated audio and captions follow), all as one
  /// undo step. Returns how many splits were made.
  static int applySplits(
    Map<String, List<Duration>> splits, {
    required EditorNotifier editor,
    required TimelineEditorController controller,
  }) {
    if (splits.values.every((points) => points.isEmpty)) return 0;
    var done = 0;
    editor.runAsSingleEdit(() {
      for (final MapEntry(key: clipId, value: points) in splits.entries) {
        // Latest first: the leading piece keeps the clip's id, so every
        // earlier point still falls inside the clip with that id.
        final descending = [...points]..sort((a, b) => b.compareTo(a));
        for (final point in descending) {
          if (controller.splitClip(clipId, point)) done++;
        }
      }
    });
    return done;
  }
}
