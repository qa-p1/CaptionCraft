import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/scene_detection_service.dart';
import '../models/timeline_models.dart';
import 'resizable_editor_sheet.dart';

/// Finds the timeline positions of scene changes in the clip.
typedef SceneDetector =
    Future<List<Duration>> Function(SceneSensitivity sensitivity);

/// Splits the clip at the cuts. Returns null on success or a readable
/// reason; the sheet stays open when it fails.
typedef SceneSplitter = String? Function(List<Duration> cuts);

class SceneSplitOutcome {
  const SceneSplitOutcome({required this.clips});

  /// How many clips the original became.
  final int clips;
}

/// Finds the hard cuts inside a video clip and splits it into one clip per
/// scene.
class SceneSplitSheet extends StatefulWidget {
  const SceneSplitSheet({
    super.key,
    required this.clip,
    required this.detect,
    required this.onSplit,
    this.onSeek,
  });

  final TimelineClip clip;
  final SceneDetector detect;
  final SceneSplitter onSplit;
  final ValueChanged<Duration>? onSeek;

  @override
  State<SceneSplitSheet> createState() => _SceneSplitSheetState();
}

class _SceneSplitSheetState extends State<SceneSplitSheet> {
  SceneSensitivity _sensitivity = SceneSensitivity.normal;
  List<Duration>? _cuts;
  bool _searching = false;
  String? _error;
  int _generation = 0;

  Future<void> _find() async {
    final generation = ++_generation;
    setState(() {
      _searching = true;
      _error = null;
      _cuts = null;
    });
    try {
      final cuts = await widget.detect(_sensitivity);
      if (!mounted || generation != _generation) return;
      setState(() {
        _cuts = cuts;
        _searching = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _searching = false;
        _error = error is SceneDetectionException
            ? error.message
            : "Could not read this clip's video.";
      });
    }
  }

  void _setSensitivity(SceneSensitivity sensitivity) {
    if (sensitivity == _sensitivity) return;
    setState(() {
      _sensitivity = sensitivity;
      // Results belong to the old sensitivity; a running search is dropped.
      _generation++;
      _searching = false;
      _cuts = null;
      _error = null;
    });
  }

  void _split() {
    final cuts = _cuts;
    if (cuts == null || cuts.isEmpty) return;
    final error = widget.onSplit(cuts);
    if (!mounted) return;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(SceneSplitOutcome(clips: cuts.length + 1));
  }

  @override
  Widget build(BuildContext context) {
    final cuts = _cuts;
    final count = cuts?.length ?? 0;
    return ResizableEditorSheet(
      title: 'Split scenes',
      subtitle: widget.clip.label,
      icon: Icons.movie_filter_rounded,
      initialHeightFactor: 0.6,
      minHeightFactor: 0.4,
      maxHeightFactor: 0.92,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Finds the hard cuts inside this clip and splits it into one '
            'clip per scene. Its separated audio and captions split with it; '
            'undo puts it back together.',
            style: TextStyle(color: kTextSecondary, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final sensitivity in SceneSensitivity.values)
                ChoiceChip(
                  key: ValueKey('scene_sensitivity_${sensitivity.name}'),
                  label: Text(sensitivity.label),
                  selected: _sensitivity == sensitivity,
                  onSelected: (_) => _setSensitivity(sensitivity),
                ),
            ],
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const ValueKey('scene_find'),
            onPressed: _searching ? null : _find,
            icon: _searching
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.search_rounded, size: 18),
            label: Text(_searching ? 'Looking for scenes…' : 'Find scenes'),
          ),
          const SizedBox(height: 12),
          if (_error != null)
            Text(
              _error!,
              key: const ValueKey('scene_error'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: kError, fontSize: 13),
            )
          else if (cuts != null && cuts.isEmpty)
            Text(
              _sensitivity == SceneSensitivity.sensitive
                  ? 'No scene changes found in this clip.'
                  : 'No scene changes found. Try Sensitive to catch softer '
                        'cuts.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: kTextSecondary, fontSize: 13),
            )
          else if (cuts != null)
            for (var i = 0; i < cuts.length; i++)
              _CutRow(
                key: ValueKey('scene_cut_$i'),
                index: i,
                at: cuts[i],
                onTap: widget.onSeek == null
                    ? null
                    : () => widget.onSeek!(cuts[i]),
              ),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const ValueKey('scene_split'),
            onPressed: count == 0 || _searching ? null : _split,
            icon: const Icon(Icons.content_cut_rounded, size: 18),
            label: Text(count == 0 ? 'Split' : 'Split into ${count + 1} clips'),
          ),
        ],
      ),
    );
  }
}

class _CutRow extends StatelessWidget {
  const _CutRow({super.key, required this.index, required this.at, this.onTap});

  final int index;
  final Duration at;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Material(
      color: kSurfaceElevated,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Text(
                'Scene ${index + 2}',
                style: const TextStyle(
                  color: kTextPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                formatSceneTime(at),
                style: const TextStyle(
                  color: kTextSecondary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 6),
                const Icon(
                  Icons.play_arrow_rounded,
                  size: 18,
                  color: kTextTertiary,
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// "m:ss.cc", e.g. 0:04.25.
String formatSceneTime(Duration value) {
  final centis = (value.inMicroseconds / 10000).round();
  final minutes = centis ~/ 6000;
  final seconds = (centis % 6000) ~/ 100;
  final fraction = centis % 100;
  return '$minutes:${seconds.toString().padLeft(2, '0')}.'
      '${fraction.toString().padLeft(2, '0')}';
}
