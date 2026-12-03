import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/silence_detection_service.dart';
import '../services/timeline_range_removal.dart';
import 'resizable_editor_sheet.dart';

typedef PauseDetector =
    Future<List<TimelineSpan>> Function(SilenceDetectionSettings settings);

enum PauseSensitivity {
  gentle(
    'Gentle',
    'Only long pauses',
    SilenceDetectionSettings(
      thresholdDb: -40,
      minimumSilence: Duration(milliseconds: 1000),
      padding: Duration(milliseconds: 200),
    ),
  ),
  natural('Natural', 'Tightens without rushing', SilenceDetectionSettings()),
  tight(
    'Tight',
    'Fast, jump-cut pacing',
    SilenceDetectionSettings(
      thresholdDb: -30,
      minimumSilence: Duration(milliseconds: 350),
      padding: Duration(milliseconds: 60),
    ),
  );

  const PauseSensitivity(this.label, this.description, this.settings);

  final String label;
  final String description;
  final SilenceDetectionSettings settings;
}

/// Finds pauses in a clip and returns the spans to cut. The editor applies
/// them across every track as a single undoable ripple edit.
class RemovePausesSheet extends StatefulWidget {
  const RemovePausesSheet({
    super.key,
    required this.clipLabel,
    required this.detect,
  });

  final String clipLabel;
  final PauseDetector detect;

  @override
  State<RemovePausesSheet> createState() => _RemovePausesSheetState();
}

class _RemovePausesSheetState extends State<RemovePausesSheet> {
  PauseSensitivity _sensitivity = PauseSensitivity.natural;
  List<TimelineSpan>? _found;
  bool _analysing = false;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _analyse();
  }

  Future<void> _analyse() async {
    final generation = ++_generation;
    setState(() {
      _analysing = true;
      _error = null;
    });
    try {
      final found = await widget.detect(_sensitivity.settings);
      if (!mounted || generation != _generation) return;
      setState(() {
        _found = found;
        _analysing = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _found = null;
        _analysing = false;
        _error = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    final total = found?.fold<Duration>(
      Duration.zero,
      (sum, span) => sum + span.duration,
    );
    return ResizableEditorSheet(
      title: 'Remove pauses',
      subtitle: widget.clipLabel,
      icon: Icons.content_cut_rounded,
      initialHeightFactor: 0.52,
      minHeightFactor: 0.4,
      maxHeightFactor: 0.8,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Cuts silent stretches from every track and closes the gaps. '
            'Captions move with the cut. Undo restores everything.',
            style: TextStyle(color: kTextSecondary, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 16),
          SegmentedButton<PauseSensitivity>(
            key: const ValueKey('pause_sensitivity'),
            segments: [
              for (final value in PauseSensitivity.values)
                ButtonSegment(value: value, label: Text(value.label)),
            ],
            selected: {_sensitivity},
            showSelectedIcon: false,
            onSelectionChanged: (selection) {
              setState(() => _sensitivity = selection.single);
              _analyse();
            },
          ),
          const SizedBox(height: 6),
          Text(
            _sensitivity.description,
            textAlign: TextAlign.center,
            style: const TextStyle(color: kTextSecondary, fontSize: 12.5),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 56,
            child: Center(
              child: _analysing
                  ? const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 12),
                        Text(
                          'Listening for pauses…',
                          style: TextStyle(color: kTextSecondary),
                        ),
                      ],
                    )
                  : _error != null
                  ? Text(
                      _error!,
                      key: const ValueKey('pause_error'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: kError, fontSize: 13),
                    )
                  : found == null || found.isEmpty
                  ? const Text(
                      'No pauses long enough to cut at this setting.',
                      key: ValueKey('pause_none'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: kTextSecondary),
                    )
                  : Text.rich(
                      key: const ValueKey('pause_summary'),
                      textAlign: TextAlign.center,
                      TextSpan(
                        children: [
                          TextSpan(
                            text:
                                '${found.length} '
                                '${found.length == 1 ? 'pause' : 'pauses'}',
                            style: const TextStyle(
                              color: kTextPrimary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const TextSpan(text: ' · saves '),
                          TextSpan(
                            text: _seconds(total!),
                            style: const TextStyle(
                              color: kAccent,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                        style: const TextStyle(
                          color: kTextSecondary,
                          fontSize: 17,
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const ValueKey('pause_apply'),
            onPressed: !_analysing && found != null && found.isNotEmpty
                ? () => Navigator.of(context).pop(found)
                : null,
            icon: const Icon(Icons.content_cut_rounded, size: 18),
            label: Text(
              found == null || found.isEmpty
                  ? 'Remove pauses'
                  : 'Remove ${found.length} '
                        '${found.length == 1 ? 'pause' : 'pauses'}',
            ),
          ),
        ],
      ),
    );
  }

  static String _seconds(Duration value) {
    final seconds = value.inMilliseconds / 1000;
    return seconds >= 60
        ? '${value.inMinutes}m ${(value.inSeconds % 60)}s'
        : '${seconds.toStringAsFixed(1)}s';
  }
}
