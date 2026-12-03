import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/app_surface.dart';
import '../models/subtitle_entry.dart';
import '../models/timeline_models.dart';
import '../providers/editor_provider.dart';
import '../providers/playback_provider.dart';
import '../providers/subtitle_provider.dart';
import 'resizable_editor_sheet.dart';

/// Edits caption text one cue at a time.
///
/// Fixing a transcript is mostly walking through cues, so the sheet shows
/// where you are ("Caption 3 of 12"), moves to the previous or next cue on
/// the same track (saving as it goes), and keeps the playhead on the cue
/// being edited so the preview shows it.
class SubtitleEditModal extends ConsumerStatefulWidget {
  final SubtitleEntry entry;

  const SubtitleEditModal({super.key, required this.entry});

  /// Lines longer than this are hard to read on a phone screen.
  static const comfortableLineLength = 42;

  @override
  ConsumerState<SubtitleEditModal> createState() => _SubtitleEditModalState();
}

class _SubtitleEditModalState extends ConsumerState<SubtitleEditModal> {
  late final TextEditingController _textController = TextEditingController(
    text: widget.entry.text,
  );
  late SubtitleEntry _entry = widget.entry;

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  /// Every caption on the same track as [_entry], in time order.
  List<SubtitleEntry> _siblings() {
    final timeline = ref.read(editorProvider).timeline;
    for (final track in timeline.tracks) {
      if (!track.clips.any((clip) => clip.id == _entry.id)) continue;
      final cues =
          track.clips
              .where((clip) => clip.type == TimelineTrackType.subtitle)
              .map((clip) => clip.toSubtitleEntry())
              .whereType<SubtitleEntry>()
              .toList()
            ..sort((a, b) => a.startTime.compareTo(b.startTime));
      return cues;
    }
    return [_entry];
  }

  bool _save() {
    final text = _textController.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('A caption cannot be empty. Delete it instead.'),
        ),
      );
      return false;
    }
    if (text != _entry.text) {
      ref.read(subtitleProvider.notifier).updateText(_entry.id, text);
      _entry = _entry.copyWith(text: text);
    }
    return true;
  }

  void _goTo(SubtitleEntry target) {
    if (!_save()) return;
    final timeline = ref.read(editorProvider).timeline;
    final clip = timeline.tracks
        .expand((track) => track.clips)
        .where((clip) => clip.id == target.id)
        .firstOrNull;
    if (clip != null) {
      ref.read(editorProvider.notifier)
        ..selectTrack(clip.trackId)
        ..selectClip(clip.id);
    }
    ref.read(subtitleProvider.notifier).selectEntry(target.id);
    ref.read(playbackProvider.notifier).requestSeek(target.startTime);
    setState(() {
      _entry = target;
      _textController.value = TextEditingValue(
        text: target.text,
        selection: TextSelection.collapsed(offset: target.text.length),
      );
    });
  }

  void _delete(SubtitleEntry? next) {
    ref.read(subtitleProvider.notifier).deleteEntry(_entry.id);
    if (next == null) {
      Navigator.pop(context);
      return;
    }
    // Keep going with the following caption rather than closing.
    _entry = next;
    ref.read(subtitleProvider.notifier).selectEntry(next.id);
    ref.read(playbackProvider.notifier).requestSeek(next.startTime);
    setState(() => _textController.text = next.text);
  }

  static String _time(Duration value) {
    final minutes = value.inMinutes.toString().padLeft(2, '0');
    final seconds = (value.inMilliseconds % 60000 / 1000).toStringAsFixed(1);
    return '$minutes:${seconds.padLeft(4, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final siblings = _siblings();
    final index = siblings.indexWhere((cue) => cue.id == _entry.id);
    final previous = index > 0 ? siblings[index - 1] : null;
    final next = index >= 0 && index < siblings.length - 1
        ? siblings[index + 1]
        : null;
    final longest = _textController.text
        .split('\n')
        .fold<int>(0, (max, line) => line.length > max ? line.length : max);
    final tooLong = longest > SubtitleEditModal.comfortableLineLength;
    final position = index < 0
        ? 'Caption'
        : 'Caption ${index + 1} of ${siblings.length}';

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
          if (_save()) Navigator.pop(context);
        },
        const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true): () {
          if (next != null) _goTo(next);
        },
        const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): () {
          if (previous != null) _goTo(previous);
        },
      },
      child: ResizableEditorSheet(
        title: 'Edit caption',
        initialHeightFactor: 0.48,
        showHeader: false,
        contentPadding: EdgeInsets.zero,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppSheetHeader(
                title: 'Edit caption',
                showHandle: false,
                subtitle:
                    '$position · ${_time(_entry.startTime)}–${_time(_entry.endTime)}',
                icon: Icons.closed_caption_rounded,
                onClose: () {
                  if (_save()) Navigator.pop(context);
                },
                trailing: IconButton(
                  key: const ValueKey('caption_edit_delete'),
                  tooltip: 'Delete caption',
                  style: IconButton.styleFrom(
                    foregroundColor: kError,
                    backgroundColor: kError.withValues(alpha: 0.08),
                    side: BorderSide(color: kError.withValues(alpha: 0.22)),
                    minimumSize: const Size.square(36),
                    maximumSize: const Size.square(36),
                  ),
                  icon: const Icon(Icons.delete_outline_rounded, size: 19),
                  onPressed: () => _delete(next ?? previous),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
                child: TextField(
                  key: const ValueKey('caption_edit_text'),
                  controller: _textController,
                  minLines: 2,
                  maxLines: 5,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(
                    color: kTextPrimary,
                    fontSize: 17,
                    height: 1.45,
                  ),
                  decoration: const InputDecoration(
                    hintText: 'Type the caption…',
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        tooLong
                            ? 'Long line: viewers read about '
                                  '${SubtitleEditModal.comfortableLineLength} '
                                  'characters at a glance. Add a line break.'
                            : 'Return adds a line break.',
                        key: const ValueKey('caption_edit_hint'),
                        style: TextStyle(
                          color: tooLong ? kWarning : kTextTertiary,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '$longest/${SubtitleEditModal.comfortableLineLength}',
                      style: TextStyle(
                        color: tooLong ? kWarning : kTextTertiary,
                        fontSize: 12.5,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                decoration: const BoxDecoration(
                  color: Color(0x7A101316),
                  border: Border(top: BorderSide(color: kBorder)),
                ),
                child: Row(
                  children: [
                    IconButton.outlined(
                      key: const ValueKey('caption_edit_previous'),
                      tooltip: 'Previous caption',
                      onPressed: previous == null
                          ? null
                          : () => _goTo(previous),
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      key: const ValueKey('caption_edit_next'),
                      tooltip: 'Next caption',
                      onPressed: next == null ? null : () => _goTo(next),
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        key: const ValueKey('caption_edit_done'),
                        onPressed: () {
                          if (_save()) Navigator.pop(context);
                        },
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: const Text('Done'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
