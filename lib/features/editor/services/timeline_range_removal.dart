import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import '../models/editor_effect_models.dart';
import '../models/subtitle_entry.dart';
import '../models/timeline_models.dart';
import '../models/word_timing.dart';
import 'timeline_keyframe_editing.dart';

/// A half-open span of timeline time, `[start, end)`.
class TimelineSpan {
  const TimelineSpan(this.start, this.end);

  final Duration start;
  final Duration end;

  Duration get duration => end - start;

  @override
  bool operator ==(Object other) =>
      other is TimelineSpan && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() =>
      'TimelineSpan(${start.inMilliseconds}ms–${end.inMilliseconds}ms)';
}

/// Result of [TimelineRangeRemoval.remove]: either the edited timeline and
/// captions, or the reason the edit cannot be made.
class TimelineRangeRemovalResult {
  const TimelineRangeRemovalResult._({
    this.timeline,
    this.entries,
    this.removed = Duration.zero,
    this.error,
  });

  final EditorTimeline? timeline;
  final List<SubtitleEntry>? entries;
  final Duration removed;
  final String? error;

  const TimelineRangeRemovalResult.failure(String reason)
    : this._(error: reason);

  bool get succeeded => timeline != null;
}

/// Removes spans of time from every track at once and closes the gaps
/// (a multi-range ripple delete). Used by jump cuts / silence removal.
///
/// Clips that cross a span edge are split with the same keyframe, effect and
/// source-offset rules as the razor tool. Separated audio, captions and
/// grouped clips stay attached to the matching piece of their partner, and
/// caption word timings move with their cues.
final class TimelineRangeRemoval {
  const TimelineRangeRemoval._();

  /// Pieces shorter than this are dropped rather than kept as slivers.
  static const Duration minimumPiece = Duration(milliseconds: 40);

  static TimelineRangeRemovalResult remove({
    required EditorTimeline timeline,
    required List<SubtitleEntry> entries,
    required Iterable<TimelineSpan> spans,
  }) {
    final ranges = normalize(spans, limit: timeline.duration);
    if (ranges.isEmpty) {
      return const TimelineRangeRemovalResult._(error: 'Nothing to remove.');
    }
    final firstStart = ranges.first.start;
    for (final track in timeline.tracks.where((track) => track.isLocked)) {
      if (track.clips.any((clip) => clip.endTime > firstStart)) {
        return TimelineRangeRemovalResult._(
          error:
              'Unlock "${track.name}" first: cutting time would move its clips.',
        );
      }
    }

    Duration map(Duration time) => mapTime(time, ranges);

    final piecesBySource = <String, List<TimelineClip>>{};
    final sourceByPiece = <String, String>{};
    final pieceSlices = <String, ({Duration offset, Duration length})>{};
    final nextTracks = <TimelineTrack>[];
    for (final track in timeline.tracks) {
      if (track.isLocked) {
        nextTracks.add(track);
        continue;
      }
      final clips = <TimelineClip>[];
      for (final clip in track.clips) {
        final keep = _keptSpans(clip.startTime, clip.endTime, ranges);
        final pieces = <TimelineClip>[];
        for (var index = 0; index < keep.length; index++) {
          final span = keep[index];
          final piece = slice(
            clip,
            span,
            newStart: map(span.start),
            first: index == 0 && span.start == clip.startTime,
            last: index == keep.length - 1 && span.end == clip.endTime,
            keepId: index == 0,
          );
          pieces.add(piece);
          sourceByPiece[piece.id] = clip.id;
          pieceSlices[piece.id] = (
            offset: span.start - clip.startTime,
            length: span.duration,
          );
        }
        piecesBySource[clip.id] = pieces;
        clips.addAll(pieces);
      }
      nextTracks.add(track.copyWith(clips: clips));
    }

    // Re-point relationships at the partner piece that overlaps in time.
    String? partner(String? id, TimelineClip piece) {
      if (id == null) return null;
      final candidates = piecesBySource[id];
      if (candidates == null) return id; // Locked or untouched clip.
      if (candidates.isEmpty) return null;
      TimelineClip? best;
      var bestOverlap = -1;
      for (final candidate in candidates) {
        final overlap =
            (math.min(
                      candidate.endTime.inMicroseconds,
                      piece.endTime.inMicroseconds,
                    ) -
                    math.max(
                      candidate.startTime.inMicroseconds,
                      piece.startTime.inMicroseconds,
                    ))
                .toInt();
        if (overlap > bestOverlap) {
          bestOverlap = overlap;
          best = candidate;
        }
      }
      return best?.id;
    }

    final linkedTracks = nextTracks.map((track) {
      if (track.isLocked) return track;
      return track.copyWith(
        clips: track.clips.map((clip) {
          final linked = partner(clip.linkedClipId, clip);
          final separated = partner(clip.separatedFromClipId, clip);
          return clip.copyWith(
            linkedClipId: linked,
            clearLinkedClipId: linked == null,
            separatedFromClipId: separated,
            clearSeparatedFromClipId: separated == null,
          );
        }).toList()..sort((a, b) => a.startTime.compareTo(b.startTime)),
      );
    }).toList();

    List<String> expandIds(Iterable<String> ids) => [
      for (final id in ids) ...?piecesBySource[id]?.map((piece) => piece.id),
      for (final id in ids)
        if (!piecesBySource.containsKey(id)) id,
    ];

    final containers = <EditorEffectContainer>[];
    for (final container in timeline.effectContainers) {
      final pieces = piecesBySource[container.targetId];
      final clipScoped =
          container.scope == EditorEffectScope.clip ||
          container.scope == EditorEffectScope.adjustmentLayer;
      if (!clipScoped || pieces == null) {
        containers.add(container);
        continue;
      }
      for (var index = 0; index < pieces.length; index++) {
        final slice = pieceSlices[pieces[index].id]!;
        final stack = container.stack
            .splitAt(slice.offset)
            .trailing
            .splitAt(slice.length)
            .leading;
        containers.add(
          index == 0
              ? container.copyWith(stack: stack)
              : EditorEffectContainer(
                  scope: container.scope,
                  targetId: pieces[index].id,
                  label: container.label,
                  enabled: container.enabled,
                  stack: stack.cloneWithNewIds(),
                ),
        );
      }
    }

    final workspace = timeline.workspaceSettings;
    Duration? mapOptional(Duration? value) => value == null ? null : map(value);
    final nextIn = mapOptional(workspace.workAreaStart);
    final nextOut = mapOptional(workspace.workAreaEnd);
    final collapsed = nextIn != null && nextOut != null && nextOut <= nextIn;

    final nextTimeline = timeline
        .copyWith(
          tracks: linkedTracks,
          groups: timeline.groups
              .map((group) => group.copyWith(clipIds: expandIds(group.clipIds)))
              .toList(),
          compoundClips: timeline.compoundClips
              .map(
                (compound) =>
                    compound.copyWith(clipIds: expandIds(compound.clipIds)),
              )
              .toList(),
          effectContainers: containers,
          markers: timeline.markers
              .where((marker) => !_inside(marker.position, ranges))
              .map((marker) => marker.copyWith(position: map(marker.position)))
              .toList(),
          workspaceSettings: workspace.copyWith(
            workAreaStart: nextIn,
            workAreaEnd: nextOut,
            clearWorkAreaStart: collapsed,
            clearWorkAreaEnd: collapsed,
          ),
        )
        .prunedRelationships();

    final originals = {for (final entry in entries) entry.id: entry};
    // Cues that lose words get their text rebuilt from the words they keep,
    // so a split cue does not show the whole old sentence twice. A piece
    // left with no words at all (a cue's silent tail) is dropped.
    final retexted = <String, String>{};
    final emptied = <String>{};
    final nextEntries = <SubtitleEntry>[];
    for (final cue in nextTimeline.subtitleEntries) {
      final original = originals[sourceByPiece[cue.id] ?? cue.id];
      if (original == null) {
        nextEntries.add(cue);
        continue;
      }
      final originalWords = original.words;
      if (originalWords == null) {
        nextEntries.add(
          cue.copyWith(confidenceScore: original.confidenceScore),
        );
        continue;
      }
      // A word leaves the text only when the cut removed it or it belongs to
      // another piece of a split cue. Zero-length timings and timings past a
      // hand-trimmed cue's edge are not cut words, so they keep their text.
      final pieces = piecesBySource[original.id] ?? const <TimelineClip>[];
      bool ownedByThisPiece(Duration start, Duration end) {
        if (pieces.length <= 1) return true;
        String? owner;
        int? bestScore;
        for (final piece in pieces) {
          // Overlap with the piece; negative is the distance to it.
          final int score =
              math.min(end.inMicroseconds, piece.endTime.inMicroseconds) -
              math.max(start.inMicroseconds, piece.startTime.inMicroseconds);
          if (bestScore == null || score > bestScore) {
            bestScore = score;
            owner = piece.id;
          }
        }
        return owner == cue.id;
      }

      final keptIndexes = <int>[];
      final words = <WordTiming>[];
      for (var index = 0; index < originalWords.length; index++) {
        final word = originalWords[index];
        if (_fullyInside(word.startTime, word.endTime, ranges)) continue;
        final start = map(word.startTime);
        final end = map(word.endTime);
        if (!ownedByThisPiece(start, end)) continue;
        keptIndexes.add(index);
        final mapped = WordTiming(
          word: word.word,
          startTime: start < cue.startTime ? cue.startTime : start,
          endTime: end > cue.endTime ? cue.endTime : end,
        );
        if (mapped.endTime > mapped.startTime &&
            mapped.startTime < cue.endTime &&
            mapped.endTime > cue.startTime) {
          words.add(mapped);
        }
      }
      var text = cue.text;
      if (keptIndexes.length < originalWords.length) {
        if (keptIndexes.isEmpty) {
          emptied.add(cue.id);
          continue;
        }
        text = _keptText(original.text, originalWords, keptIndexes);
        if (text != cue.text) retexted[cue.id] = text;
      }
      nextEntries.add(
        cue.copyWith(
          text: text,
          confidenceScore: original.confidenceScore,
          words: words,
        ),
      );
    }
    final finalTimeline = retexted.isEmpty && emptied.isEmpty
        ? nextTimeline
        : nextTimeline
              .copyWith(
                tracks: nextTimeline.tracks.map((track) {
                  if (track.type != TimelineTrackType.subtitle) return track;
                  return track.copyWith(
                    clips: [
                      for (final clip in track.clips)
                        if (!emptied.contains(clip.id))
                          retexted.containsKey(clip.id)
                              ? clip.copyWith(text: retexted[clip.id])
                              : clip,
                    ],
                  );
                }).toList(),
              )
              .prunedRelationships();

    final removed = ranges.fold<Duration>(
      Duration.zero,
      (total, span) => total + span.duration,
    );
    return TimelineRangeRemovalResult._(
      timeline: finalTimeline,
      entries: nextEntries,
      removed: removed,
    );
  }

  /// Sorts, clamps to `[0, limit)` and merges overlapping or touching spans.
  static List<TimelineSpan> normalize(
    Iterable<TimelineSpan> spans, {
    required Duration limit,
  }) {
    final sorted =
        spans
            .map(
              (span) => TimelineSpan(
                span.start < Duration.zero ? Duration.zero : span.start,
                span.end > limit ? limit : span.end,
              ),
            )
            .where((span) => span.end > span.start)
            .toList()
          ..sort((a, b) => a.start.compareTo(b.start));
    final merged = <TimelineSpan>[];
    for (final span in sorted) {
      if (merged.isNotEmpty && span.start <= merged.last.end) {
        final last = merged.removeLast();
        merged.add(
          TimelineSpan(last.start, span.end > last.end ? span.end : last.end),
        );
      } else {
        merged.add(span);
      }
    }
    return merged;
  }

  /// Where [time] lands once [ranges] (normalized) are removed.
  static Duration mapTime(Duration time, List<TimelineSpan> ranges) {
    var shift = Duration.zero;
    for (final span in ranges) {
      if (time <= span.start) break;
      if (time < span.end) return span.start - shift;
      shift += span.duration;
    }
    return time - shift;
  }

  /// The caption text for the words at [kept] (indexes into [words]). Uses
  /// the cue's own wording, punctuation and casing when its text lines up
  /// word for word; otherwise joins the timed words.
  static String _keptText(String text, List<WordTiming> words, List<int> kept) {
    final tokens = text
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .toList();
    final source = tokens.length == words.length
        ? tokens
        : words.map((word) => word.word.trim()).toList();
    return kept
        .map((index) => source[index])
        .where((token) => token.isNotEmpty)
        .join(' ');
  }

  static bool _inside(Duration time, List<TimelineSpan> ranges) =>
      ranges.any((span) => time >= span.start && time < span.end);

  static bool _fullyInside(
    Duration start,
    Duration end,
    List<TimelineSpan> ranges,
  ) => ranges.any((span) => start >= span.start && end <= span.end);

  static List<TimelineSpan> _keptSpans(
    Duration start,
    Duration end,
    List<TimelineSpan> ranges,
  ) {
    final kept = <TimelineSpan>[];
    var cursor = start;
    for (final span in ranges) {
      if (span.end <= cursor) continue;
      if (span.start >= end) break;
      if (span.start > cursor) kept.add(TimelineSpan(cursor, span.start));
      cursor = span.end > cursor ? span.end : cursor;
      if (cursor >= end) break;
    }
    if (cursor < end) kept.add(TimelineSpan(cursor, end));
    return kept.where((span) => span.duration >= minimumPiece).toList();
  }

  /// The part of [clip] inside [span] (timeline time), starting at [newStart].
  /// Source range, keyframes, effects, fades and transitions follow the cut.
  static TimelineClip slice(
    TimelineClip clip,
    TimelineSpan span, {
    required Duration newStart,
    required bool first,
    required bool last,
    required bool keepId,
  }) {
    final offset = span.start - clip.startTime;
    final length = span.duration;
    if (offset == Duration.zero && length == clip.duration) {
      return clip.copyWith(startTime: newStart, endTime: newStart + length);
    }
    final rate = clip.playbackRate <= 0 ? 1.0 : clip.playbackRate;
    final sourceOffset = Duration(
      microseconds: (offset.inMicroseconds * rate).round(),
    );
    final sourceLength = Duration(
      microseconds: math.max(1, (length.inMicroseconds * rate).round()),
    );
    final Duration sourceStart;
    final Duration sourceDuration;
    if (clip.freezeFrame) {
      sourceStart = clip.sourceStartTime;
      sourceDuration = clip.sourceDuration;
    } else if (clip.isReversed) {
      // Reversed media plays its source backwards: the end of the clip shows
      // the start of the used source range.
      final total = clip.sourceDuration;
      final fromEnd = total - sourceOffset - sourceLength;
      sourceStart =
          clip.sourceStartTime + (fromEnd.isNegative ? Duration.zero : fromEnd);
      sourceDuration = sourceLength;
    } else {
      sourceStart = clip.sourceStartTime + sourceOffset;
      sourceDuration = sourceLength;
    }
    var keyframes = clip.keyframes;
    if (keyframes.isNotEmpty) {
      final trailing = offset == Duration.zero
          ? keyframes
          : TimelineKeyframeEditing.split(clip, offset).trailing;
      final rebased = clip.copyWith(
        startTime: span.start,
        endTime: clip.endTime,
        keyframes: trailing,
      );
      keyframes = TimelineKeyframeEditing.split(rebased, length).leading;
    }
    final effects = clip.effectStack
        .splitAt(offset)
        .trailing
        .splitAt(length)
        .leading;
    return clip.copyWith(
      id: keepId ? clip.id : const Uuid().v4(),
      startTime: newStart,
      endTime: newStart + length,
      sourceStartTime: sourceStart,
      sourceDuration: sourceDuration,
      keyframes: keyframes,
      effectStack: effects,
      introTransition: first ? null : const ClipTransition(),
      outroTransition: last ? null : const ClipTransition(),
      audioMix: clip.audioMix.copyWith(
        fadeInMs: first ? null : 0,
        fadeOutMs: last ? null : 0,
      ),
    );
  }
}
