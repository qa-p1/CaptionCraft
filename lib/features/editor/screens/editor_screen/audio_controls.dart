part of '../editor_screen.dart';

/// The audio controls sheet and audio buses.
extension _EditorAudioControls on _EditorScreenState {
  Future<void> _openAudioControlsSheet(TimelineClip clip) async {
    final editorState = ref.read(editorProvider);
    final liveClip = _clipById(clip.id, editorState) ?? clip;
    final owner = _audioOwnerForClip(editorState.timeline, liveClip);
    if (owner == null ||
        owner.track.isLocked ||
        !editorState.timeline.clipHasAudio(owner.clip)) {
      return;
    }
    final audioTarget = owner.clip;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (_) => Consumer(
        builder: (context, ref, _) {
          final editorState = ref.watch(editorProvider);
          final liveClip =
              _clipById(audioTarget.id, editorState) ?? audioTarget;
          return ResizableEditorSheet(
            title: 'Audio',
            initialHeightFactor: 0.64,
            showHeader: false,
            contentPadding: EdgeInsets.zero,
            child: _buildAudioControls(liveClip),
          );
        },
      ),
    );
  }

  Widget _buildQuickActionButton({
    required Key key,
    required double width,
    required String tooltip,
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool active = false,
    bool destructive = false,
  }) {
    final isEnabled = onTap != null;
    final enabledColor = destructive
        ? kError
        : active
        ? kAccent
        : kTextPrimary;
    final iconColor = isEnabled
        ? (active ? kOnAccent : enabledColor)
        : kTextPrimary.withValues(alpha: 0.26);
    return Tooltip(
      key: key,
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        hoverColor: kSurfaceHigh.withValues(alpha: 0.6),
        child: SizedBox(
          width: width,
          height: 56,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Icon chip: lit when the tool is active, quiet otherwise.
              AnimatedContainer(
                duration: AppMotion.fast,
                curve: AppMotion.standard,
                width: 40,
                height: 28,
                decoration: BoxDecoration(
                  color: active
                      ? kAccent
                      : isEnabled
                      ? (destructive
                            ? kError.withValues(alpha: 0.1)
                            : kSurfaceElevated)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: active
                        ? kAccent
                        : isEnabled
                        ? (destructive
                              ? kError.withValues(alpha: 0.32)
                              : kBorder)
                        : kBorder.withValues(alpha: 0.4),
                  ),
                ),
                child: Icon(icon, color: iconColor, size: 19),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isEnabled
                      ? (active ? kAccent : enabledColor)
                      : kTextPrimary.withValues(alpha: 0.28),
                  fontSize: 9.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  letterSpacing: -0.05,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAudioControls(TimelineClip clip) {
    final isVideoClip = clip.type == TimelineTrackType.video;
    final timeline = ref.read(editorProvider).timeline;
    final audioOwner = _audioOwnerForClip(timeline, clip);
    final audioTrack = audioOwner?.track;
    final asset = timeline.assetForClip(clip);
    final separatedAudio = _separatedAudioForVideo(timeline, clip.id);
    final hasSeparatedAudio =
        separatedAudio != null || clip.embeddedAudioSeparated;
    final provenance = asset?.metadata['provenance'];
    final rawAttribution =
        asset?.metadata['attribution'] ??
        (provenance is Map ? provenance['attribution'] : null);
    final attribution = rawAttribution is String ? rawAttribution.trim() : null;
    final license = (asset?.metadata['license'] as String?)?.trim();
    final resolvedVolume = clip.volumeAt(ref.read(playbackProvider).position);
    final resolvedVolumeDb = _linearGainToDb(resolvedVolume);
    final hasCustomMix =
        clip.audioMix.hasMixAdjustment ||
        (resolvedVolume - 1).abs() > 0.001 ||
        clip.audioMix.fadeInShape != AudioFadeShape.linear ||
        clip.audioMix.fadeOutShape != AudioFadeShape.linear;
    final maximumFadeMs = math.max(1, clip.duration.inMilliseconds ~/ 2);
    final fadeDivisions = math.max(1, math.min(200, maximumFadeMs ~/ 50));
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF171C33), kSurface],
          stops: [0, 0.2],
        ),
        borderRadius: BorderRadius.vertical(top: Radius.circular(kRadiusSheet)),
        border: Border(top: BorderSide(color: kBorderStrong)),
        boxShadow: [
          BoxShadow(
            color: Color(0x73000000),
            blurRadius: 28,
            offset: Offset(0, -8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: kAccent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: kAccent.withValues(alpha: 0.22)),
                ),
                child: const Icon(
                  Icons.graphic_eq_rounded,
                  color: kAccent,
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isVideoClip ? 'Video clip audio' : 'Audio clip controls',
                      style: const TextStyle(
                        color: kTextPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    Text(
                      isVideoClip
                          ? 'Attached source audio and processing'
                          : 'Mix, fades, routing and effects',
                      style: const TextStyle(
                        color: kTextSecondary,
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (attribution != null && attribution.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              key: const ValueKey('audio-clip-attribution'),
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
              decoration: BoxDecoration(
                color: kAccent.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kAccent.withValues(alpha: 0.22)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    license == null || license.isEmpty
                        ? 'Sound attribution'
                        : 'Sound attribution • ${license.toUpperCase()}',
                    style: const TextStyle(
                      color: kTextPrimary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5),
                  SelectableText(
                    attribution,
                    style: const TextStyle(
                      color: kTextSecondary,
                      fontSize: 10,
                      height: 1.35,
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      key: const ValueKey('copy-audio-attribution'),
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: attribution),
                        );
                        if (!mounted) return;
                        SnackBarHelper.showSuccess(
                          context,
                          'Sound attribution copied',
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 15),
                      label: const Text('Copy credit'),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (isVideoClip) ...[
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: ValueKey(
                  separatedAudio != null
                      ? 'edit-separated-video-audio'
                      : clip.embeddedAudioSeparated
                      ? 'video-audio-already-separated'
                      : 'separate-video-audio',
                ),
                onPressed: separatedAudio != null
                    ? () {
                        ref.read(editorProvider.notifier)
                          ..selectTrack(separatedAudio.track.id)
                          ..selectClip(separatedAudio.clip.id);
                        Navigator.of(context).maybePop();
                      }
                    : clip.embeddedAudioSeparated
                    ? null
                    : () => _separateVideoAudio(clip),
                icon: Icon(
                  separatedAudio != null
                      ? Icons.graphic_eq_rounded
                      : clip.embeddedAudioSeparated
                      ? Icons.check_circle_outline_rounded
                      : Icons.call_split_rounded,
                  size: 18,
                ),
                label: Text(
                  separatedAudio != null
                      ? 'Edit separated audio'
                      : clip.embeddedAudioSeparated
                      ? 'Audio already separated'
                      : 'Separate audio to its own track',
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              hasSeparatedAudio
                  ? separatedAudio != null
                        ? 'This video is muted to prevent duplicate playback. Volume, fades, pan, and effects belong to its separated audio clip.'
                        : 'The original audio was separated and is no longer attached to this video.'
                  : 'Video audio stays attached by default. Separate it only when you need independent timeline controls.',
              style: TextStyle(
                color: kTextSecondary,
                fontSize: 10,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (clip.type == TimelineTrackType.audio &&
              clip.separatedAudioSourceClipId != null) ...[
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: ValueKey(
                      clip.linkedClipId == null
                          ? 'relink-separated-audio'
                          : 'unlink-separated-audio',
                    ),
                    onPressed: clip.linkedClipId == null
                        ? () => _relinkSeparatedAudio(clip)
                        : () => _unlinkSeparatedAudio(clip),
                    icon: Icon(
                      clip.linkedClipId == null
                          ? Icons.link_rounded
                          : Icons.link_off_rounded,
                    ),
                    label: Text(
                      clip.linkedClipId == null ? 'Relink video' : 'Unlink',
                    ),
                  ),
                ),
                if (clip.separatedAudioSourceClipId != null) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('reattach-separated-audio'),
                      onPressed: () => _reattachSeparatedAudio(clip),
                      icon: const Icon(Icons.merge_type_rounded),
                      label: const Text('Reattach'),
                    ),
                  ),
                ],
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                clip.linkedClipId == null
                    ? 'Relink to restore synchronized transport, or reattach the processed audio to its original video.'
                    : 'Unlink to edit transport independently, or reattach the processed audio to the video clip.',
                style: const TextStyle(color: kTextSecondary, fontSize: 9),
              ),
            ),
          ],
          if (!isVideoClip || !hasSeparatedAudio) ...[
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => _updateSelectedClipAudioMix(
                    clip,
                    muted: !clip.audioMix.muted,
                  ),
                  icon: Icon(
                    clip.audioMix.muted
                        ? Icons.volume_off_rounded
                        : Icons.volume_up_rounded,
                    size: 16,
                  ),
                  label: Text(clip.audioMix.muted ? 'Unmute' : 'Mute'),
                ),
                const SizedBox(width: 8),
                Text(
                  clip.audioMix.muted
                      ? 'Muted'
                      : '${resolvedVolumeDb.toStringAsFixed(1)} dB',
                  style: TextStyle(color: kTextSecondary, fontSize: 12),
                ),
                const Spacer(),
                IconButton(
                  key: const ValueKey('audio_volume_db_entry'),
                  tooltip: 'Enter an exact dB value',
                  onPressed: () => _editClipVolumeDb(clip, resolvedVolumeDb),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                ),
              ],
            ),
            SliderTheme(
              data: SliderThemeData(
                activeTrackColor: kAccent,
                inactiveTrackColor: kBorder,
                thumbColor: kAccent,
                overlayColor: kAccent.withValues(alpha: 0.14),
              ),
              child: Slider(
                value: resolvedVolumeDb,
                min: -60,
                max: 6,
                divisions: 132,
                label: '${resolvedVolumeDb.toStringAsFixed(1)} dB',
                onChangeStart: (_) => ref
                    .read(editorProvider.notifier)
                    .beginTimelineGestureEdit(),
                onChanged: (value) => _updateSelectedClipAudioMix(
                  clip,
                  volume: _dbToLinearGain(value),
                  muted: value <= -60,
                ),
                onChangeEnd: (_) =>
                    ref.read(editorProvider.notifier).endTimelineGestureEdit(),
              ),
            ),
            Text(
              'Stereo Pan',
              style: TextStyle(color: kTextSecondary, fontSize: 12),
            ),
            Slider(
              value: clip.audioMix.pan.clamp(-1.0, 1.0),
              min: -1,
              max: 1,
              divisions: 20,
              label: clip.audioMix.pan.abs() < 0.05
                  ? 'Center'
                  : clip.audioMix.pan < 0
                  ? 'L ${(clip.audioMix.pan.abs() * 100).round()}'
                  : 'R ${(clip.audioMix.pan * 100).round()}',
              onChangeStart: (_) =>
                  ref.read(editorProvider.notifier).beginTimelineGestureEdit(),
              onChanged: (value) =>
                  _updateSelectedClipAudioMix(clip, pan: value),
              onChangeEnd: (_) =>
                  ref.read(editorProvider.notifier).endTimelineGestureEdit(),
            ),
            const Text(
              'Clip pan is applied identically to the rendered preview bus and final export.',
              style: TextStyle(color: kTextSecondary, fontSize: 10),
            ),
            if (audioTrack != null) ...[
              const SizedBox(height: 12),
              Text(
                'Track Gain',
                style: TextStyle(color: kTextSecondary, fontSize: 12),
              ),
              Slider(
                key: const ValueKey('audio_track_gain'),
                value: audioTrack.audioGain.clamp(0.0, 2.0),
                min: 0,
                max: 2,
                divisions: 40,
                label: '${(audioTrack.audioGain * 100).round()}%',
                onChangeStart: (_) => ref
                    .read(editorProvider.notifier)
                    .beginTimelineGestureEdit(),
                onChanged: (value) =>
                    _updateTrackAudioMix(audioTrack.id, gain: value),
                onChangeEnd: (_) =>
                    ref.read(editorProvider.notifier).endTimelineGestureEdit(),
              ),
              Text(
                'Track Pan',
                style: TextStyle(color: kTextSecondary, fontSize: 12),
              ),
              Slider(
                key: const ValueKey('audio_track_pan'),
                value: audioTrack.audioPan.clamp(-1.0, 1.0),
                min: -1,
                max: 1,
                divisions: 40,
                label: audioTrack.audioPan.abs() < 0.025
                    ? 'Center'
                    : audioTrack.audioPan < 0
                    ? 'L ${(audioTrack.audioPan.abs() * 100).round()}'
                    : 'R ${(audioTrack.audioPan * 100).round()}',
                onChangeStart: (_) => ref
                    .read(editorProvider.notifier)
                    .beginTimelineGestureEdit(),
                onChanged: (value) =>
                    _updateTrackAudioMix(audioTrack.id, pan: value),
                onChangeEnd: (_) =>
                    ref.read(editorProvider.notifier).endTimelineGestureEdit(),
              ),
            ],
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Normalize loudness'),
              subtitle: Text(
                'Target ${clip.audioMix.targetLufs.toStringAsFixed(0)} LUFS • '
                '${clip.audioMix.peakLimitDb.toStringAsFixed(1)} dBTP ceiling',
              ),
              value: clip.audioMix.normalize,
              onChanged: (value) =>
                  _updateSelectedClipAudioMix(clip, normalize: value),
            ),
            _buildAdvancedAudioControls(
              clip: clip,
              track: audioTrack,
              timeline: timeline,
            ),
            const SizedBox(height: 6),
            Text(
              'Fade In',
              style: TextStyle(color: kTextSecondary, fontSize: 12),
            ),
            SliderTheme(
              data: SliderThemeData(
                activeTrackColor: kAccent,
                inactiveTrackColor: kBorder,
                thumbColor: kAccent,
                overlayColor: kAccent.withValues(alpha: 0.14),
              ),
              child: Slider(
                value: clip.audioMix.fadeInMs
                    .toDouble()
                    .clamp(0, maximumFadeMs)
                    .toDouble(),
                min: 0,
                max: maximumFadeMs.toDouble(),
                divisions: fadeDivisions,
                label: '${clip.audioMix.fadeInMs}ms',
                onChangeStart: (_) => ref
                    .read(editorProvider.notifier)
                    .beginTimelineGestureEdit(),
                onChanged: (value) =>
                    _updateSelectedClipAudioMix(clip, fadeInMs: value.round()),
                onChangeEnd: (_) =>
                    ref.read(editorProvider.notifier).endTimelineGestureEdit(),
              ),
            ),
            DropdownButtonFormField<AudioFadeShape>(
              key: const ValueKey('audio_fade_in_shape'),
              initialValue: clip.audioMix.fadeInShape,
              decoration: const InputDecoration(labelText: 'Fade-in curve'),
              items: [
                for (final shape in AudioFadeShape.values)
                  DropdownMenuItem(
                    value: shape,
                    child: Text(_audioFadeShapeLabel(shape)),
                  ),
              ],
              onChanged: (shape) {
                if (shape != null) {
                  _updateSelectedClipAudioMix(clip, fadeInShape: shape);
                }
              },
            ),
            const SizedBox(height: 8),
            Text(
              'Fade Out',
              style: TextStyle(color: kTextSecondary, fontSize: 12),
            ),
            SliderTheme(
              data: SliderThemeData(
                activeTrackColor: kAccent,
                inactiveTrackColor: kBorder,
                thumbColor: kAccent,
                overlayColor: kAccent.withValues(alpha: 0.14),
              ),
              child: Slider(
                value: clip.audioMix.fadeOutMs
                    .toDouble()
                    .clamp(0, maximumFadeMs)
                    .toDouble(),
                min: 0,
                max: maximumFadeMs.toDouble(),
                divisions: fadeDivisions,
                label: '${clip.audioMix.fadeOutMs}ms',
                onChangeStart: (_) => ref
                    .read(editorProvider.notifier)
                    .beginTimelineGestureEdit(),
                onChanged: (value) =>
                    _updateSelectedClipAudioMix(clip, fadeOutMs: value.round()),
                onChangeEnd: (_) =>
                    ref.read(editorProvider.notifier).endTimelineGestureEdit(),
              ),
            ),
            DropdownButtonFormField<AudioFadeShape>(
              key: const ValueKey('audio_fade_out_shape'),
              initialValue: clip.audioMix.fadeOutShape,
              decoration: const InputDecoration(labelText: 'Fade-out curve'),
              items: [
                for (final shape in AudioFadeShape.values)
                  DropdownMenuItem(
                    value: shape,
                    child: Text(_audioFadeShapeLabel(shape)),
                  ),
              ],
              onChanged: (shape) {
                if (shape != null) {
                  _updateSelectedClipAudioMix(clip, fadeOutShape: shape);
                }
              },
            ),
            const SizedBox(height: 10),
            SwitchListTile.adaptive(
              key: const ValueKey('audio_ducking_enabled'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Automatic ducking'),
              subtitle: const Text(
                'Lower this clip beneath selected dialogue or audio lanes',
              ),
              value: clip.autoDuck,
              onChanged: (enabled) =>
                  _updateSelectedClipDucking(clip, enabled: enabled),
            ),
            if (clip.autoDuck) ...[
              Text(
                'Duck Amount',
                style: TextStyle(color: kTextSecondary, fontSize: 12),
              ),
              Slider(
                key: const ValueKey('audio_duck_amount'),
                value: clip.duckAmount.clamp(0.0, 1.0),
                min: 0,
                max: 1,
                divisions: 20,
                label: '${(clip.duckAmount * 100).round()}%',
                onChangeStart: (_) => ref
                    .read(editorProvider.notifier)
                    .beginTimelineGestureEdit(),
                onChanged: (value) =>
                    _updateSelectedClipDucking(clip, amount: value),
                onChangeEnd: (_) =>
                    ref.read(editorProvider.notifier).endTimelineGestureEdit(),
              ),
              Text(
                'Attack ${clip.duckAttackMs}ms',
                style: TextStyle(color: kTextSecondary, fontSize: 12),
              ),
              Slider(
                key: const ValueKey('audio_duck_attack'),
                value: clip.duckAttackMs.toDouble().clamp(0, 1000),
                min: 0,
                max: 1000,
                divisions: 20,
                onChangeStart: (_) => ref
                    .read(editorProvider.notifier)
                    .beginTimelineGestureEdit(),
                onChanged: (value) =>
                    _updateSelectedClipDucking(clip, attackMs: value.round()),
                onChangeEnd: (_) =>
                    ref.read(editorProvider.notifier).endTimelineGestureEdit(),
              ),
              Text(
                'Release ${clip.duckReleaseMs}ms',
                style: TextStyle(color: kTextSecondary, fontSize: 12),
              ),
              Slider(
                key: const ValueKey('audio_duck_release'),
                value: clip.duckReleaseMs.toDouble().clamp(0, 2000),
                min: 0,
                max: 2000,
                divisions: 40,
                onChangeStart: (_) => ref
                    .read(editorProvider.notifier)
                    .beginTimelineGestureEdit(),
                onChanged: (value) =>
                    _updateSelectedClipDucking(clip, releaseMs: value.round()),
                onChangeEnd: (_) =>
                    ref.read(editorProvider.notifier).endTimelineGestureEdit(),
              ),
              OutlinedButton.icon(
                key: const ValueKey('audio_duck_sidechains'),
                onPressed: () => _chooseDuckingSidechains(clip),
                icon: const Icon(Icons.account_tree_outlined),
                label: Text(
                  clip.duckSidechainTrackIds.isEmpty
                      ? 'Sidechain: all eligible lanes'
                      : 'Sidechains: ${clip.duckSidechainTrackIds.length}',
                ),
              ),
            ],
            Text(
              isVideoClip
                  ? 'Attached video audio can be mixed here without creating another timeline lane.'
                  : 'Audio clips now support volume plus simple fade in and fade out.',
              style: TextStyle(
                color: kTextSecondary,
                fontSize: 12,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: hasCustomMix
                    ? () => _updateSelectedClipAudioMix(
                        clip,
                        muted: false,
                        volume: 1,
                        fadeInMs: 0,
                        fadeOutMs: 0,
                        fadeInShape: AudioFadeShape.linear,
                        fadeOutShape: AudioFadeShape.linear,
                        pan: 0,
                        normalize: false,
                        channelMode: EditorAudioChannelMode.stereo,
                        leftGain: 1,
                        rightGain: 1,
                        targetLufs: -16,
                        peakLimitDb: -1.5,
                        pitchSemitones: 0,
                        timeStretch: 1,
                        preservePitch: true,
                      )
                    : null,
                icon: const Icon(Icons.restart_alt_rounded),
                label: const Text('Reset mix'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAdvancedAudioControls({
    required TimelineClip clip,
    required TimelineTrack? track,
    required EditorTimeline timeline,
  }) {
    final mix = clip.audioMix;
    final asset = timeline.assetForClip(clip);
    final rawAudioStreams = asset?.metadata['audioStreams'];
    final audioStreams = rawAudioStreams is List
        ? rawAudioStreams
              .whereType<Map>()
              .map((value) => Map<String, dynamic>.from(value))
              .toList()
        : <Map<String, dynamic>>[];
    final declaredStreamCount =
        (asset?.metadata['audioStreamCount'] as num?)?.toInt() ??
        audioStreams.length;
    final streamCount = math.max(1, declaredStreamCount);
    final selectedStream = mix.sourceStreamIndex
        .clamp(0, streamCount - 1)
        .toInt();
    final selectedStreamMetadata = selectedStream < audioStreams.length
        ? audioStreams[selectedStream]
        : const <String, dynamic>{};
    final sourceChannelCount = math.max(
      1,
      (selectedStreamMetadata['channels'] as num?)?.toInt() ??
          (asset?.metadata['audioChannels'] as num?)?.toInt() ??
          2,
    );
    final storedMeasurement = mix.loudnessAnalysis;
    String? currentMeasurementFingerprint;
    final measurementSourcePath = asset?.sourcePath?.trim();
    if (storedMeasurement != null &&
        track != null &&
        measurementSourcePath?.isNotEmpty == true) {
      try {
        currentMeasurementFingerprint = AudioMeterService.fingerprintForClip(
          timeline: timeline,
          track: track,
          clip: clip,
          asset: asset,
          sourcePath: measurementSourcePath!,
        );
      } catch (_) {
        currentMeasurementFingerprint = null;
      }
    }
    final measurementIsCurrent =
        storedMeasurement != null &&
        (currentMeasurementFingerprint == null ||
            storedMeasurement.sourceFingerprint ==
                currentMeasurementFingerprint);
    final measured = measurementIsCurrent ? storedMeasurement : null;
    final hasStaleMeasurement =
        storedMeasurement != null && !measurementIsCurrent;
    final isAnalyzing = _analyzingAudioClipId == clip.id;
    final bus = track?.audioBusId == null
        ? null
        : timeline.audioBuses
              .where((candidate) => candidate.id == track!.audioBusId)
              .firstOrNull;

    Widget slider({
      required String label,
      required double value,
      required double minimum,
      required double maximum,
      required int divisions,
      required String Function(double value) format,
      required ValueChanged<double> onChanged,
    }) {
      return Column(
        children: [
          _sheetSliderHeader(label, format(value)),
          Slider(
            value: value.clamp(minimum, maximum).toDouble(),
            min: minimum,
            max: maximum,
            divisions: divisions,
            label: format(value),
            onChangeStart: (_) =>
                ref.read(editorProvider.notifier).beginTimelineGestureEdit(),
            onChanged: onChanged,
            onChangeEnd: (_) =>
                ref.read(editorProvider.notifier).endTimelineGestureEdit(),
          ),
        ],
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: kSurfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kBorder),
      ),
      child: Material(
        type: MaterialType.transparency,
        textStyle: DefaultTextStyle.of(context).style,
        child: ExpansionTile(
          key: const ValueKey('advanced_audio_controls'),
          tilePadding: const EdgeInsets.symmetric(horizontal: 12),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
          leading: const Icon(Icons.tune_rounded, color: kAccent, size: 20),
          title: const Text(
            'Advanced routing & processing',
            style: TextStyle(
              color: kTextPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: const Text(
            'Channels, LUFS, pitch, stretch and buses',
            style: TextStyle(color: kTextSecondary, fontSize: 9),
          ),
          children: [
            if (streamCount > 1) ...[
              DropdownButtonFormField<int>(
                isExpanded: true,
                key: ValueKey('audio_source_stream_${clip.id}_$selectedStream'),
                initialValue: selectedStream,
                decoration: const InputDecoration(labelText: 'Audio stream'),
                items: [
                  for (var index = 0; index < streamCount; index++)
                    DropdownMenuItem(
                      value: index,
                      child: Text(() {
                        final metadata = index < audioStreams.length
                            ? audioStreams[index]
                            : const <String, dynamic>{};
                        final title = metadata['title']?.toString().trim();
                        final language = metadata['language']
                            ?.toString()
                            .trim();
                        final channels = (metadata['channels'] as num?)
                            ?.toInt();
                        return [
                          'Stream ${index + 1}',
                          if (title?.isNotEmpty == true) title!,
                          if (language?.isNotEmpty == true) language!,
                          if (channels != null) '$channels ch',
                        ].join(' • ');
                      }()),
                    ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  final metadata = value < audioStreams.length
                      ? audioStreams[value]
                      : const <String, dynamic>{};
                  final channels = math.max(
                    1,
                    (metadata['channels'] as num?)?.toInt() ?? 2,
                  );
                  _updateSelectedClipAudioMix(
                    clip,
                    sourceStreamIndex: value,
                    sourceLeftChannel: 0,
                    sourceRightChannel: math.min(1, channels - 1),
                  );
                },
              ),
              const SizedBox(height: 8),
            ],
            if (sourceChannelCount > 1) ...[
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      isExpanded: true,
                      key: ValueKey(
                        'audio_left_source_${clip.id}_$selectedStream',
                      ),
                      initialValue: mix.sourceLeftChannel
                          .clamp(0, sourceChannelCount - 1)
                          .toInt(),
                      decoration: const InputDecoration(labelText: 'Output L'),
                      items: [
                        for (var index = 0; index < sourceChannelCount; index++)
                          DropdownMenuItem(
                            value: index,
                            child: Text('Source ${index + 1}'),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          _updateSelectedClipAudioMix(
                            clip,
                            sourceLeftChannel: value,
                          );
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      isExpanded: true,
                      key: ValueKey(
                        'audio_right_source_${clip.id}_$selectedStream',
                      ),
                      initialValue: mix.sourceRightChannel
                          .clamp(0, sourceChannelCount - 1)
                          .toInt(),
                      decoration: const InputDecoration(labelText: 'Output R'),
                      items: [
                        for (var index = 0; index < sourceChannelCount; index++)
                          DropdownMenuItem(
                            value: index,
                            child: Text('Source ${index + 1}'),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          _updateSelectedClipAudioMix(
                            clip,
                            sourceRightChannel: value,
                          );
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            DropdownButtonFormField<EditorAudioChannelMode>(
              isExpanded: true,
              key: const ValueKey('audio_channel_mode'),
              initialValue: mix.channelMode,
              decoration: const InputDecoration(labelText: 'Source channels'),
              items: [
                for (final mode in EditorAudioChannelMode.values)
                  DropdownMenuItem(
                    value: mode,
                    child: Text(_audioChannelModeLabel(mode)),
                  ),
              ],
              onChanged: (mode) {
                if (mode != null) {
                  _updateSelectedClipAudioMix(clip, channelMode: mode);
                }
              },
            ),
            const SizedBox(height: 8),
            slider(
              label: 'Left channel gain',
              value: _linearGainToDb(mix.leftGain),
              minimum: -60,
              maximum: 6,
              divisions: 132,
              format: (value) => '${value.toStringAsFixed(1)} dB',
              onChanged: (value) => _updateSelectedClipAudioMix(
                clip,
                leftGain: _dbToLinearGain(value),
              ),
            ),
            slider(
              label: 'Right channel gain',
              value: _linearGainToDb(mix.rightGain),
              minimum: -60,
              maximum: 6,
              divisions: 132,
              format: (value) => '${value.toStringAsFixed(1)} dB',
              onChanged: (value) => _updateSelectedClipAudioMix(
                clip,
                rightGain: _dbToLinearGain(value),
              ),
            ),
            if (mix.normalize) ...[
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'TARGET STANDARD',
                  style: TextStyle(
                    color: kTextSecondary,
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  for (final preset in const [
                    (label: 'Streaming', lufs: -14.0, peak: -1.0),
                    (label: 'Podcast', lufs: -16.0, peak: -1.0),
                    (label: 'EBU R128', lufs: -23.0, peak: -1.0),
                    (label: 'ATSC A/85', lufs: -24.0, peak: -2.0),
                  ])
                    ChoiceChip(
                      key: ValueKey(
                        'loudness_preset_${preset.label.toLowerCase().replaceAll(' ', '_')}',
                      ),
                      label: Text(preset.label),
                      selected:
                          (mix.targetLufs - preset.lufs).abs() < 0.01 &&
                          (mix.peakLimitDb - preset.peak).abs() < 0.01,
                      onSelected: (_) => _updateSelectedClipAudioMix(
                        clip,
                        targetLufs: preset.lufs,
                        peakLimitDb: preset.peak,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              slider(
                label: 'Loudness target',
                value: mix.targetLufs,
                minimum: -30,
                maximum: -6,
                divisions: 48,
                format: (value) => '${value.toStringAsFixed(1)} LUFS',
                onChanged: (value) =>
                    _updateSelectedClipAudioMix(clip, targetLufs: value),
              ),
              slider(
                label: 'True-peak ceiling',
                value: mix.peakLimitDb,
                minimum: -12,
                maximum: -0.1,
                divisions: 119,
                format: (value) => '${value.toStringAsFixed(1)} dBTP',
                onChanged: (value) =>
                    _updateSelectedClipAudioMix(clip, peakLimitDb: value),
              ),
            ],
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                key: const ValueKey('analyze_audio_loudness'),
                onPressed: isAnalyzing ? null : () => _analyzeAudioClip(clip),
                icon: isAnalyzing
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.speed_rounded),
                label: Text(
                  isAnalyzing
                      ? 'Analyzing audio…'
                      : 'Analyze Peak / RMS / LUFS',
                ),
              ),
            ),
            if (measured != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: kSurface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: kBorder),
                ),
                child: Wrap(
                  spacing: 14,
                  runSpacing: 8,
                  children: [
                    _audioMeterValue(
                      'Peak',
                      '${measured.samplePeakDb.toStringAsFixed(1)} dBFS',
                    ),
                    _audioMeterValue(
                      'True peak',
                      '${measured.truePeakDb.toStringAsFixed(1)} dBTP',
                    ),
                    _audioMeterValue(
                      'RMS',
                      '${measured.rmsDb.toStringAsFixed(1)} dBFS',
                    ),
                    _audioMeterValue(
                      'Integrated',
                      '${measured.integratedLufs.toStringAsFixed(1)} LUFS',
                    ),
                    _audioMeterValue(
                      'LRA',
                      '${measured.loudnessRange.toStringAsFixed(1)} LU',
                    ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  'Export uses these measurements for deterministic two-pass loudness normalization. Re-analyze after changing effects.',
                  style: TextStyle(color: kTextSecondary, fontSize: 9),
                ),
              ),
            ],
            if (hasStaleMeasurement) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: kWarning.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: kWarning.withValues(alpha: 0.45)),
                ),
                child: const Text(
                  'The stored meter pass is stale because routing, gain, effects, or source media changed. Export falls back to safe one-pass normalization until you analyze again.',
                  style: TextStyle(color: kWarning, fontSize: 9),
                ),
              ),
            ],
            slider(
              label: 'Pitch',
              value: mix.pitchSemitones,
              minimum: -24,
              maximum: 24,
              divisions: 48,
              format: (value) => '${value.round()} semitones',
              onChanged: (value) =>
                  _updateSelectedClipAudioMix(clip, pitchSemitones: value),
            ),
            slider(
              label: 'Time stretch',
              value: mix.timeStretch,
              minimum: 0.25,
              maximum: 4,
              divisions: 75,
              format: (value) => '${value.toStringAsFixed(2)}×',
              onChanged: (value) =>
                  _updateSelectedClipAudioMix(clip, timeStretch: value),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Preserve pitch while stretching'),
              subtitle: const Text(
                'Uses FFmpeg tempo processing in preview and export',
              ),
              value: mix.preservePitch,
              onChanged: (value) =>
                  _updateSelectedClipAudioMix(clip, preservePitch: value),
            ),
            if (clip.type == TimelineTrackType.audio) ...[
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('fit_audio_target_duration'),
                      onPressed: () => _fitAudioClipToTarget(clip),
                      icon: const Icon(Icons.fit_screen_rounded),
                      label: const Text('Fit duration'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('crossfade_selected_audio'),
                      onPressed: _crossfadeSelectedAudioClips,
                      icon: const Icon(Icons.compare_arrows_rounded),
                      label: const Text('Crossfade 2'),
                    ),
                  ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'Fit uses pitch-preserving tempo processing. Crossfade overlaps clips on independent lanes with smooth curves.',
                  style: TextStyle(color: kTextSecondary, fontSize: 9),
                ),
              ),
            ],
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const ValueKey('open_audio_effect_stack'),
                onPressed: () => _openEffectStackSheet(
                  clip,
                  domain: EditorEffectDomain.audio,
                ),
                icon: const Icon(Icons.multitrack_audio_rounded),
                label: const Text('Open clip / track effect stack'),
              ),
            ),
            if (track != null) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      key: ValueKey(
                        'audio_bus_${track.id}_${bus?.id ?? 'master'}',
                      ),
                      initialValue: bus?.id ?? '',
                      decoration: const InputDecoration(
                        labelText: 'Output bus',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('Master output'),
                        ),
                        for (final candidate in timeline.audioBuses)
                          DropdownMenuItem(
                            value: candidate.id,
                            child: Text(candidate.name),
                          ),
                      ],
                      onChanged: (value) => ref
                          .read(editorProvider.notifier)
                          .assignTrackToAudioBus(
                            track.id,
                            value == null || value.isEmpty ? null : value,
                          ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    key: const ValueKey('create_audio_bus'),
                    tooltip: 'Create bus',
                    onPressed: () => _createAudioBusForTrack(track.id),
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
            ],
            if (bus != null) ...[
              const SizedBox(height: 8),
              slider(
                label: '${bus.name} gain',
                value: _linearGainToDb(bus.gain),
                minimum: -60,
                maximum: 6,
                divisions: 132,
                format: (value) => '${value.toStringAsFixed(1)} dB',
                onChanged: (value) => ref
                    .read(editorProvider.notifier)
                    .updateAudioBus(
                      bus.id,
                      (current) =>
                          current.copyWith(gain: _dbToLinearGain(value)),
                      recordHistory: false,
                    ),
              ),
              slider(
                label: '${bus.name} pan',
                value: bus.pan,
                minimum: -1,
                maximum: 1,
                divisions: 40,
                format: (value) => value.abs() < 0.025
                    ? 'Center'
                    : value < 0
                    ? 'L ${(value.abs() * 100).round()}'
                    : 'R ${(value * 100).round()}',
                onChanged: (value) => ref
                    .read(editorProvider.notifier)
                    .updateAudioBus(
                      bus.id,
                      (current) => current.copyWith(pan: value),
                      recordHistory: false,
                    ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilterChip(
                    label: const Text('Mute'),
                    selected: bus.muted,
                    onSelected: (value) => ref
                        .read(editorProvider.notifier)
                        .updateAudioBus(
                          bus.id,
                          (current) => current.copyWith(muted: value),
                        ),
                  ),
                  FilterChip(
                    label: const Text('Solo'),
                    selected: bus.solo,
                    onSelected: (value) => ref
                        .read(editorProvider.notifier)
                        .updateAudioBus(
                          bus.id,
                          (current) => current.copyWith(solo: value),
                        ),
                  ),
                  TextButton.icon(
                    onPressed: () => _openEffectStackSheet(
                      clip,
                      domain: EditorEffectDomain.audio,
                      preferredScope: EditorEffectScope.audioBus,
                    ),
                    icon: const Icon(Icons.graphic_eq_rounded, size: 17),
                    label: const Text('Bus FX'),
                  ),
                  IconButton(
                    key: const ValueKey('delete_audio_bus'),
                    tooltip: 'Delete bus and route its tracks to Master output',
                    onPressed:
                        timeline.tracks.any(
                          (track) =>
                              track.audioBusId == bus.id && track.isLocked,
                        )
                        ? null
                        : () => _deleteAudioBus(bus.id),
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _deleteAudioBus(String busId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete audio bus?'),
        content: const Text(
          'Its tracks will return to Master output. Bus processing will be removed. You can undo this change.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete bus'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (!ref.read(editorProvider.notifier).deleteAudioBus(busId)) {
      SnackBarHelper.showInfo(
        context,
        'The bus is unavailable or one of its tracks is locked.',
      );
    }
  }

  Future<void> _createAudioBusForTrack(String trackId) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create audio bus'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Bus name',
            hintText: 'Dialogue, Music, SFX…',
          ),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || !mounted) return;
    final busId = ref
        .read(editorProvider.notifier)
        .createAudioBusForTrack(trackId, name: name);
    if (busId == null) {
      SnackBarHelper.showInfo(context, 'The track is unavailable or locked.');
    }
  }

  ({TimelineTrack track, TimelineClip clip})? _separatedAudioForVideo(
    EditorTimeline timeline,
    String videoClipId,
  ) {
    for (final track in timeline.tracks) {
      for (final clip in track.clips) {
        if (clip.type == TimelineTrackType.audio &&
            clip.separatedAudioSourceClipId == videoClipId) {
          return (track: track, clip: clip);
        }
      }
    }
    return null;
  }

  ({TimelineTrack track, TimelineClip clip})? _audioOwnerForClip(
    EditorTimeline timeline,
    TimelineClip clip,
  ) => resolveEffectiveAudioOwner(timeline: timeline, clip: clip);
}
