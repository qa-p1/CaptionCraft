import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/text_to_speech_service.dart';
import 'resizable_editor_sheet.dart';

typedef SpeechSynthesizer =
    Future<({String path, Duration duration})> Function(
      String text,
      String voice,
      void Function(int done, int total) onProgress,
    );

/// Write or paste a script, pick a voice, and pop the generated WAV.
class TextToSpeechSheet extends StatefulWidget {
  const TextToSpeechSheet({
    super.key,
    required this.synthesize,
    required this.placementLabel,
    this.initialText = '',
  });

  final SpeechSynthesizer synthesize;

  /// Where the audio will land, e.g. "at 00:12".
  final String placementLabel;
  final String initialText;

  @override
  State<TextToSpeechSheet> createState() => _TextToSpeechSheetState();
}

class _TextToSpeechSheetState extends State<TextToSpeechSheet> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initialText,
  );
  String _voice = TextToSpeechService.voices.first.id;
  bool _running = false;
  int _done = 0;
  int _total = 0;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    final text = _text.text.trim();
    if (text.isEmpty || _running) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _running = true;
      _error = null;
      _done = 0;
      _total = TextToSpeechService.splitIntoChunks(text).length;
    });
    try {
      final result = await widget.synthesize(text, _voice, (done, total) {
        if (mounted) {
          setState(() {
            _done = done;
            _total = total;
          });
        }
      });
      if (mounted) Navigator.of(context).pop(result);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _error = error is TextToSpeechException
            ? error.message
            : error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final length = _text.text.trim().length;
    final tooLong = length > TextToSpeechService.maxScriptLength;
    return ResizableEditorSheet(
      title: 'Text to speech',
      subtitle: 'English voices · added ${widget.placementLabel}',
      icon: Icons.record_voice_over_rounded,
      initialHeightFactor: 0.66,
      minHeightFactor: 0.45,
      maxHeightFactor: 0.92,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('tts_text'),
            controller: _text,
            enabled: !_running,
            minLines: 4,
            maxLines: 8,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: 'Type or paste what the voice should say…',
              counterText: '$length / ${TextToSpeechService.maxScriptLength}',
              counterStyle: TextStyle(
                color: tooLong ? kError : kTextTertiary,
                fontSize: 12,
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 14),
          const Text(
            'VOICE',
            style: TextStyle(
              color: kTextTertiary,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 2,
            children: [
              for (final voice in TextToSpeechService.voices)
                ChoiceChip(
                  key: ValueKey('tts_voice_${voice.id}'),
                  showCheckmark: false,
                  avatar: const Icon(Icons.graphic_eq_rounded, size: 16),
                  label: Text(voice.label),
                  selected: _voice == voice.id,
                  onSelected: _running
                      ? null
                      : (_) => setState(() => _voice = voice.id),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (_running) ...[
            LinearProgressIndicator(
              key: const ValueKey('tts_progress'),
              value: _total == 0 ? null : _done / _total,
            ),
            const SizedBox(height: 8),
            Text(
              _total <= 1
                  ? 'Generating speech…'
                  : 'Generating part ${(_done + 1).clamp(1, _total)} of $_total…',
              textAlign: TextAlign.center,
              style: const TextStyle(color: kTextSecondary, fontSize: 12.5),
            ),
            const SizedBox(height: 12),
          ],
          if (_error != null) ...[
            Text(
              _error!,
              key: const ValueKey('tts_error'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: kError, fontSize: 13),
            ),
            const SizedBox(height: 12),
          ],
          FilledButton.icon(
            key: const ValueKey('tts_generate'),
            onPressed: length == 0 || tooLong || _running ? null : _generate,
            icon: const Icon(Icons.record_voice_over_rounded, size: 18),
            label: const Text('Generate and add'),
          ),
        ],
      ),
    );
  }
}
