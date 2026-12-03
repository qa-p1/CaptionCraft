part of '../editor_screen.dart';

String _audioFadeShapeLabel(AudioFadeShape shape) {
  return switch (shape) {
    AudioFadeShape.linear => 'Linear',
    AudioFadeShape.logarithmic => 'Logarithmic',
    AudioFadeShape.exponential => 'Exponential',
    AudioFadeShape.sCurve => 'Smooth S-curve',
  };
}

double _linearGainToDb(double gain) {
  if (gain <= 0.001) return -60;
  return (20 * math.log(gain) / math.ln10).clamp(-60.0, 6.0).toDouble();
}

double _dbToLinearGain(double decibels) {
  if (decibels <= -60) return 0;
  return math.pow(10, decibels.clamp(-60.0, 6.0) / 20).toDouble();
}

@visibleForTesting
EditorTimeline applyAudioCrossfadeForTesting({
  required EditorTimeline timeline,
  required String firstClipId,
  required String secondClipId,
  required Duration duration,
}) {
  if (firstClipId == secondClipId) {
    throw ArgumentError('Select two different audio clips.');
  }
  (TimelineTrack, TimelineClip)? locate(String id) {
    for (final track in timeline.tracks) {
      for (final clip in track.clips) {
        if (clip.id == id) return (track, clip);
      }
    }
    return null;
  }

  var first = locate(firstClipId);
  var second = locate(secondClipId);
  if (first == null || second == null) {
    throw ArgumentError('Both crossfade clips must still exist.');
  }
  if (first.$2.startTime > second.$2.startTime) {
    final swap = first;
    first = second;
    second = swap;
  }
  if (first.$1.isLocked || second.$1.isLocked) {
    throw StateError('Unlock both audio tracks before crossfading.');
  }
  if (first.$2.type != TimelineTrackType.audio ||
      second.$2.type != TimelineTrackType.audio) {
    throw StateError('Crossfades require two independent audio clips.');
  }
  if (first.$2.linkedClipId != null || second.$2.linkedClipId != null) {
    throw StateError('Unlink separated video audio before crossfading it.');
  }
  final maximumMs = math.min(
    first.$2.duration.inMilliseconds ~/ 2,
    second.$2.duration.inMilliseconds ~/ 2,
  );
  if (maximumMs <= 0) throw StateError('The selected clips are too short.');
  final fadeMs = duration.inMilliseconds.clamp(1, maximumMs).toInt();
  final fadeDuration = Duration(milliseconds: fadeMs);
  final movedSecond = second.$2.copyWith(
    startTime: first.$2.endTime - fadeDuration,
    endTime: first.$2.endTime - fadeDuration + second.$2.duration,
    audioMix: second.$2.audioMix.copyWith(
      fadeInMs: fadeMs,
      fadeInShape: AudioFadeShape.sCurve,
      clearLoudnessAnalysis: true,
    ),
  );
  var tracks = timeline.tracks.map((track) {
    final clips = <TimelineClip>[];
    for (final clip in track.clips) {
      if (clip.id == second!.$2.id) continue;
      clips.add(
        clip.id == first!.$2.id
            ? clip.copyWith(
                audioMix: clip.audioMix.copyWith(
                  fadeOutMs: fadeMs,
                  fadeOutShape: AudioFadeShape.sCurve,
                  clearLoudnessAnalysis: true,
                ),
              )
            : clip,
      );
    }
    return track.copyWith(clips: clips);
  }).toList();

  TimelineTrack? destination;
  for (final track in tracks) {
    if (track.id == first.$1.id ||
        track.isLocked ||
        track.section != TimelineTrackSection.audio ||
        track.role != TimelineTrackRole.regular ||
        !track.acceptsClipType(TimelineTrackType.audio)) {
      continue;
    }
    final candidate = movedSecond.copyWith(trackId: track.id);
    if (track.canPlaceClip(candidate)) {
      destination = track;
      break;
    }
  }
  var working = timeline.copyWith(tracks: tracks);
  if (destination == null) {
    destination = TimelineTrack(
      name: timeline.nextTrackNameForSection(TimelineTrackSection.audio),
      type: TimelineTrackType.audio,
      section: TimelineTrackSection.audio,
    );
    working = working.insertTrackUsingEditorRules(destination);
    tracks = working.tracks;
  }
  final destinationId = destination.id;
  tracks = tracks.map((track) {
    if (track.id != destinationId) return track;
    return track.copyWith(
      clips: [...track.clips, movedSecond.copyWith(trackId: destinationId)]
        ..sort((a, b) => a.startTime.compareTo(b.startTime)),
    );
  }).toList();
  return working.copyWith(tracks: tracks);
}

@visibleForTesting
EditorTimeline fitAudioClipToDurationForTesting({
  required EditorTimeline timeline,
  required String clipId,
  required Duration targetDuration,
}) {
  TimelineTrack? sourceTrack;
  TimelineClip? sourceClip;
  for (final track in timeline.tracks) {
    for (final clip in track.clips) {
      if (clip.id == clipId) {
        sourceTrack = track;
        sourceClip = clip;
        break;
      }
    }
    if (sourceClip != null) break;
  }
  if (sourceTrack == null || sourceClip == null) {
    throw ArgumentError('The audio clip no longer exists.');
  }
  if (sourceTrack.isLocked || sourceClip.type != TimelineTrackType.audio) {
    throw StateError('Select an unlocked independent audio clip.');
  }
  if (targetDuration <= Duration.zero) {
    throw ArgumentError('Target duration must be greater than zero.');
  }
  final sourceSpanUs = sourceClip.sourceDuration > Duration.zero
      ? sourceClip.sourceDuration.inMicroseconds
      : (sourceClip.duration.inMicroseconds * sourceClip.playbackRate).round();
  final stretch =
      sourceSpanUs /
      math.max(1, targetDuration.inMicroseconds) /
      sourceClip.playbackRate;
  if (stretch < 0.25 || stretch > 4) {
    throw StateError(
      'This target requires ${stretch.toStringAsFixed(2)}× stretching; '
      'choose a duration within the supported 0.25×–4× range.',
    );
  }
  final oldDuration = sourceClip.duration;
  final updated = sourceClip.copyWith(
    endTime: sourceClip.startTime + targetDuration,
    audioMix: sourceClip.audioMix.copyWith(
      timeStretch: stretch,
      preservePitch: true,
      clearLoudnessAnalysis: true,
    ),
    keyframes: sourceClip.keyframes
        .map(
          (keyframe) => keyframe.copyWith(
            time: Duration(
              microseconds:
                  (keyframe.time.inMicroseconds *
                          targetDuration.inMicroseconds /
                          math.max(1, oldDuration.inMicroseconds))
                      .round(),
            ),
          ),
        )
        .toList(),
    effectStack: sourceClip.effectStack.retimed(oldDuration, targetDuration),
  );
  if (!sourceTrack.canPlaceClip(updated, ignoringClipId: sourceClip.id)) {
    throw StateError('The fitted clip would overlap another clip.');
  }
  return timeline.copyWith(
    tracks: timeline.tracks.map((track) {
      if (track.id != sourceTrack!.id) return track;
      return track.copyWith(
        clips: track.clips
            .map((clip) => clip.id == sourceClip!.id ? updated : clip)
            .toList(),
      );
    }).toList(),
  );
}

@visibleForTesting
EditorTimeline unlinkSeparatedAudioForTesting({
  required EditorTimeline timeline,
  required String audioClipId,
}) {
  return timeline.copyWith(
    tracks: timeline.tracks.map((track) {
      if (track.isLocked) return track;
      return track.copyWith(
        clips: track.clips.map((clip) {
          if (clip.id != audioClipId ||
              clip.type != TimelineTrackType.audio ||
              clip.linkedClipId == null) {
            return clip;
          }
          return clip.copyWith(
            separatedFromClipId: clip.separatedAudioSourceClipId,
            clearLinkedClipId: true,
          );
        }).toList(),
      );
    }).toList(),
  );
}

@visibleForTesting
EditorTimeline relinkSeparatedAudioForTesting({
  required EditorTimeline timeline,
  required String audioClipId,
  required String videoClipId,
}) {
  TimelineTrack? audioTrack;
  TimelineClip? audio;
  TimelineTrack? videoTrack;
  TimelineClip? video;
  for (final track in timeline.tracks) {
    for (final clip in track.clips) {
      if (clip.id == audioClipId) {
        audioTrack = track;
        audio = clip;
      }
      if (clip.id == videoClipId) {
        videoTrack = track;
        video = clip;
      }
    }
  }
  if (audioTrack == null ||
      audio == null ||
      videoTrack == null ||
      video == null) {
    throw ArgumentError('The source audio or video clip no longer exists.');
  }
  if (audioTrack.isLocked || videoTrack.isLocked) {
    throw StateError('Unlock both tracks before relinking audio.');
  }
  if (audio.type != TimelineTrackType.audio ||
      video.type != TimelineTrackType.video ||
      audio.assetId == null ||
      audio.assetId != video.assetId) {
    throw StateError('Audio can only be relinked to its source video asset.');
  }
  final sourceVideoId = audio.separatedAudioSourceClipId;
  if (sourceVideoId != null && sourceVideoId != video.id) {
    throw StateError(
      'Audio can only be relinked to its original source video.',
    );
  }
  for (final track in timeline.tracks) {
    for (final candidate in track.clips) {
      if (candidate.id != audio.id &&
          candidate.type == TimelineTrackType.audio &&
          candidate.separatedAudioSourceClipId == video.id) {
        throw StateError('That video already has a separated audio clip.');
      }
    }
  }
  final linkedAudio = syncSeparatedAudioTransport(
    audio: audio,
    updatedVideo: video,
    linkedClipId: video.id,
  );
  return timeline.copyWith(
    tracks: timeline.tracks.map((track) {
      return track.copyWith(
        clips: track.clips.map((clip) {
          if (clip.id == audio!.id) return linkedAudio;
          if (clip.id == video!.id) {
            return clip.copyWith(
              embeddedAudioSeparated: true,
              audioMix: clip.audioMix.copyWith(muted: true),
            );
          }
          return clip;
        }).toList(),
      );
    }).toList(),
  );
}

@visibleForTesting
EditorTimeline reattachSeparatedAudioForTesting({
  required EditorTimeline timeline,
  required String audioClipId,
}) {
  TimelineTrack? audioTrack;
  TimelineClip? audio;
  for (final track in timeline.tracks) {
    final candidate = track.clips
        .where((clip) => clip.id == audioClipId)
        .firstOrNull;
    if (candidate != null) {
      audioTrack = track;
      audio = candidate;
      break;
    }
  }
  final videoId = audio?.separatedAudioSourceClipId;
  if (audioTrack == null || audio == null || videoId == null) {
    throw StateError('The original source-video relationship is unavailable.');
  }
  TimelineTrack? videoTrack;
  TimelineClip? video;
  for (final track in timeline.tracks) {
    final candidate = track.clips
        .where((clip) => clip.id == videoId)
        .firstOrNull;
    if (candidate != null) {
      videoTrack = track;
      video = candidate;
      break;
    }
  }
  if (videoTrack == null ||
      video == null ||
      audioTrack.isLocked ||
      videoTrack.isLocked) {
    throw StateError('Unlock the linked audio and video tracks first.');
  }
  final bus = audioTrack.audioBusId == null
      ? null
      : timeline.audioBuses
            .where((candidate) => candidate.id == audioTrack!.audioBusId)
            .firstOrNull;
  final routedEffects = <EditorEffect>[
    ...audio.effectStack.effects,
    ...audioTrack.effectStack.effects.where(
      (effect) => effect.type.domain == EditorEffectDomain.audio,
    ),
    ...?bus?.effectStack.effects.where(
      (effect) => effect.type.domain == EditorEffectDomain.audio,
    ),
  ];
  final usedIds = <String>{
    for (final effect in video.effectStack.effects)
      if (effect.type.domain == EditorEffectDomain.visual) effect.id,
  };
  final mergedAudioEffects = <EditorEffect>[];
  for (final effect in routedEffects) {
    final resolved = usedIds.add(effect.id) ? effect : effect.cloneWithNewId();
    usedIds.add(resolved.id);
    mergedAudioEffects.add(resolved);
  }
  final routeGain = (audioTrack.audioGain * (bus?.gain ?? 1)).clamp(0.0, 4.0);
  final routePan = (audio.audioMix.pan + audioTrack.audioPan + (bus?.pan ?? 0))
      .clamp(-1.0, 1.0)
      .toDouble();
  final restoredMix = audio.audioMix.copyWith(
    volume: (audio.audioMix.volume * routeGain).clamp(0.0, 2.0),
    pan: routePan,
    muted: audio.audioMix.muted || audioTrack.isMuted || bus?.muted == true,
    clearLoudnessAnalysis: true,
  );
  final restoredVideo = video.copyWith(
    embeddedAudioSeparated: false,
    audioMix: restoredMix,
    effectStack: EditorEffectStack(
      effects: [
        ...video.effectStack.effects.where(
          (effect) => effect.type.domain == EditorEffectDomain.visual,
        ),
        ...mergedAudioEffects,
      ],
    ),
    autoDuck: audio.autoDuck,
    duckAmount: audio.duckAmount,
    duckAttackMs: audio.duckAttackMs,
    duckReleaseMs: audio.duckReleaseMs,
    duckSidechainTrackIds: audio.duckSidechainTrackIds,
    denoise: audio.denoise,
    keyframes: [
      ...video.keyframes.where(
        (keyframe) => keyframe.property != TimelineKeyframeProperty.volume,
      ),
      ...audio.keyframes
          .where(
            (keyframe) => keyframe.property == TimelineKeyframeProperty.volume,
          )
          .map(
            (keyframe) => keyframe.copyWith(
              value: (keyframe.value * routeGain).clamp(0.0, 2.0),
            ),
          ),
    ],
  );
  return timeline.copyWith(
    tracks: timeline.tracks.map((track) {
      return track.copyWith(
        clips: track.clips
            .where((clip) => clip.id != audioClipId)
            .map((clip) => clip.id == restoredVideo.id ? restoredVideo : clip)
            .toList(),
      );
    }).toList(),
  );
}

String _audioChannelModeLabel(EditorAudioChannelMode mode) {
  return switch (mode) {
    EditorAudioChannelMode.stereo => 'Stereo',
    EditorAudioChannelMode.mono => 'Stereo to mono',
    EditorAudioChannelMode.dualMono => 'Dual mono',
    EditorAudioChannelMode.leftOnly => 'Left channel only',
    EditorAudioChannelMode.rightOnly => 'Right channel only',
  };
}

Map<String, dynamic> _editorMediaMetadata(Map<String, dynamic> mediaInfo) {
  const persistedKeys = <String>{
    'durationMs',
    'width',
    'height',
    'frameRate',
    'hasAudio',
    'audioStreamCount',
    'audioStreams',
    'audioChannels',
    'colorPrimaries',
    'colorTransfer',
    'colorSpace',
    'colorRange',
    'pixelFormat',
    'bitDepth',
  };
  return <String, dynamic>{
    for (final entry in mediaInfo.entries)
      if (persistedKeys.contains(entry.key) && entry.value != null)
        entry.key: entry.value,
  };
}

Duration _sourcePositionForTimelineClip(
  TimelineClip clip,
  Duration timelinePosition,
) {
  if (clip.freezeFrame) return clip.effectiveFreezeFrameSourceTime;
  final elapsedMs = (timelinePosition - clip.startTime).inMilliseconds.clamp(
    0,
    clip.duration.inMilliseconds,
  );
  final forwardOffsetMs = (elapsedMs * clip.playbackRate).round();
  if (!clip.isReversed) {
    return clip.sourceStartTime + Duration(milliseconds: forwardOffsetMs);
  }
  final spanMs = clip.sourceDuration.inMilliseconds > 0
      ? clip.sourceDuration.inMilliseconds
      : (clip.duration.inMilliseconds * clip.playbackRate).round();
  final reversedOffsetMs = (spanMs - forwardOffsetMs - 1)
      .clamp(0, math.max(0, spanMs - 1))
      .toInt();
  return clip.sourceStartTime + Duration(milliseconds: reversedOffsetMs);
}

String _editorColorSpaceLabel(EditorColorSpace space) {
  return switch (space) {
    EditorColorSpace.automatic => 'Automatic',
    EditorColorSpace.sdr709 => 'SDR / Rec.709',
    EditorColorSpace.log => 'Camera Log',
    EditorColorSpace.hlg => 'HLG / Rec.2020',
    EditorColorSpace.pq => 'PQ / HDR10',
    EditorColorSpace.wideGamut => 'Wide gamut / Rec.2020',
  };
}

/// Resolves the default mix for media inserted into a visual timeline lane.
///
/// Video keeps its embedded audio attached when probing reports an audio
/// stream. Creating an independent audio lane is reserved for the editor's
/// explicit "Separate audio" action.
AudioMixSettings resolveTimelineInsertionAudioMix({
  required EditorAssetType assetType,
  required TimelineTrackSection section,
  required Map<String, dynamic> metadata,
  bool enableEmbeddedAudio = false,
}) {
  final isVisualVideo =
      assetType == EditorAssetType.video &&
      (section == TimelineTrackSection.overlay ||
          section == TimelineTrackSection.baseVideo);
  if (!isVisualVideo) return const AudioMixSettings();
  final hasEmbeddedAudio = metadata['hasAudio'] == true;
  return AudioMixSettings(
    muted: !(enableEmbeddedAudio || hasEmbeddedAudio),
    volume: 1,
  );
}

/// True when a separated audio clip still shares the video's transport and
/// source window. Only these exact links follow destructive timing changes;
/// independently moved or trimmed audio is preserved as its own edit.
bool isExactSeparatedAudioTransportMirror({
  required TimelineClip video,
  required TimelineClip audio,
}) {
  return video.type == TimelineTrackType.video &&
      audio.type == TimelineTrackType.audio &&
      audio.linkedClipId == video.id &&
      audio.separatedAudioSourceClipId == video.id &&
      audio.assetId == video.assetId &&
      audio.startTime == video.startTime &&
      audio.endTime == video.endTime &&
      audio.sourceStartTime == video.sourceStartTime &&
      audio.sourceDuration == video.sourceDuration &&
      (audio.playbackRate - video.playbackRate).abs() < 0.0001 &&
      audio.isReversed == video.isReversed;
}

({TimelineTrack track, TimelineClip clip})? resolveEffectiveAudioOwner({
  required EditorTimeline timeline,
  required TimelineClip clip,
}) {
  if (clip.type == TimelineTrackType.video) {
    for (final track in timeline.tracks) {
      for (final candidate in track.clips) {
        if (candidate.type == TimelineTrackType.audio &&
            candidate.separatedAudioSourceClipId == clip.id) {
          return (track: track, clip: candidate);
        }
      }
    }
  }
  for (final track in timeline.tracks) {
    final live = track.clips.where((candidate) => candidate.id == clip.id);
    if (live.isNotEmpty) return (track: track, clip: live.first);
  }
  return null;
}

TimelineClip syncSeparatedAudioTransport({
  required TimelineClip audio,
  required TimelineClip updatedVideo,
  String? linkedClipId,
}) {
  return audio.copyWith(
    linkedClipId: linkedClipId ?? updatedVideo.id,
    separatedFromClipId: updatedVideo.id,
    startTime: updatedVideo.startTime,
    endTime: updatedVideo.endTime,
    sourceStartTime: updatedVideo.sourceStartTime,
    sourceDuration: updatedVideo.sourceDuration,
    playbackRate: updatedVideo.playbackRate,
    isReversed: updatedVideo.isReversed,
  );
}

TimelineClip restoreAttachedAudioForDuplicate({
  required TimelineClip duplicateVideo,
  required TimelineClip separatedAudio,
}) {
  return duplicateVideo.copyWith(
    embeddedAudioSeparated: false,
    audioMix: separatedAudio.audioMix,
    autoDuck: separatedAudio.autoDuck,
    duckAmount: separatedAudio.duckAmount,
    duckAttackMs: separatedAudio.duckAttackMs,
    duckReleaseMs: separatedAudio.duckReleaseMs,
    duckSidechainTrackIds: separatedAudio.duckSidechainTrackIds,
    denoise: separatedAudio.denoise,
  );
}

({TimelineClip left, TimelineClip right}) splitExactSeparatedAudioMirror({
  required TimelineClip originalVideo,
  required TimelineClip leftVideo,
  required TimelineClip rightVideo,
  required TimelineClip audio,
  required String rightAudioId,
  required Duration splitAt,
}) {
  if (!isExactSeparatedAudioTransportMirror(
    video: originalVideo,
    audio: audio,
  )) {
    throw ArgumentError('Audio is not an exact transport mirror of the video.');
  }

  final splitOffset = splitAt - originalVideo.startTime;
  final keyframeSplit = TimelineKeyframeEditing.split(audio, splitOffset);
  final effectStackSplit = audio.effectStack.splitAt(splitOffset);

  final left =
      syncSeparatedAudioTransport(
        audio: audio,
        updatedVideo: leftVideo,
        linkedClipId: leftVideo.id,
      ).copyWith(
        keyframes: keyframeSplit.leading,
        effectStack: effectStackSplit.leading,
        outroTransition: const ClipTransition(),
        audioMix: audio.audioMix.copyWith(fadeOutMs: 0),
      );
  final right =
      syncSeparatedAudioTransport(
        audio: audio.copyWith(
          id: rightAudioId,
          effectStack: effectStackSplit.trailing,
        ),
        updatedVideo: rightVideo,
        linkedClipId: rightVideo.id,
      ).copyWith(
        keyframes: keyframeSplit.trailing,
        introTransition: const ClipTransition(),
        audioMix: audio.audioMix.copyWith(fadeInMs: 0),
      );
  return (left: left, right: right);
}

/// A source-specific caption lane decision.
///
/// Caption generation never shares a lane with another source. Legacy mixed
/// lanes are repaired when the generated captions are committed. A locked lane
/// that already contains captions for this source blocks replacement so lock
/// semantics are never bypassed.
class CaptionTrackRouting {
  const CaptionTrackRouting({this.destination, this.blockingTrack});

  final TimelineTrack? destination;
  final TimelineTrack? blockingTrack;

  bool get isBlocked => blockingTrack != null;
}

CaptionTrackRouting resolveCaptionTrackRouting({
  required EditorTimeline timeline,
  required TimelineClip sourceClip,
}) {
  final captionTracks = timeline.tracks
      .where(
        (track) =>
            track.type == TimelineTrackType.subtitle &&
            track.section == TimelineTrackSection.textSubtitle,
      )
      .toList(growable: false);
  final sourceTracks = captionTracks
      .where(
        (track) =>
            track.clips.any((clip) => clip.linkedClipId == sourceClip.id),
      )
      .toList(growable: false);
  final blockingTrack = sourceTracks
      .where((track) => track.isLocked)
      .firstOrNull;
  if (blockingTrack != null) {
    return CaptionTrackRouting(blockingTrack: blockingTrack);
  }

  final dedicatedTrack = sourceTracks
      .where(
        (track) =>
            !track.isLocked &&
            track.clips.isNotEmpty &&
            track.clips.every((clip) => clip.linkedClipId == sourceClip.id),
      )
      .firstOrNull;
  if (dedicatedTrack != null) {
    return CaptionTrackRouting(destination: dedicatedTrack);
  }

  final emptyTrack = captionTracks
      .where(
        (track) =>
            !track.isLocked &&
            track.clips.isEmpty &&
            track.acceptsClipType(TimelineTrackType.subtitle),
      )
      .firstOrNull;
  if (emptyTrack != null) {
    return CaptionTrackRouting(destination: emptyTrack);
  }

  return CaptionTrackRouting(
    destination: TimelineTrack(
      name: captionTrackNameForSource(sourceClip.label),
      type: TimelineTrackType.subtitle,
      section: TimelineTrackSection.textSubtitle,
    ),
  );
}

String captionTrackNameForSource(String sourceLabel) {
  final trimmed = sourceLabel.trim();
  final safe = trimmed.isEmpty ? 'media' : trimmed;
  final compact = safe.length > 28 ? '${safe.substring(0, 27)}…' : safe;
  return 'Captions · $compact';
}

/// Resolves the exact local media used for source-specific transcription.
/// Only legacy base-video clips may use the project-level compatibility path;
/// an overlay must never silently transcribe the base layer instead.
String resolveCaptionMediaPath({
  required EditorTimeline timeline,
  required TimelineClip sourceClip,
  required String legacyBaseVideoPath,
}) {
  final assetPath = timeline.assetForClip(sourceClip)?.sourcePath?.trim();
  if (assetPath != null && assetPath.isNotEmpty) return assetPath;
  final sourceTrack = timeline.tracks
      .where((track) => track.clips.any((clip) => clip.id == sourceClip.id))
      .firstOrNull;
  if (sourceTrack?.section == TimelineTrackSection.baseVideo &&
      sourceClip.type == TimelineTrackType.video) {
    return legacyBaseVideoPath.trim();
  }
  return '';
}

/// Replaces captions for exactly one media source while preserving every
/// other source's lane and link identity.
EditorTimeline replaceGeneratedCaptionsForSource({
  required EditorTimeline timeline,
  required TimelineClip sourceClip,
  required TimelineTrack destinationTrack,
  required List<SubtitleEntry> generatedEntries,
}) {
  final generatedClips = generatedEntries
      .map(
        (entry) => TimelineClip.fromSubtitleEntry(
          entry,
          trackId: destinationTrack.id,
          linkedClipId: sourceClip.id,
        ),
      )
      .toList(growable: false);
  var foundDestination = false;
  final nextTracks = timeline.tracks.map((track) {
    if (track.type != TimelineTrackType.subtitle) return track;
    final clipsWithoutSource = track.clips
        .where((clip) => clip.linkedClipId != sourceClip.id)
        .toList();
    if (track.id != destinationTrack.id) {
      return track.copyWith(clips: clipsWithoutSource);
    }
    foundDestination = true;
    return track.copyWith(
      name: captionTrackNameForSource(sourceClip.label),
      type: TimelineTrackType.subtitle,
      section: TimelineTrackSection.textSubtitle,
      clips: [...clipsWithoutSource, ...generatedClips]
        ..sort((a, b) => a.startTime.compareTo(b.startTime)),
    );
  }).toList();

  var nextTimeline = timeline.copyWith(tracks: nextTracks);
  if (!foundDestination) {
    nextTimeline = nextTimeline.insertTrackUsingEditorRules(
      destinationTrack.copyWith(
        name: captionTrackNameForSource(sourceClip.label),
        type: TimelineTrackType.subtitle,
        section: TimelineTrackSection.textSubtitle,
        clips: generatedClips,
      ),
    );
  }
  return nextTimeline;
}

/// Applies a completed transcription to live editor state. A background result
/// must not restore the timeline snapshot captured when its request started.
({EditorTimeline timeline, List<SubtitleEntry> entries})
buildGeneratedCaptionUpdate({
  required TimelineClip requestedSource,
  required String requestedMediaPath,
  required EditorTimeline currentTimeline,
  required List<SubtitleEntry> currentEntries,
  required List<SubtitleEntry> generatedEntries,
  required String legacyBaseVideoPath,
}) {
  final source = currentTimeline.tracks
      .expand((track) => track.clips)
      .where((clip) => clip.id == requestedSource.id)
      .firstOrNull;
  if (source == null || !currentTimeline.clipHasAudio(source)) {
    throw StateError('The caption source is no longer available.');
  }
  if (source.sourceStartTime != requestedSource.sourceStartTime ||
      source.sourceDuration != requestedSource.sourceDuration ||
      source.playbackRate != requestedSource.playbackRate ||
      source.isReversed != requestedSource.isReversed ||
      source.freezeFrame != requestedSource.freezeFrame ||
      resolveCaptionMediaPath(
            timeline: currentTimeline,
            sourceClip: source,
            legacyBaseVideoPath: legacyBaseVideoPath,
          ) !=
          requestedMediaPath) {
    throw StateError(
      'The source changed during transcription. Generate captions again.',
    );
  }
  final routing = resolveCaptionTrackRouting(
    timeline: currentTimeline,
    sourceClip: source,
  );
  if (routing.isBlocked || routing.destination == null) {
    throw StateError(
      'The caption track was locked during transcription. Unlock it and try again.',
    );
  }
  if (currentTimeline.tracks
      .where((track) => track.type == TimelineTrackType.subtitle)
      .expand((track) => track.clips)
      .any((clip) => clip.linkedClipId == source.id)) {
    throw StateError(
      'Captions were added while transcription was running. Your current captions were kept.',
    );
  }
  final shifted = source.mapSourceSubtitlesToTimeline(generatedEntries);
  return (
    timeline: replaceGeneratedCaptionsForSource(
      timeline: currentTimeline,
      sourceClip: source,
      destinationTrack: routing.destination!,
      generatedEntries: shifted,
    ),
    entries: [...currentEntries, ...shifted]
      ..sort((a, b) => a.startTime.compareTo(b.startTime)),
  );
}

/// Builds the complete speed edit before publishing it, including linked media
/// and ripple timing. Locked affected tracks reject the entire transaction.
EditorTimeline buildClipPlaybackRateUpdate({
  required EditorTimeline timeline,
  required String clipId,
  required double playbackRate,
}) {
  final track = timeline.tracks
      .where((track) => track.clips.any((clip) => clip.id == clipId))
      .firstOrNull;
  if (track == null || track.isLocked) {
    throw StateError('Unlock the track to change speed.');
  }
  final liveTarget = track.clips.firstWhere((clip) => clip.id == clipId);
  if (!playbackRate.isFinite || playbackRate <= 0) {
    throw StateError('Choose a valid playback speed.');
  }
  final safeRate = playbackRate.clamp(0.25, 4).toDouble();
  final sourceDurationMs = liveTarget.sourceDuration.inMilliseconds > 0
      ? liveTarget.sourceDuration.inMilliseconds
      : liveTarget.duration.inMilliseconds;
  final nextDuration = Duration(
    milliseconds: math.max(100, (sourceDurationMs / safeRate).round()),
  );
  final nextEnd = liveTarget.startTime + nextDuration;
  final rippleDelta = nextDuration - liveTarget.duration;
  final isBase = track.section == TimelineTrackSection.baseVideo;
  final oldEnd = liveTarget.endTime;
  final oldDurationMs = math.max(1, liveTarget.duration.inMilliseconds);
  final updatedTarget = liveTarget.copyWith(
    playbackRate: safeRate,
    endTime: nextEnd,
    keyframes: TimelineKeyframeEditing.retime(liveTarget, nextDuration),
    effectStack: liveTarget.effectStack.retimed(
      liveTarget.duration,
      nextDuration,
    ),
  );

  final retimedTracks = timeline.tracks.map((timelineTrack) {
    final clips = timelineTrack.clips.map((clip) {
      if (clip.id == liveTarget.id) {
        return updatedTarget;
      }

      if (clip.type == TimelineTrackType.audio &&
          clip.linkedClipId == liveTarget.id) {
        return isExactSeparatedAudioTransportMirror(
              video: liveTarget,
              audio: clip,
            )
            ? syncSeparatedAudioTransport(
                audio: clip.copyWith(
                  keyframes: TimelineKeyframeEditing.retime(clip, nextDuration),
                  effectStack: clip.effectStack.retimed(
                    clip.duration,
                    nextDuration,
                  ),
                ),
                updatedVideo: updatedTarget,
              )
            : clip;
      }

      final isSubtitleClip =
          timelineTrack.type == TimelineTrackType.subtitle ||
          clip.type == TimelineTrackType.subtitle;
      final intersectsChangedClip =
          clip.startTime < oldEnd && clip.endTime > liveTarget.startTime;
      final belongsToChangedClip =
          (isSubtitleClip &&
              clip.linkedClipId == liveTarget.id &&
              intersectsChangedClip) ||
          (isBase &&
              isSubtitleClip &&
              clip.linkedClipId == null &&
              intersectsChangedClip);
      if (belongsToChangedClip) {
        final relativeStartMs = (clip.startTime - liveTarget.startTime)
            .inMilliseconds
            .clamp(0, oldDurationMs)
            .toInt();
        final relativeEndMs = (clip.endTime - liveTarget.startTime)
            .inMilliseconds
            .clamp(relativeStartMs + 1, oldDurationMs)
            .toInt();
        final startRatio = relativeStartMs / oldDurationMs;
        final endRatio = relativeEndMs / oldDurationMs;
        final nextStart =
            liveTarget.startTime +
            Duration(
              milliseconds: (nextDuration.inMilliseconds * startRatio).round(),
            );
        final scaledEnd =
            liveTarget.startTime +
            Duration(
              milliseconds: (nextDuration.inMilliseconds * endRatio).round(),
            );
        return clip.copyWith(
          linkedClipId: liveTarget.id,
          startTime: nextStart,
          endTime: scaledEnd > nextStart + const Duration(milliseconds: 80)
              ? scaledEnd
              : nextStart + const Duration(milliseconds: 80),
        );
      }
      if (isBase && clip.startTime >= oldEnd) {
        return clip.copyWith(
          startTime: clip.startTime + rippleDelta,
          endTime: clip.endTime + rippleDelta,
        );
      }
      return clip;
    }).toList()..sort((a, b) => a.startTime.compareTo(b.startTime));
    return timelineTrack.copyWith(clips: clips);
  }).toList();
  for (var index = 0; index < timeline.tracks.length; index++) {
    final original = timeline.tracks[index];
    if (!original.isLocked) continue;
    final changed = retimedTracks[index];
    if (original.clips.any((clip) {
      final next = changed.clips.firstWhere((item) => item.id == clip.id);
      return !identical(clip, next);
    })) {
      throw StateError('Unlock affected tracks before changing speed.');
    }
  }
  final nextTracks = retimedTracks
      .map(
        (timelineTrack) =>
            timelineTrack.type == TimelineTrackType.subtitle &&
                !timelineTrack.isLocked
            ? timelineTrack.copyWith(
                clips: _removeSubtitleTimingCollisions(timelineTrack.clips),
              )
            : timelineTrack,
      )
      .toList();
  final markers = timeline.markers.map((marker) {
    if (isBase && marker.position >= oldEnd) {
      return marker.copyWith(position: marker.position + rippleDelta);
    }
    return marker;
  }).toList();
  Duration? shiftBoundary(Duration? position) {
    if (position == null || !isBase || position < oldEnd) return position;
    return position + rippleDelta;
  }

  final workspace = timeline.workspaceSettings;
  final nextTimeline = timeline
      .copyWith(
        tracks: nextTracks,
        markers: markers,
        workspaceSettings: workspace.copyWith(
          workAreaStart: shiftBoundary(workspace.workAreaStart),
          workAreaEnd: shiftBoundary(workspace.workAreaEnd),
        ),
      )
      .prunedRelationships();
  if (nextTimeline.hasTrackOverlaps) {
    throw StateError('That speed would overlap another clip on this track.');
  }
  return nextTimeline;
}

List<TimelineClip> _removeSubtitleTimingCollisions(List<TimelineClip> clips) {
  final sorted = [...clips]..sort((a, b) => a.startTime.compareTo(b.startTime));
  final result = <TimelineClip>[];
  var nextAvailable = Duration.zero;
  for (final clip in sorted) {
    final start = clip.startTime < nextAvailable
        ? nextAvailable
        : clip.startTime;
    final minimumEnd = start + const Duration(milliseconds: 80);
    final end = clip.endTime < minimumEnd ? minimumEnd : clip.endTime;
    result.add(clip.copyWith(startTime: start, endTime: end));
    nextAvailable = end + const Duration(milliseconds: 20);
  }
  return result;
}
