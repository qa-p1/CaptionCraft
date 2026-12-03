import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../../../core/theme/app_theme.dart';
import '../models/timeline_models.dart';

class SourceMediaSelection {
  const SourceMediaSelection({
    required this.start,
    required this.end,
    this.append = false,
  });
  final Duration start;
  final Duration end;
  final bool append;
  Duration get duration => end - start;
}

/// Independent source playback never moves the timeline playhead.
class SourceMediaDialog extends StatefulWidget {
  const SourceMediaDialog({super.key, required this.asset});
  final EditorAssetReference asset;

  @override
  State<SourceMediaDialog> createState() => _SourceMediaDialogState();
}

class _SourceMediaDialogState extends State<SourceMediaDialog> {
  VideoPlayerController? _controller;
  String? _error;
  bool _ready = false;
  late double _durationMs;
  late RangeValues _range;

  bool get _still =>
      widget.asset.type == EditorAssetType.image ||
      widget.asset.type == EditorAssetType.sticker;

  @override
  void initState() {
    super.initState();
    final declared =
        (widget.asset.metadata['durationMs'] as num?)?.toDouble() ?? 0;
    _durationMs = declared.isFinite && declared > 0 ? declared : 4000;
    _range = RangeValues(0, _durationMs);
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    try {
      final source = widget.asset.sourcePath;
      if (source == null || !await File(source).exists()) {
        if (mounted) {
          setState(
            () => _error =
                'This media is offline. Relink it from the media pool to preview it.',
          );
        }
        return;
      }
      if (!mounted) return;
      if (_still) {
        setState(() => _ready = true);
        return;
      }
      final controller = VideoPlayerController.file(File(source));
      _controller = controller;
      await controller.initialize().timeout(const Duration(seconds: 20));
      if (!mounted) return;
      final duration = controller.value.duration.inMilliseconds.toDouble();
      if (duration <= 0) {
        throw StateError('This source has no readable duration.');
      }
      controller.addListener(_onPlaybackChanged);
      setState(() {
        _durationMs = duration;
        _range = RangeValues(0, duration);
        _ready = true;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Source preview unavailable. Relink offline media or use a supported source format.',
        );
      }
    }
  }

  void _onPlaybackChanged() {
    final controller = _controller;
    if (!mounted || controller == null) return;
    if (controller.value.isPlaying &&
        controller.value.position.inMilliseconds >= _range.end) {
      unawaited(_pauseSource());
    }
    setState(() {});
  }

  Future<void> _pauseSource() async {
    try {
      await _controller?.pause();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Source playback stopped. Reopen it to retry.');
      }
    }
  }

  Future<void> _togglePlayback() async {
    final controller = _controller;
    if (controller == null || !_ready) return;
    try {
      if (controller.value.isPlaying) {
        await controller.pause();
      } else {
        if (controller.value.position.inMilliseconds < _range.start ||
            controller.value.position.inMilliseconds >= _range.end) {
          await controller.seekTo(Duration(milliseconds: _range.start.round()));
        }
        if (mounted) await controller.play();
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not play this source. Close and reopen it to retry.',
        );
      }
    }
  }

  @override
  void dispose() {
    final controller = _controller;
    controller?.removeListener(_onPlaybackChanged);
    if (controller != null) unawaited(controller.dispose());
    super.dispose();
  }

  /// Marks the in or out point at the source playhead (keys I and O).
  void _mark({required bool inPoint}) {
    final controller = _controller;
    if (!_ready || controller == null) return;
    final at = controller.value.position.inMilliseconds.toDouble().clamp(
      0.0,
      _durationMs,
    );
    setState(() {
      if (inPoint) {
        _range = RangeValues(
          at,
          _range.end - at >= 1 ? _range.end : _durationMs,
        );
      } else if (at - _range.start >= 1) {
        _range = RangeValues(_range.start, at);
      }
    });
  }

  static String _timecode(double milliseconds) {
    final total = milliseconds.round();
    final minutes = total ~/ 60000;
    final seconds = (total ~/ 1000) % 60;
    final hundredths = (total % 1000) ~/ 10;
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}.'
        '${hundredths.toString().padLeft(2, '0')}';
  }

  Widget _readout(String label, double milliseconds) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: kTextSecondary, fontSize: 12)),
      Text(
        _timecode(milliseconds),
        style: const TextStyle(
          color: kTextPrimary,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );

  void _submit(bool append) => Navigator.pop(
    context,
    SourceMediaSelection(
      start: Duration(milliseconds: _range.start.round()),
      end: Duration(milliseconds: _range.end.round()),
      append: append,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final canInsert =
        _ready && _error == null && _range.end - _range.start >= 1;
    final canMark = _ready && _error == null && controller != null;
    final playing = controller?.value.isPlaying == true;
    final error = _error;
    Widget preview;
    if (error != null) {
      preview = Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.link_off_rounded, color: kWarning, size: 32),
            const SizedBox(height: 10),
            Text(
              error,
              key: const ValueKey('source_media_error'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: kTextSecondary, fontSize: 13),
            ),
          ],
        ),
      );
    } else if (!_ready) {
      preview = const CircularProgressIndicator(strokeWidth: 2);
    } else if (_still) {
      preview = Image.file(
        File(widget.asset.sourcePath!),
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => const Text('Image preview unavailable'),
      );
    } else if (widget.asset.type == EditorAssetType.audio) {
      preview = const Icon(
        Icons.graphic_eq_rounded,
        size: 56,
        color: kTextSecondary,
      );
    } else {
      preview = AspectRatio(
        aspectRatio: controller!.value.aspectRatio > 0
            ? controller.value.aspectRatio
            : 16 / 9,
        child: VideoPlayer(controller),
      );
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): () =>
            unawaited(_togglePlayback()),
        const SingleActivator(LogicalKeyboardKey.keyI): () =>
            _mark(inPoint: true),
        const SingleActivator(LogicalKeyboardKey.keyO): () =>
            _mark(inPoint: false),
      },
      child: Focus(
        autofocus: true,
        child: AlertDialog(
          title: Text(
            widget.asset.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          content: SizedBox(
            width: 700,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: ColoredBox(
                      color: Colors.black,
                      child: SizedBox(
                        height: 240,
                        child: Center(child: preview),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: _readout('In', _range.start)),
                      Expanded(child: _readout('Out', _range.end)),
                      Expanded(
                        child: _readout('Length', _range.end - _range.start),
                      ),
                    ],
                  ),
                  if (!_still) ...[
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          key: const ValueKey('source_media_mark_in'),
                          tooltip: 'Mark in here (I)',
                          onPressed: canMark
                              ? () => _mark(inPoint: true)
                              : null,
                          icon: const Icon(Icons.first_page_rounded),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          key: const ValueKey('source_media_play'),
                          tooltip: playing
                              ? 'Pause (Space)'
                              : 'Play the selected range (Space)',
                          onPressed: canMark ? _togglePlayback : null,
                          icon: Icon(
                            playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          key: const ValueKey('source_media_mark_out'),
                          tooltip: 'Mark out here (O)',
                          onPressed: canMark
                              ? () => _mark(inPoint: false)
                              : null,
                          icon: const Icon(Icons.last_page_rounded),
                        ),
                      ],
                    ),
                  ],
                  RangeSlider(
                    min: 0,
                    max: _durationMs,
                    values: _range,
                    labels: RangeLabels(
                      _timecode(_range.start),
                      _timecode(_range.end),
                    ),
                    onChanged: _ready && error == null
                        ? (range) {
                            if (range.end - range.start >= 1) {
                              setState(() => _range = range);
                            }
                          }
                        : null,
                    onChangeEnd: _ready && controller != null
                        ? (range) async {
                            try {
                              await controller.pause();
                              await controller.seekTo(
                                Duration(milliseconds: range.start.round()),
                              );
                            } catch (_) {
                              if (mounted) {
                                setState(
                                  () => _error = 'Could not seek this source.',
                                );
                              }
                            }
                          }
                        : null,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            OutlinedButton(
              key: const ValueKey('source_media_append'),
              onPressed: canInsert ? () => _submit(true) : null,
              child: const Text('Add to end'),
            ),
            FilledButton(
              key: const ValueKey('source_media_insert'),
              onPressed: canInsert ? () => _submit(false) : null,
              child: const Text('Insert at playhead'),
            ),
          ],
        ),
      ),
    );
  }
}
