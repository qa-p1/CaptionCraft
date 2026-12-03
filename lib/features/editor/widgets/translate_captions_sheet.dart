import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/caption_translation_service.dart';
import '../models/subtitle_entry.dart';
import 'resizable_editor_sheet.dart';

typedef CaptionTranslator =
    Future<List<SubtitleEntry>> Function(
      String language,
      void Function(int done, int total) onProgress,
    );

/// Picks a language, translates every cue and pops the translated entries.
/// The editor swaps them in as one undoable edit, so nothing is lost if the
/// translation reads badly.
class TranslateCaptionsSheet extends StatefulWidget {
  const TranslateCaptionsSheet({
    super.key,
    required this.cueCount,
    required this.translate,
  });

  final int cueCount;
  final CaptionTranslator translate;

  @override
  State<TranslateCaptionsSheet> createState() => _TranslateCaptionsSheetState();
}

class _TranslateCaptionsSheetState extends State<TranslateCaptionsSheet> {
  final _customLanguage = TextEditingController();
  String? _language;
  bool _running = false;
  int _done = 0;
  int _total = 0;
  String? _error;

  String get _target {
    final custom = _customLanguage.text.trim();
    return custom.isNotEmpty ? custom : (_language ?? '');
  }

  @override
  void dispose() {
    _customLanguage.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final language = _target;
    if (language.isEmpty || _running) return;
    setState(() {
      _running = true;
      _error = null;
      _done = 0;
      _total = widget.cueCount;
    });
    try {
      final translated = await widget.translate(language, (done, total) {
        if (mounted) {
          setState(() {
            _done = done;
            _total = total;
          });
        }
      });
      if (mounted) Navigator.of(context).pop(translated);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _error = error is CaptionTranslationException
            ? error.message
            : error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final target = _target;
    return ResizableEditorSheet(
      title: 'Translate captions',
      subtitle:
          '${widget.cueCount} ${widget.cueCount == 1 ? 'cue' : 'cues'} · '
          'timing stays the same',
      icon: Icons.translate_rounded,
      initialHeightFactor: 0.68,
      minHeightFactor: 0.45,
      maxHeightFactor: 0.92,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Every cue keeps its timing, lane and style. Undo brings the '
            'original text back.',
            style: TextStyle(color: kTextSecondary, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('translate_custom_language'),
            controller: _customLanguage,
            enabled: !_running,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Another language',
              hintText: 'e.g. Tamil, Swahili, Brazilian Portuguese',
              prefixIcon: Icon(Icons.edit_rounded, size: 18),
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _run(),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 2,
            children: [
              for (final language in CaptionTranslationService.languages)
                ChoiceChip(
                  key: ValueKey('translate_language_$language'),
                  label: Text(language),
                  selected:
                      _customLanguage.text.trim().isEmpty &&
                      _language == language,
                  onSelected: _running
                      ? null
                      : (_) => setState(() {
                          _language = language;
                          _customLanguage.clear();
                        }),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (_running) ...[
            LinearProgressIndicator(
              key: const ValueKey('translate_progress'),
              value: _total == 0 ? null : _done / _total,
            ),
            const SizedBox(height: 8),
            Text(
              'Translated $_done of $_total…',
              textAlign: TextAlign.center,
              style: const TextStyle(color: kTextSecondary, fontSize: 12.5),
            ),
            const SizedBox(height: 12),
          ],
          if (_error != null) ...[
            Text(
              _error!,
              key: const ValueKey('translate_error'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: kError, fontSize: 13),
            ),
            const SizedBox(height: 12),
          ],
          FilledButton.icon(
            key: const ValueKey('translate_apply'),
            onPressed: target.isEmpty || _running ? null : _run,
            icon: const Icon(Icons.translate_rounded, size: 18),
            label: Text(
              target.isEmpty ? 'Choose a language' : 'Translate to $target',
            ),
          ),
        ],
      ),
    );
  }
}
