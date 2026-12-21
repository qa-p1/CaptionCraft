import '../models/timeline_models.dart';

/// What labelling a selection did.
class ClipColorLabelResult {
  const ClipColorLabelResult({
    required this.timeline,
    required this.changed,
    required this.locked,
  });

  final EditorTimeline timeline;

  /// Clips that took the label.
  final int changed;

  /// Selected clips left alone because their track is locked.
  final int locked;
}

/// Colour labels for many clips at once.
class ClipColorLabels {
  ClipColorLabels._();

  /// Sets [label] on every clip in [clipIds] that is not on a locked track.
  /// Apply the returned timeline in one `setTimeline` for one undo step.
  static ClipColorLabelResult apply(
    EditorTimeline timeline, {
    required Set<String> clipIds,
    required ClipColorLabel label,
  }) {
    var changed = 0;
    var locked = 0;
    final tracks = <TimelineTrack>[];
    for (final track in timeline.tracks) {
      final selected = track.clips.where((clip) => clipIds.contains(clip.id));
      if (selected.isEmpty) {
        tracks.add(track);
      } else if (track.isLocked) {
        locked += selected.length;
        tracks.add(track);
      } else {
        changed += selected.where((clip) => clip.colorLabel != label).length;
        tracks.add(
          track.copyWith(
            clips: [
              for (final clip in track.clips)
                clipIds.contains(clip.id) && clip.colorLabel != label
                    ? clip.copyWith(colorLabel: label)
                    : clip,
            ],
          ),
        );
      }
    }
    return ClipColorLabelResult(
      timeline: changed == 0 ? timeline : timeline.copyWith(tracks: tracks),
      changed: changed,
      locked: locked,
    );
  }

  /// The label every clip in [clipIds] shares, or null when they differ or
  /// none are found.
  static ClipColorLabel? commonLabel(
    EditorTimeline timeline,
    Set<String> clipIds,
  ) {
    ClipColorLabel? common;
    for (final track in timeline.tracks) {
      for (final clip in track.clips) {
        if (!clipIds.contains(clip.id)) continue;
        if (common == null) {
          common = clip.colorLabel;
        } else if (common != clip.colorLabel) {
          return null;
        }
      }
    }
    return common;
  }
}
