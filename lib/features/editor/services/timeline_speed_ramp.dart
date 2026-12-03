import 'dart:math' as math;

import '../models/editor_effect_models.dart';
import '../models/subtitle_entry.dart';
import '../models/timeline_models.dart';
import '../models/word_timing.dart';
import 'timeline_keyframe_editing.dart';
import 'timeline_range_removal.dart';

/// Speed curves over a clip's source, as multipliers of its current speed.
enum SpeedRampPreset {
  montage('Montage', 'Fast, slow beat, fast', [
    (0, 2.2),
    (0.3, 2.2),
    (0.45, 0.6),
    (0.55, 0.6),
    (0.7, 2.2),
    (1, 2.2),
  ]),
  hero('Hero', 'Slow-mo moment, then punch out', [
    (0, 1),
    (0.3, 1),
    (0.42, 0.3),
    (0.62, 0.3),
    (0.75, 1.6),
    (1, 1.6),
  ]),
  bullet('Bullet', 'Blur in, freeze-like middle, blur out', [
    (0, 3),
    (0.32, 3),
    (0.44, 0.25),
    (0.58, 0.25),
    (0.7, 3),
    (1, 3),
  ]),
  flashIn('Flash in', 'Rush in, land at normal speed', [
    (0, 4),
    (0.35, 4),
    (0.6, 1),
    (1, 1),
  ]),
  flashOut('Flash out', 'Normal, then rush out', [
    (0, 1),
    (0.4, 1),
    (0.65, 4),
    (1, 4),
  ]),
  glide('Glide', 'Ease into slow motion and back', [
    (0, 1),
    (0.3, 0.45),
    (0.7, 0.45),
    (1, 1),
  ]);

  const SpeedRampPreset(this.label, this.description, this.points);

  final String label;
  final String description;

  /// `(position 0..1 through the source, speed multiplier)`, ascending.
  final List<(double, double)> points;

  double multiplierAt(double t) {
    final x = t.clamp(0.0, 1.0);
    for (var i = 1; i < points.length; i++) {
      final (x1, y1) = points[i];
      if (x <= x1) {
        final (x0, y0) = points[i - 1];
        if (x1 <= x0) return y1;
        return y0 + (y1 - y0) * (x - x0) / (x1 - x0);
      }
    }
    return points.last.$2;
  }
}

class TimelineSpeedRampResult {
  const TimelineSpeedRampResult._({
    this.timeline,
    this.entries,
    this.pieceIds = const [],
    this.error,
  });

  const TimelineSpeedRampResult.failure(String reason) : this._(error: reason);

  final EditorTimeline? timeline;
  final List<SubtitleEntry>? entries;
  final List<String> pieceIds;
  final String? error;

  bool get succeeded => error == null && timeline != null;
}

/// Applies a speed ramp by cutting a clip into constant-speed pieces.
///
/// Each piece is an ordinary clip, so preview, export, undo and every other
/// tool already understand it. The pieces are grouped to move as one, a
/// mirrored separated-audio clip is ramped identically, and later media
/// ripples the same way a plain speed change does.
final class TimelineSpeedRamp {
  const TimelineSpeedRamp._();

  static const int maxSegments = 12;
  static const int minSegments = 3;
  static const Duration minimumPiece = Duration(milliseconds: 100);
  static const double minRate = 0.25;
  static const double maxRate = 4;

  /// Per-segment playback rates for a clip at [baseRate], merged where
  /// neighbours end up at the same speed.
  static List<({double start, double end, double rate})> plan(
    SpeedRampPreset preset, {
    required double baseRate,
    int segments = maxSegments,
  }) {
    final raw = <({double start, double end, double rate})>[];
    for (var i = 0; i < segments; i++) {
      final start = i / segments;
      final end = (i + 1) / segments;
      final rate = (baseRate * preset.multiplierAt((start + end) / 2))
          .clamp(minRate, maxRate)
          .toDouble();
      final rounded = (rate * 100).round() / 100;
      if (raw.isNotEmpty && raw.last.rate == rounded) {
        raw[raw.length - 1] = (start: raw.last.start, end: end, rate: rounded);
      } else {
        raw.add((start: start, end: end, rate: rounded));
      }
    }
    return raw;
  }

  /// Timeline length of [clip] after [preset], or null when the clip is too
  /// short for any segmentation of it.
  static Duration? previewDuration(TimelineClip clip, SpeedRampPreset preset) {
    final segments = _segmentsFor(clip, preset);
    if (segments == null) return null;
    final base = _baseRate(clip);
    return segments.fold<Duration>(
      Duration.zero,
      (sum, segment) => sum + _scaled(segment.length, base / segment.rate),
    );
  }

  static TimelineSpeedRampResult apply({
    required EditorTimeline timeline,
    required List<SubtitleEntry> entries,
    required String clipId,
    required SpeedRampPreset preset,
  }) {
    final track = timeline.tracks
        .where((track) => track.clips.any((clip) => clip.id == clipId))
        .firstOrNull;
    if (track == null) {
      return const TimelineSpeedRampResult.failure('That clip is gone.');
    }
    final clip = track.clips.firstWhere((clip) => clip.id == clipId);
    if (track.isLocked) {
      return TimelineSpeedRampResult.failure(
        'Unlock "${track.name}" to ramp this clip.',
      );
    }
    if (clip.type != TimelineTrackType.video &&
        clip.type != TimelineTrackType.audio) {
      return const TimelineSpeedRampResult.failure(
        'Speed ramps work on video and audio clips.',
      );
    }
    if (clip.freezeFrame) {
      return const TimelineSpeedRampResult.failure(
        'A freeze frame has no motion to ramp.',
      );
    }
    final segments = _segmentsFor(clip, preset);
    if (segments == null) {
      return const TimelineSpeedRampResult.failure(
        'This clip is too short for a speed ramp.',
      );
    }

    // A separated audio clip that plays exactly the same source moment moves
    // with the picture; anything else is left alone.
    TimelineTrack? partnerTrack;
    TimelineClip? partner;
    for (final candidateTrack in timeline.tracks) {
      for (final candidate in candidateTrack.clips) {
        if (candidate.id != clip.id &&
            candidate.linkedClipId == clip.id &&
            clip.linkedClipId == candidate.id &&
            _mirrors(clip, candidate)) {
          partnerTrack = candidateTrack;
          partner = candidate;
        }
      }
    }
    if (partnerTrack != null && partnerTrack.isLocked) {
      return TimelineSpeedRampResult.failure(
        'Unlock "${partnerTrack.name}": its audio plays with this clip.',
      );
    }

    final base = _baseRate(clip);
    final oldStart = clip.startTime;
    final oldEnd = clip.endTime;
    final pieces = <TimelineClip>[];
    final partnerPieces = <TimelineClip>[];
    final boundaries =
        <
          ({
            Duration oldStart,
            Duration oldEnd,
            Duration newStart,
            Duration newEnd,
          })
        >[];
    final slices = <({Duration offset, Duration length, Duration newLength})>[];
    var cursor = oldStart;
    var offset = Duration.zero;
    for (var index = 0; index < segments.length; index++) {
      final segment = segments[index];
      final span = TimelineSpan(
        oldStart + offset,
        oldStart + offset + segment.length,
      );
      final newLength = _scaled(segment.length, base / segment.rate);
      TimelineClip ramped(TimelineClip source, {required bool keepId}) {
        final piece = TimelineRangeRemoval.slice(
          source,
          span,
          newStart: cursor,
          first: index == 0,
          last: index == segments.length - 1,
          keepId: keepId,
        );
        return piece.copyWith(
          playbackRate: segment.rate,
          endTime: cursor + newLength,
          keyframes: TimelineKeyframeEditing.retime(piece, newLength),
          effectStack: piece.effectStack.retimed(piece.duration, newLength),
        );
      }

      pieces.add(ramped(clip, keepId: index == 0));
      if (partner != null) {
        partnerPieces.add(ramped(partner, keepId: index == 0));
      }
      boundaries.add((
        oldStart: span.start,
        oldEnd: span.end,
        newStart: cursor,
        newEnd: cursor + newLength,
      ));
      slices.add((
        offset: offset,
        length: segment.length,
        newLength: newLength,
      ));
      cursor += newLength;
      offset += segment.length;
    }
    final newEnd = cursor;
    final delta = newEnd - oldEnd;
    final isBase = track.section == TimelineTrackSection.baseVideo;
    final rippleTrackIds = {track.id, ?partnerTrack?.id};

    // Old timeline time → new timeline time. Inside the clip the mapping is
    // piecewise linear; after it, time shifts by the ramp's length change.
    Duration mapTime(Duration time, {required bool ripple}) {
      if (time <= oldStart) return time;
      if (time >= oldEnd) return ripple ? time + delta : time;
      for (final boundary in boundaries) {
        if (time <= boundary.oldEnd) {
          final oldLength = boundary.oldEnd - boundary.oldStart;
          final newLength = boundary.newEnd - boundary.newStart;
          final fraction = oldLength <= Duration.zero
              ? 0.0
              : (time - boundary.oldStart).inMicroseconds /
                    oldLength.inMicroseconds;
          return boundary.newStart +
              Duration(
                microseconds: (newLength.inMicroseconds * fraction).round(),
              );
        }
      }
      return newEnd;
    }

    // Link each video piece to the audio piece covering the same moment.
    if (partner != null) {
      for (var i = 0; i < pieces.length; i++) {
        pieces[i] = pieces[i].copyWith(linkedClipId: partnerPieces[i].id);
        partnerPieces[i] = partnerPieces[i].copyWith(
          linkedClipId: pieces[i].id,
          separatedFromClipId: pieces[i].id,
        );
      }
    }

    // Group the pieces so they select and move as one clip.
    final allPieceIds = [
      ...pieces.map((piece) => piece.id),
      ...partnerPieces.map((piece) => piece.id),
    ];
    final existingGroupId = clip.groupId;
    final groups = <TimelineGroup>[];
    String groupId;
    if (existingGroupId != null &&
        timeline.groups.any((group) => group.id == existingGroupId)) {
      groupId = existingGroupId;
      for (final group in timeline.groups) {
        if (group.id != existingGroupId) {
          groups.add(group);
          continue;
        }
        groups.add(
          group.copyWith(
            clipIds: [
              ...group.clipIds.where(
                (id) => id != clip.id && id != partner?.id,
              ),
              ...allPieceIds,
            ],
          ),
        );
      }
    } else {
      final group = TimelineGroup(
        name: '${preset.label} ramp',
        clipIds: allPieceIds,
      );
      groupId = group.id;
      groups
        ..addAll(timeline.groups)
        ..add(group);
    }

    final nextTracks = <TimelineTrack>[];
    for (final candidateTrack in timeline.tracks) {
      final ripple = isBase || rippleTrackIds.contains(candidateTrack.id);
      final clips = <TimelineClip>[];
      var moved = false;
      for (final candidate in candidateTrack.clips) {
        if (candidate.id == clip.id) {
          clips.addAll(pieces.map((piece) => piece.copyWith(groupId: groupId)));
          moved = true;
          continue;
        }
        if (partner != null && candidate.id == partner.id) {
          clips.addAll(
            partnerPieces.map((piece) => piece.copyWith(groupId: groupId)),
          );
          moved = true;
          continue;
        }
        final isCaption = candidate.type == TimelineTrackType.subtitle;
        final followsClip =
            isCaption && (isBase || candidate.linkedClipId == clip.id);
        if (followsClip) {
          final start = mapTime(candidate.startTime, ripple: ripple);
          var end = mapTime(candidate.endTime, ripple: ripple);
          if (end < start + const Duration(milliseconds: 80)) {
            end = start + const Duration(milliseconds: 80);
          }
          if (start != candidate.startTime || end != candidate.endTime) {
            moved = true;
            clips.add(candidate.copyWith(startTime: start, endTime: end));
          } else {
            clips.add(candidate);
          }
          continue;
        }
        if (ripple && candidate.startTime >= oldEnd && delta != Duration.zero) {
          moved = true;
          clips.add(
            candidate.copyWith(
              startTime: candidate.startTime + delta,
              endTime: candidate.endTime + delta,
            ),
          );
          continue;
        }
        clips.add(candidate);
      }
      if (moved && candidateTrack.isLocked) {
        return TimelineSpeedRampResult.failure(
          'Unlock "${candidateTrack.name}": the ramp changes this clip\'s '
          'length and would move it.',
        );
      }
      clips.sort((a, b) => a.startTime.compareTo(b.startTime));
      nextTracks.add(candidateTrack.copyWith(clips: clips));
    }

    // Clip-scoped effect containers follow their piece, retimed.
    final containers = <EditorEffectContainer>[];
    for (final container in timeline.effectContainers) {
      final scoped =
          container.scope == EditorEffectScope.clip ||
          container.scope == EditorEffectScope.adjustmentLayer;
      final targets = container.targetId == clip.id
          ? pieces
          : partner != null && container.targetId == partner.id
          ? partnerPieces
          : null;
      if (!scoped || targets == null) {
        containers.add(container);
        continue;
      }
      for (var i = 0; i < targets.length; i++) {
        final slice = slices[i];
        final stack = container.stack
            .splitAt(slice.offset)
            .trailing
            .splitAt(slice.length)
            .leading
            .retimed(slice.length, slice.newLength);
        containers.add(
          i == 0
              ? container.copyWith(stack: stack)
              : EditorEffectContainer(
                  scope: container.scope,
                  targetId: targets[i].id,
                  label: container.label,
                  enabled: container.enabled,
                  stack: stack.cloneWithNewIds(),
                ),
        );
      }
    }

    final workspace = timeline.workspaceSettings;
    Duration? mapOptional(Duration? value) =>
        value == null ? null : mapTime(value, ripple: isBase);
    final nextTimeline = timeline
        .copyWith(
          tracks: nextTracks,
          groups: groups,
          effectContainers: containers,
          markers: isBase
              ? timeline.markers
                    .map(
                      (marker) => marker.copyWith(
                        position: mapTime(marker.position, ripple: true),
                      ),
                    )
                    .toList()
              : timeline.markers,
          workspaceSettings: workspace.copyWith(
            workAreaStart: mapOptional(workspace.workAreaStart),
            workAreaEnd: mapOptional(workspace.workAreaEnd),
          ),
        )
        .prunedRelationships();

    final originals = {for (final entry in entries) entry.id: entry};
    final captionFollows = <String>{
      for (final candidateTrack in timeline.tracks)
        for (final candidate in candidateTrack.clips)
          if (candidate.type == TimelineTrackType.subtitle &&
              (isBase || candidate.linkedClipId == clip.id))
            candidate.id,
    };
    final nextEntries = nextTimeline.subtitleEntries.map((cue) {
      final original = originals[cue.id];
      if (original == null) return cue;
      final words = captionFollows.contains(cue.id)
          ? original.words?.map((word) {
              final start = mapTime(word.startTime, ripple: isBase);
              final end = mapTime(word.endTime, ripple: isBase);
              return WordTiming(
                word: word.word,
                startTime: start < cue.startTime ? cue.startTime : start,
                endTime: end > cue.endTime ? cue.endTime : end,
              );
            }).toList()
          : original.words;
      return cue.copyWith(
        confidenceScore: original.confidenceScore,
        words: words,
      );
    }).toList();

    return TimelineSpeedRampResult._(
      timeline: nextTimeline,
      entries: nextEntries,
      pieceIds: allPieceIds,
    );
  }

  static double _baseRate(TimelineClip clip) =>
      clip.playbackRate > 0 ? clip.playbackRate : 1.0;

  static Duration _scaled(Duration value, double factor) =>
      Duration(microseconds: (value.inMicroseconds * factor).round());

  static bool _mirrors(TimelineClip video, TimelineClip audio) =>
      audio.type == TimelineTrackType.audio &&
      audio.startTime == video.startTime &&
      audio.endTime == video.endTime &&
      audio.sourceStartTime == video.sourceStartTime &&
      (audio.playbackRate - video.playbackRate).abs() < 0.0001 &&
      audio.isReversed == video.isReversed;

  /// Equal source segments, in old timeline time, with the most segments
  /// that still leaves every ramped piece at least [minimumPiece] long.
  static List<({Duration length, double rate})>? _segmentsFor(
    TimelineClip clip,
    SpeedRampPreset preset,
  ) {
    final base = _baseRate(clip);
    final total = clip.duration;
    for (var count = maxSegments; count >= minSegments; count--) {
      final planned = plan(preset, baseRate: base, segments: count);
      final segments = <({Duration length, double rate})>[];
      var consumed = Duration.zero;
      for (var i = 0; i < planned.length; i++) {
        final end = i == planned.length - 1
            ? total
            : Duration(
                microseconds: (total.inMicroseconds * planned[i].end).round(),
              );
        segments.add((length: end - consumed, rate: planned[i].rate));
        consumed = end;
      }
      final shortest = segments
          .map((segment) => _scaled(segment.length, base / segment.rate))
          .reduce((a, b) => a < b ? a : b);
      if (shortest >= minimumPiece) return segments;
    }
    return null;
  }

  /// Exposed for the sheet's curve preview.
  static double clampRate(double rate) =>
      math.min(maxRate, math.max(minRate, rate));
}
