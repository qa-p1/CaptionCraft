import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/audio_sync_service.dart';
import '../models/timeline_models.dart';
import '../services/timeline_audio_sync.dart';
import 'resizable_editor_sheet.dart';

/// Decodes a clip's audio into an onset envelope (see [AudioSyncService]).
typedef AudioEnvelopeLoader = Future<Float32List> Function(TimelineClip clip);

/// Moves clips to the given starts. Returns null on success or a readable
/// reason; the sheet stays open when it fails.
typedef AudioSyncApplier =
    String? Function(Map<String, Duration> starts, String referenceId);

/// Aligns two envelopes; see [AudioSync.align].
typedef AudioAligner =
    FutureOr<({Duration offset, double confidence})> Function(
      Float32List reference,
      Float32List other,
    );

/// Runs [AudioSync.align] off the UI isolate so long clips do not stutter
/// the editor.
Future<({Duration offset, double confidence})> alignInBackground(
  Float32List reference,
  Float32List other,
) => Isolate.run(() => AudioSync.align(reference, other));

class SyncByAudioOutcome {
  const SyncByAudioOutcome({required this.syncedClips});

  /// Clips that were moved to line up (0 when all were already in sync).
  final int syncedClips;
}

/// Listens to each selected clip, finds how far its audio is from the
/// reference clip's and lines confident matches up in one undoable move.
class SyncByAudioSheet extends StatefulWidget {
  const SyncByAudioSheet({
    super.key,
    required this.clips,
    required this.trackNames,
    required this.initialReferenceId,
    required this.loadEnvelope,
    required this.onApply,
    this.align = alignInBackground,
  });

  final List<TimelineClip> clips;
  final Map<String, String> trackNames;
  final String initialReferenceId;
  final AudioEnvelopeLoader loadEnvelope;
  final AudioSyncApplier onApply;
  final AudioAligner align;

  @override
  State<SyncByAudioSheet> createState() => _SyncByAudioSheetState();
}

class _Match {
  const _Match({required this.start, required this.confidence});

  final Duration start;
  final double confidence;

  bool get confident => confidence >= AudioSync.minimumConfidence;
}

class _SyncByAudioSheetState extends State<SyncByAudioSheet> {
  final Map<String, Float32List> _envelopes = {};
  final Map<String, String> _errors = {};
  final Map<String, _Match> _matches = {};
  late String _referenceId = widget.initialReferenceId;
  bool _loading = true;
  bool _aligning = false;
  int _generation = 0;
  String? _applyError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // One at a time: decoding is heavy and the clips are few.
    for (final clip in widget.clips) {
      try {
        final envelope = await widget.loadEnvelope(clip);
        if (!mounted) return;
        _envelopes[clip.id] = envelope;
      } catch (error) {
        if (!mounted) return;
        _errors[clip.id] = error is AudioSyncException
            ? error.message
            : "Could not read this clip's audio.";
      }
      setState(() {});
    }
    if (!mounted) return;
    setState(() => _loading = false);
    await _computeMatches();
  }

  Future<void> _computeMatches() async {
    final generation = ++_generation;
    setState(() {
      _matches.clear();
      _aligning = true;
    });
    final reference = _clip(_referenceId);
    final referenceEnvelope = _envelopes[_referenceId];
    final found = <String, _Match>{};
    if (reference != null && referenceEnvelope != null) {
      for (final clip in widget.clips) {
        if (clip.id == _referenceId) continue;
        final envelope = _envelopes[clip.id];
        if (envelope == null) continue;
        try {
          final result = await widget.align(referenceEnvelope, envelope);
          final start = TimelineAudioSync.targetStart(
            reference: reference,
            clip: clip,
            offset: result.offset,
          );
          found[clip.id] = _Match(
            start: Duration(
              milliseconds: (start.inMicroseconds / 1000).round(),
            ),
            confidence: result.confidence,
          );
        } catch (_) {
          // A failed comparison simply leaves that clip unmatched.
        }
        if (!mounted || generation != _generation) return;
      }
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _matches
        ..clear()
        ..addAll(found);
      _aligning = false;
    });
  }

  TimelineClip? _clip(String id) =>
      widget.clips.where((clip) => clip.id == id).firstOrNull;

  void _setReference(String id) {
    setState(() {
      _referenceId = id;
      _applyError = null;
    });
    _computeMatches();
  }

  Map<String, Duration> get _confidentStarts => {
    for (final MapEntry(key: id, value: match) in _matches.entries)
      if (match.confident) id: match.start,
  };

  void _apply() {
    final starts = _confidentStarts;
    if (starts.isEmpty) return;
    final error = widget.onApply(starts, _referenceId);
    if (!mounted) return;
    if (error != null) {
      setState(() => _applyError = error);
      return;
    }
    final moved = starts.entries
        .where((entry) => _clip(entry.key)?.startTime != entry.value)
        .length;
    Navigator.of(context).pop(SyncByAudioOutcome(syncedClips: moved));
  }

  @override
  Widget build(BuildContext context) {
    final starts = _confidentStarts;
    final busy = _loading || _aligning;
    final referenceFailed = !_loading && !_envelopes.containsKey(_referenceId);
    final weak = _matches.values.where((match) => !match.confident).length;
    return ResizableEditorSheet(
      title: 'Sync by audio',
      subtitle: '${widget.clips.length} clips',
      icon: Icons.graphic_eq_rounded,
      initialHeightFactor: 0.6,
      minHeightFactor: 0.4,
      maxHeightFactor: 0.9,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Lines up recordings of the same moment by their sound. Each clip '
            'moves on its own track, with its separated audio and captions. '
            'Undo puts everything back.',
            style: TextStyle(color: kTextSecondary, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 14),
          for (final clip in widget.clips) _row(clip),
          const SizedBox(height: 8),
          if (!_loading && referenceFailed)
            const Text(
              'The reference clip could not be read. Choose another one.',
              textAlign: TextAlign.center,
              style: TextStyle(color: kError, fontSize: 13),
            )
          else if (!busy && starts.isEmpty)
            const Text(
              'No confident match. Make sure the clips recorded the same '
              'moment and overlap by a few seconds.',
              textAlign: TextAlign.center,
              style: TextStyle(color: kTextSecondary, fontSize: 13),
            )
          else if (!busy && weak > 0)
            Text(
              '$weak ${weak == 1 ? 'clip stays' : 'clips stay'} where '
              '${weak == 1 ? 'it is' : 'they are'}: the match is too weak.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: kTextSecondary, fontSize: 12.5),
            ),
          if (_applyError != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _applyError!,
                key: const ValueKey('sync_error'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: kError, fontSize: 13),
              ),
            ),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const ValueKey('sync_apply'),
            onPressed: busy || starts.isEmpty ? null : _apply,
            icon: const Icon(Icons.join_inner_rounded, size: 18),
            label: Text(
              _loading
                  ? 'Listening…'
                  : _aligning
                  ? 'Matching…'
                  : starts.isEmpty
                  ? 'Sync'
                  : 'Sync ${starts.length} '
                        '${starts.length == 1 ? 'clip' : 'clips'}',
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(TimelineClip clip) {
    final isReference = clip.id == _referenceId;
    final error = _errors[clip.id];
    final match = _matches[clip.id];
    final ready = _envelopes.containsKey(clip.id);
    final track = widget.trackNames[clip.trackId];

    Widget status;
    if (error != null) {
      status = Text(
        error,
        textAlign: TextAlign.end,
        style: const TextStyle(color: kError, fontSize: 12.5),
      );
    } else if (!ready) {
      status = const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 8),
          Flexible(
            child: Text(
              'Listening…',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: kTextSecondary, fontSize: 12.5),
            ),
          ),
        ],
      );
    } else if (isReference) {
      status = Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: kAccentContainer,
          borderRadius: BorderRadius.circular(999),
        ),
        child: const Text(
          'Reference',
          style: TextStyle(
            color: kOnAccentContainer,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    } else if (match == null && _aligning) {
      status = const Text(
        'Matching…',
        style: TextStyle(color: kTextSecondary, fontSize: 12.5),
      );
    } else if (match == null) {
      status = const Text(
        '—',
        style: TextStyle(color: kTextSecondary, fontSize: 12.5),
      );
    } else {
      final move = match.start - clip.startTime;
      final percent = (match.confidence * 100).round();
      status = Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            formatSyncMove(move),
            style: TextStyle(
              color: match.confident ? kTextPrimary : kTextTertiary,
              fontWeight: FontWeight.w800,
              fontSize: 14,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          match.confident
              ? Text(
                  '$percent% match',
                  style: const TextStyle(color: kSuccess, fontSize: 12),
                )
              : Text(
                  'Low confidence · $percent%',
                  key: ValueKey('sync_low_${clip.id}'),
                  style: const TextStyle(color: kWarning, fontSize: 12),
                ),
        ],
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: isReference ? kSurfaceHigh : kSurfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: isReference ? kAccent : kBorder),
      ),
      child: Row(
        children: [
          Icon(
            clip.type == TimelineTrackType.video
                ? Icons.videocam_rounded
                : Icons.graphic_eq_rounded,
            size: 20,
            color: kTextSecondary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  clip.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: kTextPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (track != null)
                  Text(
                    track,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kTextSecondary, fontSize: 12),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(child: status),
          if (!isReference && ready && !_loading && !_aligning)
            IconButton(
              key: ValueKey('sync_reference_${clip.id}'),
              tooltip: 'Use as reference',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.push_pin_outlined, size: 18),
              onPressed: () => _setReference(clip.id),
            ),
        ],
      ),
    );
  }
}

/// A signed move in milliseconds with thousands separators, e.g. "−1,370 ms".
String formatSyncMove(Duration move) {
  final ms = move.inMicroseconds / 1000;
  final rounded = ms.round();
  if (rounded == 0) return 'In sync';
  final digits = rounded.abs().toString();
  final grouped = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) grouped.write(',');
    grouped.write(digits[i]);
  }
  return '${rounded < 0 ? '\u2212' : '+'}$grouped ms';
}
