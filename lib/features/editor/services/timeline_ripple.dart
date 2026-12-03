import '../models/timeline_models.dart';

/// Shared rules for edits that move later clips: ripple delete, ripple trim,
/// roll and slide.
///
/// Which clips move:
/// * later clips on the track being edited;
/// * later clips on every other track whose sync lock is on;
/// * anything linked to a moving clip (separated audio, linked captions), so
///   links never drift apart.
///
/// Tracks with sync lock off are left exactly where they are: they neither
/// move nor block the edit.
class TimelineRipple {
  const TimelineRipple._();

  /// [ids] plus every clip linked to them, in either direction.
  static Set<String> withCompanions(EditorTimeline timeline, Set<String> ids) {
    final result = {...ids};
    final clips = [for (final track in timeline.tracks) ...track.clips];
    var changed = true;
    while (changed) {
      changed = false;
      for (final clip in clips) {
        final linked = {
          clip.linkedClipId,
          clip.separatedFromClipId,
        }.whereType<String>();
        final touches = result.contains(clip.id) || linked.any(result.contains);
        if (!touches) continue;
        for (final id in [clip.id, ...linked]) {
          if (result.add(id)) changed = true;
        }
      }
    }
    return result;
  }

  /// Tracks whose later clips follow an edit made on [editedTrackIds].
  static Set<String> followingTrackIds(
    EditorTimeline timeline,
    Set<String> editedTrackIds,
  ) {
    return {
      for (final track in timeline.tracks)
        if (editedTrackIds.contains(track.id) || track.syncLocked) track.id,
    };
  }

  /// Clips that move with an edit at [at] on [editedTrackIds]: those that
  /// start at or after [at] on the following tracks, plus their companions.
  /// Clips in [exclude] are never included.
  static Set<String> followers(
    EditorTimeline timeline, {
    required Set<String> editedTrackIds,
    required Duration at,
    Set<String> exclude = const {},
  }) {
    final trackIds = followingTrackIds(timeline, editedTrackIds);
    final direct = <String>{
      for (final track in timeline.tracks)
        if (trackIds.contains(track.id))
          for (final clip in track.clips)
            if (clip.startTime >= at && !exclude.contains(clip.id)) clip.id,
    };
    return withCompanions(timeline, direct)..removeAll(exclude);
  }

  /// The first locked track holding one of [ids], if any. A locked track
  /// cannot move, so an edit that needs to move it must be refused.
  static TimelineTrack? lockedTrackHolding(
    EditorTimeline timeline,
    Set<String> ids,
  ) {
    for (final track in timeline.tracks) {
      if (track.isLocked && track.clips.any((clip) => ids.contains(clip.id))) {
        return track;
      }
    }
    return null;
  }

  /// [timeline] without the clips in [ids], and those clips by track id.
  static (EditorTimeline, List<(String, TimelineClip)>) lift(
    EditorTimeline timeline,
    Set<String> ids,
  ) {
    final lifted = <(String, TimelineClip)>[];
    final tracks = <TimelineTrack>[];
    for (final track in timeline.tracks) {
      final kept = <TimelineClip>[];
      for (final clip in track.clips) {
        if (ids.contains(clip.id)) {
          lifted.add((track.id, clip));
        } else {
          kept.add(clip);
        }
      }
      tracks.add(
        kept.length == track.clips.length ? track : track.copyWith(clips: kept),
      );
    }
    return (timeline.copyWith(tracks: tracks), lifted);
  }

  /// Puts [clips] back on their tracks, moved by [delta]. Returns null when a
  /// clip would start before zero, its track is gone, or the result would
  /// overlap clips on a track that had no overlaps before.
  static EditorTimeline? place(
    EditorTimeline timeline,
    List<(String, TimelineClip)> clips,
    Duration delta, {
    EditorTimeline? overlapBaseline,
  }) {
    final byTrack = <String, List<TimelineClip>>{};
    for (final (trackId, clip) in clips) {
      final moved = delta == Duration.zero
          ? clip
          : clip.copyWith(
              startTime: clip.startTime + delta,
              endTime: clip.endTime + delta,
            );
      if (moved.startTime < Duration.zero) return null;
      byTrack.putIfAbsent(trackId, () => []).add(moved);
    }
    if (byTrack.keys.any(
      (id) => !timeline.tracks.any((track) => track.id == id),
    )) {
      return null;
    }
    final baseline = overlapBaseline ?? timeline;
    final tracks = <TimelineTrack>[];
    for (final track in timeline.tracks) {
      final added = byTrack[track.id];
      if (added == null) {
        tracks.add(track);
        continue;
      }
      final next = track.copyWith(
        clips: [...track.clips, ...added]
          ..sort((a, b) => a.startTime.compareTo(b.startTime)),
      );
      final hadOverlaps =
          baseline.tracks
              .where((candidate) => candidate.id == track.id)
              .firstOrNull
              ?.hasOverlappingClips ??
          false;
      if (!hadOverlaps && next.hasOverlappingClips) return null;
      tracks.add(next);
    }
    return timeline.copyWith(tracks: tracks);
  }

  /// Moves the clips in [ids] by [delta] where they are.
  static EditorTimeline? shift(
    EditorTimeline timeline,
    Set<String> ids,
    Duration delta,
  ) {
    if (ids.isEmpty || delta == Duration.zero) return timeline;
    final (rest, lifted) = lift(timeline, ids);
    return place(rest, lifted, delta, overlapBaseline: timeline);
  }

  /// Markers at or after [at] move by [delta]; markers that would land
  /// inside a removed span (before [at] + [delta] when [delta] is negative)
  /// are dropped.
  static List<TimelineMarker> shiftMarkers(
    List<TimelineMarker> markers,
    Duration at,
    Duration delta,
  ) {
    if (delta == Duration.zero) return markers;
    final removedFrom = delta.isNegative ? at + delta : at;
    return [
      for (final marker in markers)
        if (marker.position < removedFrom)
          marker
        else if (marker.position >= at)
          marker.copyWith(position: marker.position + delta)
        else if (!delta.isNegative)
          marker,
    ];
  }

  /// The clip on the same track that touches [clip]'s end (or start, when
  /// [before] is true), within [tolerance].
  static TimelineClip? touchingNeighbour(
    TimelineTrack track,
    TimelineClip clip, {
    required bool before,
    Duration tolerance = const Duration(milliseconds: 1),
  }) {
    for (final candidate in track.clips) {
      if (candidate.id == clip.id) continue;
      final gap = before
          ? clip.startTime - candidate.endTime
          : candidate.startTime - clip.endTime;
      if (gap.abs() <= tolerance) return candidate;
    }
    return null;
  }
}
