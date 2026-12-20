import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../core/theme/app_theme.dart';
import '../services/timeline_range_removal.dart';
import '../services/transcript_editing.dart';
import 'resizable_editor_sheet.dart';

/// Applies the cut. Returns null on success or a readable reason on failure;
/// the sheet stays open with the selection intact when the cut fails.
typedef TranscriptCutApplier = String? Function(List<TimelineSpan> spans);

/// What the transcript sheet closed with.
class TranscriptEditorOutcome {
  const TranscriptEditorOutcome.cut({
    required this.cutWords,
    required this.removed,
  }) : createCaptions = false;

  const TranscriptEditorOutcome.createCaptions()
    : cutWords = 0,
      removed = Duration.zero,
      createCaptions = true;

  final int cutWords;
  final Duration removed;

  /// The user asked to generate captions first.
  final bool createCaptions;
}

/// Edit the video by editing its words: select words (tap, or press and drag
/// across a run), filler words or search matches, then cut them. The editor
/// removes the matching time from every track as one undoable ripple edit.
class TranscriptEditorSheet extends StatefulWidget {
  const TranscriptEditorSheet({
    super.key,
    required this.words,
    required this.onApply,
    this.padding = const Duration(milliseconds: 50),
    this.canCreateCaptions = false,
  });

  final List<TranscriptWord> words;
  final TranscriptCutApplier onApply;

  /// Extra time cut around each selection, never into a kept word.
  final Duration padding;

  /// Offer a "Create captions" button in the empty state.
  final bool canCreateCaptions;

  @override
  State<TranscriptEditorSheet> createState() => _TranscriptEditorSheetState();
}

class _TranscriptEditorSheetState extends State<TranscriptEditorSheet> {
  final _wrapKey = GlobalKey();
  final _search = TextEditingController();
  final Set<int> _selected = {};
  late final List<TranscriptWord> _fillers = findFillers(widget.words);
  Set<int> _matches = const {};
  String? _error;

  // Press-and-drag state.
  int? _dragAnchor;
  bool _dragSelects = true;
  Set<int> _dragBaseline = const {};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<TranscriptWord> get _selectedWords => [
    for (final word in widget.words)
      if (_selected.contains(word.index)) word,
  ];

  List<TimelineSpan> get _spans => spansForWords(
    _selectedWords,
    transcript: widget.words,
    padding: widget.padding,
  );

  void _toggle(int index) {
    setState(() {
      _error = null;
      if (!_selected.remove(index)) _selected.add(index);
    });
  }

  void _selectAll(Iterable<TranscriptWord> words) {
    setState(() {
      _error = null;
      _selected.addAll(words.map((word) => word.index));
    });
  }

  void _onSearch(String query) {
    setState(() {
      _matches = searchTranscript(
        widget.words,
        query,
      ).map((word) => word.index).toSet();
    });
  }

  int? _indexAt(Offset globalPosition) {
    final box = _wrapKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached) return null;
    final result = BoxHitTestResult();
    box.hitTest(result, position: box.globalToLocal(globalPosition));
    for (final entry in result.path) {
      final target = entry.target;
      if (target is RenderMetaData && target.metaData is int) {
        return target.metaData as int;
      }
    }
    return null;
  }

  void _dragStart(Offset globalPosition) {
    final index = _indexAt(globalPosition);
    if (index == null) return;
    _dragAnchor = index;
    _dragSelects = !_selected.contains(index);
    _dragBaseline = {..._selected};
    _dragTo(index);
  }

  void _dragUpdate(Offset globalPosition) {
    final index = _indexAt(globalPosition);
    if (index == null || _dragAnchor == null) return;
    _dragTo(index);
  }

  void _dragTo(int index) {
    final anchor = _dragAnchor!;
    final low = anchor < index ? anchor : index;
    final high = anchor < index ? index : anchor;
    setState(() {
      _error = null;
      _selected
        ..clear()
        ..addAll(_dragBaseline);
      for (var i = low; i <= high; i++) {
        if (_dragSelects) {
          _selected.add(i);
        } else {
          _selected.remove(i);
        }
      }
    });
  }

  void _apply() {
    final spans = _spans;
    if (spans.isEmpty) return;
    final count = _selected.length;
    final removed = spans.fold<Duration>(
      Duration.zero,
      (sum, span) => sum + span.duration,
    );
    final error = widget.onApply(spans);
    if (!mounted) return;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(
      context,
    ).pop(TranscriptEditorOutcome.cut(cutWords: count, removed: removed));
  }

  @override
  Widget build(BuildContext context) {
    final words = widget.words;
    return ResizableEditorSheet(
      title: 'Edit by transcript',
      subtitle: words.isEmpty
          ? 'No captions yet'
          : '${words.length} ${words.length == 1 ? 'word' : 'words'}',
      icon: Icons.notes_rounded,
      initialHeightFactor: 0.72,
      minHeightFactor: 0.45,
      maxHeightFactor: 0.94,
      scrollable: words.isEmpty,
      child: words.isEmpty ? _empty(context) : _editor(context),
    );
  }

  Widget _empty(BuildContext context) {
    return Column(
      key: const ValueKey('transcript_empty'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        const Icon(
          Icons.subtitles_off_outlined,
          color: kTextTertiary,
          size: 36,
        ),
        const SizedBox(height: 12),
        const Text(
          'Create captions first',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: kTextPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Transcript editing works from your captions. Generate them from a '
          'clip with speech, then cut the video by deleting words.',
          textAlign: TextAlign.center,
          style: TextStyle(color: kTextSecondary, fontSize: 13, height: 1.4),
        ),
        if (widget.canCreateCaptions) ...[
          const SizedBox(height: 18),
          FilledButton.icon(
            key: const ValueKey('transcript_create_captions'),
            onPressed: () => Navigator.of(
              context,
            ).pop(const TranscriptEditorOutcome.createCaptions()),
            icon: const Icon(Icons.closed_caption_outlined, size: 18),
            label: const Text('Create captions'),
          ),
        ],
      ],
    );
  }

  Widget _editor(BuildContext context) {
    final words = widget.words;
    final spans = _spans;
    final removed = spans.fold<Duration>(
      Duration.zero,
      (sum, span) => sum + span.duration,
    );
    final count = _selected.length;
    final query = _search.text.trim();
    final wordList = DecoratedBox(
      decoration: BoxDecoration(
        color: kSurfaceSunken,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kBorder),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: GestureDetector(
          onLongPressStart: (details) => _dragStart(details.globalPosition),
          onLongPressMoveUpdate: (details) =>
              _dragUpdate(details.globalPosition),
          onLongPressEnd: (_) => _dragAnchor = null,
          child: Wrap(
            key: _wrapKey,
            spacing: 4,
            runSpacing: 6,
            children: [
              for (final word in words)
                MetaData(
                  metaData: word.index,
                  behavior: HitTestBehavior.opaque,
                  child: _WordChip(
                    key: ValueKey('transcript_word_${word.index}'),
                    word: word,
                    selected: _selected.contains(word.index),
                    matched: _matches.contains(word.index),
                    onTap: () => _toggle(word.index),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    // With the keyboard up, on a short phone or at large text sizes the
    // fixed controls leave no room for the words. The sheet then scrolls as
    // a whole and the word list keeps a usable height of its own.
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 260 * textScale + 120;
        final column = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
          children: [
            const Text(
              'Tap words to cut them, or press and drag across a run. The video, '
              'audio and captions lose that time together. Undo restores it.',
              style: TextStyle(
                color: kTextSecondary,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('transcript_search'),
                    controller: _search,
                    onChanged: _onSearch,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Find words',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () {
                                _search.clear();
                                _onSearch('');
                              },
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  key: const ValueKey('transcript_select_fillers'),
                  onPressed: _fillers.isEmpty
                      ? null
                      : () => _selectAll(_fillers),
                  icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
                  label: Text(
                    _fillers.isEmpty ? 'No fillers' : 'Select fillers',
                  ),
                ),
              ],
            ),
            if (query.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _matches.isEmpty
                            ? 'No matches'
                            : '${_matches.length} '
                                  '${_matches.length == 1 ? 'match' : 'matches'}',
                        style: const TextStyle(
                          color: kTextSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    if (_matches.isNotEmpty)
                      TextButton(
                        key: const ValueKey('transcript_select_matches'),
                        onPressed: () => _selectAll(
                          words.where((word) => _matches.contains(word.index)),
                        ),
                        child: const Text('Select matches'),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            compact
                ? SizedBox(height: 180, child: wordList)
                : Expanded(child: wordList),
            const SizedBox(height: 10),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _error!,
                  key: const ValueKey('transcript_error'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: kError, fontSize: 13),
                ),
              ),
            Row(
              children: [
                if (count > 0)
                  TextButton(
                    key: const ValueKey('transcript_clear'),
                    onPressed: () => setState(() {
                      _selected.clear();
                      _error = null;
                    }),
                    child: const Text('Clear'),
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('transcript_apply'),
                    onPressed: spans.isEmpty ? null : _apply,
                    icon: const Icon(Icons.content_cut_rounded, size: 18),
                    label: Text(
                      count == 0
                          ? 'Select words to cut'
                          : 'Cut $count ${count == 1 ? 'word' : 'words'} '
                                '(${formatTranscriptDuration(removed)})',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
        if (!compact) return column;
        return SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: column,
        );
      },
    );
  }
}

/// `m:ss.t` under a minute (so short cuts do not read as 0:00), `m:ss` above.
String formatTranscriptDuration(Duration value) {
  final minutes = value.inMinutes;
  final seconds = (value.inSeconds % 60).toString().padLeft(2, '0');
  if (minutes >= 1) return '$minutes:$seconds';
  final tenths = (value.inMilliseconds % 1000) ~/ 100;
  return '0:$seconds.$tenths';
}

class _WordChip extends StatelessWidget {
  const _WordChip({
    super.key,
    required this.word,
    required this.selected,
    required this.matched,
    required this.onTap,
  });

  final TranscriptWord word;
  final bool selected;
  final bool matched;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final background = selected
        ? kError.withValues(alpha: 0.18)
        : matched
        ? kAccentContainer
        : Colors.transparent;
    final border = matched
        ? kAccent
        : selected
        ? kError.withValues(alpha: 0.5)
        : Colors.transparent;
    return Semantics(
      button: true,
      selected: selected,
      label: word.text,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(color: border),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
            child: Text(
              word.text,
              style: TextStyle(
                color: selected ? kError : kTextPrimary,
                fontSize: 15,
                height: 1.3,
                fontStyle: word.isWholeCue ? FontStyle.italic : null,
                decoration: selected ? TextDecoration.lineThrough : null,
                decorationColor: kError,
                decorationThickness: 2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
