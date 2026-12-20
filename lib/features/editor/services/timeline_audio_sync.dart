import '../../../core/utils/audio_sync_service.dart';
import '../models/subtitle_entry.dart';
import '../models/timeline_models.dart';
import '../models/word_timing.dart';

/// The clips a "Sync by audio" run works on, or why it cannot run.
class AudioSyncSelection {
  const AudioSyncSelection._({
    this.clips = const [],
    this.reference,
    this.error,
  });

  const AudioSyncSelection.failure(String reason) : this._(error: reason);

  /// Clips to analyse, in track order; [reference] is one of them.
  final List<TimelineClip> clips;
  final TimelineClip? reference;
  final String? error;
}

/// Result of [TimelineAudioSync.apply].
class TimelineAudioSyncResult {
  const TimelineAudioSyncResult._({
    this.timeline,
    this.entries,
    this.movedClipIds = const {},
    this.error,
  });

  const TimelineAudioSyncResult.failure(String reason) : this._(error: reason);

  final EditorTimeline? timeline;
  final List<SubtitleEntry>? entries;

  /// Every clip that moved, companions included. Empty when already in sync.
  final Set<String> movedClipIds;
  final String? error;

  bool get succeeded => timeline != null;
}

/// Lines clips up by their audio (multicam prep): picks the clips from a
/// selection and moves each one, with everything attached to it, so that
/// its audio matches the reference clip.
final class TimelineAudioSync {
  const TimelineAudioSync._();

  /// Chooses which selected clips take part. Separated audio folds into its
  /// selected video; clips without audio are ignored. The reference is the
  /// clip on the base video track if one is selected, otherwise the first
  /// clip in track order.
  static AudioSyncSelection resolveSelection(
    EditorTimeline timeline,
    Iterable<String> selectedIds,
  ) {
    final ids = selectedIds.toSet();
    final entries = <(TimelineTrack, TimelineClip)>[
      for (final track in timeline.tracks)
        for (final clip in track.clips)
          if (ids.contains(clip.id) &&
              (clip.type == TimelineTrackType.video ||
                  clip.type == TimelineTrackType.audio) &&
              timeline.clipHasAudio(clip))
            (track, clip),
    ];
    final selected = entries.map((entry) => entry.$2.id).toSet();
    final kept = entries.where((entry) {
      final clip = entry.$2;
      if (clip.type != TimelineTrackType.audio) return true;
      final owner = clip.separatedAudioSourceClipId;
      return owner == null || !selected.contains(owner);
    }).toList();
    if (kept.length < 2) {
      return const AudioSyncSelection.failure(
        'Select two or more clips with audio, each on its own track.',
      );
    }
    final seenTracks = <String, TimelineClip>{};
    for (final (track, clip) in kept) {
      final other = seenTracks[track.id];
      if (other != null) {
        return AudioSyncSelection.failure(
          'Put each recording on its own track first: "${other.label}" and '
          '"${clip.label}" share "${track.name}".',
        );
      }
      seenTracks[track.id] = clip;
    }
    for (final (_, clip) in kept) {
      final reason = AudioSyncService.unsupportedReason(clip);
      if (reason != null) return AudioSyncSelection.failure(reason);
    }
    final reference =
        kept
            .where(
              (entry) => entry.$1.section == TimelineTrackSection.baseVideo,
            )
            .map((entry) => entry.$2)
            .firstOrNull ??
        kept.first.$2;
    for (final (_, clip) in kept) {
      if ((clip.playbackRate - reference.playbackRate).abs() > 0.001) {
        return AudioSyncSelection.failure(
          '"${clip.label}" plays at ${_rate(clip.playbackRate)} and '
          '"${reference.label}" at ${_rate(reference.playbackRate)}. '
          'Set them to the same speed first.',
        );
      }
    }
    return AudioSyncSelection._(
      clips: kept.map((entry) => entry.$2).toList(),
      reference: reference,
    );
  }

  /// Where [clip] has to start so its audio lines up with [reference], given
  /// the [offset] found between their analysed source ranges (an event at t
  /// in the clip's audio is at t + offset in the reference's). Both clips
  /// play at the same rate.
  static Duration targetStart({
    required TimelineClip reference,
    required TimelineClip clip,
    required Duration offset,
  }) {
    final rate = reference.playbackRate <= 0 ? 1.0 : reference.playbackRate;
    return reference.startTime +
        Duration(microseconds: (offset.inMicroseconds / rate).round());
  }

  /// Moves each clip in [starts] (id → new start) together with its linked
  /// or separated media, linked captions and group, as one edit. Refuses
  /// rather than overlapping another clip, touching a locked track or going
  /// before 0:00. Nothing linked to [referenceId] may move.
  static TimelineAudioSyncResult apply({
    required EditorTimeline timeline,
    required List<SubtitleEntry> entries,
    required Map<String, Duration> starts,
    String? referenceId,
  }) {
    final byId = <String, (TimelineTrack, TimelineClip)>{
      for (final track in timeline.tracks)
        for (final clip in track.clips) clip.id: (track, clip),
    };

    // Each requested clip plus everything that travels with it.
    final deltas = <String, Duration>{};
    final ownerOf = <String, String>{};
    for (final MapEntry(key: id, value: start) in starts.entries) {
      final entry = byId[id];
      if (entry == null) {
        return const TimelineAudioSyncResult.failure(
          'A clip to sync is no longer on the timeline.',
        );
      }
      final clip = entry.$2;
      final delta = start - clip.startTime;
      for (final member in _companions(timeline, clip.id)) {
        if (member == referenceId) {
          final reference = byId[referenceId]!.$2;
          return TimelineAudioSyncResult.failure(
            '"${clip.label}" is linked to the reference "${reference.label}", '
            'so it cannot move to match it.',
          );
        }
        final owner = ownerOf[member];
        if (owner != null && owner != id) {
          final first = byId[owner]!.$2.label;
          return TimelineAudioSyncResult.failure(
            '"$first" and "${clip.label}" are linked, so they cannot be '
            'synced separately. Select only one of them.',
          );
        }
        ownerOf[member] = id;
        deltas[member] = delta;
      }
    }
    deltas.removeWhere((_, delta) => delta == Duration.zero);
    if (deltas.isEmpty) {
      return TimelineAudioSyncResult._(timeline: timeline, entries: entries);
    }

    for (final MapEntry(key: id, value: delta) in deltas.entries) {
      final (track, clip) = byId[id]!;
      if (track.isLocked) {
        return TimelineAudioSyncResult.failure(
          'Unlock "${track.name}" first: syncing would move "${clip.label}".',
        );
      }
      if (clip.startTime + delta < Duration.zero) {
        final owner = byId[ownerOf[id]]!.$2;
        return TimelineAudioSyncResult.failure(
          'Syncing would move "${owner.label}" before the start of the '
          'timeline. Move the other clips later first.',
        );
      }
    }

    final nextTracks = <TimelineTrack>[];
    for (final track in timeline.tracks) {
      if (!track.clips.any((clip) => deltas.containsKey(clip.id))) {
        nextTracks.add(track);
        continue;
      }
      final clips = [
        for (final clip in track.clips)
          deltas.containsKey(clip.id)
              ? clip.copyWith(
                  startTime: clip.startTime + deltas[clip.id]!,
                  endTime: clip.endTime + deltas[clip.id]!,
                )
              : clip,
      ];
      for (final moved in clips.where((clip) => deltas.containsKey(clip.id))) {
        for (final other in clips) {
          if (other.id == moved.id) continue;
          final overlaps =
              moved.startTime < other.endTime &&
              other.startTime < moved.endTime;
          if (!overlaps) continue;
          return TimelineAudioSyncResult.failure(
            'Syncing would overlap "${other.label}" on "${track.name}". '
            'Make room there and try again.',
          );
        }
      }
      clips.sort((a, b) => a.startTime.compareTo(b.startTime));
      nextTracks.add(track.copyWith(clips: clips));
    }

    final nextEntries = entries.map((entry) {
      final delta = deltas[entry.id];
      if (delta == null) return entry;
      return entry.copyWith(
        startTime: entry.startTime + delta,
        endTime: entry.endTime + delta,
        words: entry.words
            ?.map(
              (word) => WordTiming(
                word: word.word,
                startTime: word.startTime + delta,
                endTime: word.endTime + delta,
              ),
            )
            .toList(),
      );
    }).toList();

    return TimelineAudioSyncResult._(
      timeline: timeline.copyWith(tracks: nextTracks),
      entries: nextEntries,
      movedClipIds: deltas.keys.toSet(),
    );
  }

  /// [clipId] and every clip that moves with it: linked or separated media
  /// (both directions), captions linked to any of them, and group members.
  static Set<String> _companions(EditorTimeline timeline, String clipId) {
    final all = timeline.tracks.expand((track) => track.clips).toList();
    final existing = {for (final clip in all) clip.id};
    final groupsById = {for (final group in timeline.groups) group.id: group};
    final ids = <String>{clipId};
    var changed = true;
    while (changed) {
      changed = false;
      for (final clip in all) {
        if (ids.contains(clip.id)) {
          for (final related in [
            clip.linkedClipId,
            clip.separatedFromClipId,
            ...?groupsById[clip.groupId]?.clipIds,
          ]) {
            if (related != null &&
                existing.contains(related) &&
                ids.add(related)) {
              changed = true;
            }
          }
          continue;
        }
        if (ids.contains(clip.linkedClipId) ||
            ids.contains(clip.separatedFromClipId)) {
          ids.add(clip.id);
          changed = true;
        }
      }
    }
    return ids;
  }

  static String _rate(double rate) {
    final text = rate == rate.roundToDouble()
        ? rate.toStringAsFixed(0)
        : rate.toStringAsFixed(2);
    return '$text×';
  }
}
