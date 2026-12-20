import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/beat_detection_service.dart';
import '../models/timeline_models.dart';
import 'resizable_editor_sheet.dart';

/// Finds the beats of the music clip (see [BeatDetectionService]).
typedef BeatAnalyser = Future<BeatAnalysis> Function();

/// Applies an action at the given timeline beats.
typedef BeatAction = BeatActionResult Function(List<Duration> timelineBeats);

/// What an action did: how many markers or cuts, or why it could not.
class BeatActionResult {
  const BeatActionResult.success(this.count) : error = null;

  const BeatActionResult.failure(String this.error) : count = 0;

  final int count;
  final String? error;
}

enum BeatDetectionAction { markers, cuts }

class BeatDetectionOutcome {
  const BeatDetectionOutcome({required this.action, required this.count});

  final BeatDetectionAction action;
  final int count;
}

/// Listens to a music clip, shows its tempo and puts markers or cuts on its
/// beats.
class BeatDetectionSheet extends StatefulWidget {
  const BeatDetectionSheet({
    super.key,
    required this.clip,
    required this.analyse,
    required this.onAddMarkers,
    required this.onCutClips,
  });

  /// The clip whose music is analysed; beats are mapped through it.
  final TimelineClip clip;
  final BeatAnalyser analyse;
  final BeatAction onAddMarkers;
  final BeatAction onCutClips;

  @override
  State<BeatDetectionSheet> createState() => _BeatDetectionSheetState();
}

class _BeatDetectionSheetState extends State<BeatDetectionSheet> {
  static const int _offsetStepMs = 10;
  static const int _maximumOffsetMs = 250;

  BeatAnalysis? _analysis;
  String? _error;
  String? _actionError;
  BeatSpacing _spacing = BeatSpacing.every;
  int _offsetMs = 0;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    try {
      final analysis = await widget.analyse();
      if (!mounted) return;
      setState(() => _analysis = analysis);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _error = error is BeatDetectionException
            ? error.message
            : "Could not read this clip's audio.",
      );
    }
  }

  List<Duration> get _timelineBeats {
    final analysis = _analysis;
    if (analysis == null) return const [];
    return BeatDetectionService.toTimeline(
      clip: widget.clip,
      beats: BeatDetectionService.thin(
        analysis.beats,
        _spacing,
        downbeatPhase: analysis.downbeatPhase,
      ),
      offset: Duration(milliseconds: _offsetMs),
    );
  }

  void _nudge(int deltaMs) {
    setState(() {
      _offsetMs = (_offsetMs + deltaMs).clamp(
        -_maximumOffsetMs,
        _maximumOffsetMs,
      );
      _actionError = null;
    });
  }

  void _act(BeatDetectionAction action) {
    final beats = _timelineBeats;
    if (beats.isEmpty) return;
    final handler = action == BeatDetectionAction.markers
        ? widget.onAddMarkers
        : widget.onCutClips;
    final result = handler(beats);
    if (!mounted) return;
    if (result.error != null) {
      setState(() => _actionError = result.error);
      return;
    }
    Navigator.of(
      context,
    ).pop(BeatDetectionOutcome(action: action, count: result.count));
  }

  @override
  Widget build(BuildContext context) {
    final analysis = _analysis;
    final loading = analysis == null && _error == null;
    final confident = analysis != null && analysis.isConfident;
    final beats = _timelineBeats;
    final ready = confident && beats.isNotEmpty;
    return ResizableEditorSheet(
      title: 'Beats',
      subtitle: widget.clip.label,
      icon: Icons.music_note_rounded,
      initialHeightFactor: 0.62,
      minHeightFactor: 0.4,
      maxHeightFactor: 0.92,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Finds the beat of this music. Mark the beats on the timeline, '
            'or cut your video clips on them. Undo puts everything back.',
            style: TextStyle(color: kTextSecondary, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 16),
          if (loading)
            const _Listening()
          else if (_error != null)
            _Message(_error!, key: const ValueKey('beats_error'), error: true)
          else ...[
            _Tempo(analysis: analysis!, beatsInClip: beats.length),
            if (!confident)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: _Message(
                  'No steady beat found. Try a clip with a clear rhythm.',
                  key: ValueKey('beats_unconfident'),
                  error: true,
                ),
              ),
          ],
          const SizedBox(height: 18),
          const Text(
            'Use',
            style: TextStyle(
              color: kTextSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final spacing in BeatSpacing.values)
                ChoiceChip(
                  key: ValueKey('beats_spacing_${_keyFor(spacing)}'),
                  label: Text(spacing.label),
                  selected: _spacing == spacing,
                  onSelected: (_) => setState(() {
                    _spacing = spacing;
                    _actionError = null;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Offset',
                  style: TextStyle(
                    color: kTextSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('beats_offset_minus'),
                tooltip: 'Move beats 10 ms earlier',
                onPressed: _offsetMs <= -_maximumOffsetMs
                    ? null
                    : () => _nudge(-_offsetStepMs),
                icon: const Icon(Icons.remove_rounded),
              ),
              SizedBox(
                width: 72,
                child: Text(
                  _offsetMs == 0
                      ? '0 ms'
                      : '${_offsetMs > 0 ? '+' : '\u2212'}${_offsetMs.abs()} ms',
                  key: const ValueKey('beats_offset_value'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: kTextPrimary,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('beats_offset_plus'),
                tooltip: 'Move beats 10 ms later',
                onPressed: _offsetMs >= _maximumOffsetMs
                    ? null
                    : () => _nudge(_offsetStepMs),
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
          if (_actionError != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _Message(
                _actionError!,
                key: const ValueKey('beats_action_error'),
                error: true,
              ),
            ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            key: const ValueKey('beats_add_markers'),
            onPressed: ready ? () => _act(BeatDetectionAction.markers) : null,
            icon: const Icon(Icons.bookmark_add_outlined, size: 18),
            label: const Text('Add beat markers'),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            key: const ValueKey('beats_cut'),
            onPressed: ready ? () => _act(BeatDetectionAction.cuts) : null,
            icon: const Icon(Icons.content_cut_rounded, size: 18),
            label: const Text('Cut clips to beats'),
          ),
          const SizedBox(height: 6),
          const Text(
            'Cuts the selected video and image clips, or the base video '
            'under the music when none are selected.',
            textAlign: TextAlign.center,
            style: TextStyle(color: kTextTertiary, fontSize: 12),
          ),
        ],
      ),
    );
  }

  static String _keyFor(BeatSpacing spacing) => switch (spacing) {
    BeatSpacing.every => 'every',
    BeatSpacing.everySecond => 'every_second',
    BeatSpacing.bars => 'bars',
  };
}

class _Listening extends StatelessWidget {
  const _Listening();

  @override
  Widget build(BuildContext context) => const Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
      SizedBox(width: 10),
      Text(
        'Listening for the beat…',
        style: TextStyle(color: kTextSecondary, fontSize: 13),
      ),
    ],
  );
}

class _Tempo extends StatelessWidget {
  const _Tempo({required this.analysis, required this.beatsInClip});

  final BeatAnalysis analysis;
  final int beatsInClip;

  @override
  Widget build(BuildContext context) {
    final percent = (analysis.confidence * 100).round();
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: kSurfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kBorder),
      ),
      child: Row(
        children: [
          const Icon(Icons.graphic_eq_rounded, color: kAccent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  analysis.bpm > 0 ? '${analysis.bpm.round()} BPM' : '— BPM',
                  key: const ValueKey('beats_bpm'),
                  style: const TextStyle(
                    color: kTextPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  '$beatsInClip ${beatsInClip == 1 ? 'beat' : 'beats'} in '
                  'this clip',
                  key: const ValueKey('beats_count'),
                  style: const TextStyle(color: kTextSecondary, fontSize: 12.5),
                ),
              ],
            ),
          ),
          Text(
            '$percent% steady',
            style: TextStyle(
              color: analysis.isConfident ? kSuccess : kWarning,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text, {super.key, this.error = false});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: TextAlign.center,
    style: TextStyle(color: error ? kError : kTextSecondary, fontSize: 13),
  );
}
