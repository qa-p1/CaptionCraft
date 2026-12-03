import 'dart:convert';

import 'package:caption_craft/core/utils/caption_translation_service.dart';
import 'package:caption_craft/features/editor/models/subtitle_entry.dart';
import 'package:caption_craft/features/editor/models/word_timing.dart';
import 'package:caption_craft/features/editor/widgets/translate_captions_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Duration ms(int value) => Duration(milliseconds: value);

SubtitleEntry cue(int i, {bool words = false}) => SubtitleEntry(
  id: 'cue-$i',
  startTime: ms(i * 1000),
  endTime: ms(i * 1000 + 900),
  text: 'line $i',
  words: words
      ? [
          WordTiming(
            word: 'line',
            startTime: ms(i * 1000),
            endTime: ms(i * 1000 + 400),
          ),
          WordTiming(
            word: '$i',
            startTime: ms(i * 1000 + 400),
            endTime: ms(i * 1000 + 900),
          ),
        ]
      : null,
);

/// Echo transport: "translates" by upper-casing, recording each call.
class FakeTransport {
  final calls = <(String model, Map<String, dynamic> payload)>[];
  Set<String> unavailable = {};

  Future<String> call({
    required String model,
    required String systemPrompt,
    required String userPrompt,
  }) async {
    if (unavailable.contains(model)) throw const TranslationModelUnavailable();
    final payload = jsonDecode(userPrompt) as Map<String, dynamic>;
    calls.add((model, payload));
    return jsonEncode({
      for (final entry in payload.entries)
        entry.key: '${entry.value}'.toUpperCase(),
    });
  }
}

void main() {
  test('translates in batches and keeps ids, timing and style', () async {
    final transport = FakeTransport();
    final service = CaptionTranslationService(transport: transport.call);
    final entries = [for (var i = 0; i < 45; i++) cue(i, words: i == 3)];
    final progress = <(int, int)>[];

    final result = await service.translate(
      entries,
      language: 'Spanish',
      onProgress: (done, total) => progress.add((done, total)),
    );

    expect(transport.calls, hasLength(2));
    expect(transport.calls.first.$2, hasLength(40));
    expect(transport.calls.last.$2, hasLength(5));
    expect(progress.last, (45, 45));
    expect(result.map((e) => e.id), entries.map((e) => e.id));
    expect(result.map((e) => e.startTime), entries.map((e) => e.startTime));
    expect(result.map((e) => e.endTime), entries.map((e) => e.endTime));
    expect(result[7].text, 'LINE 7');
    expect(result[7].words, isNull);

    // Cues that had word timing keep animating: words are re-spread
    // across the same span.
    final words = result[3].words!;
    expect(words.map((w) => w.word), ['LINE', '3']);
    expect(words.first.startTime, entries[3].startTime);
    expect(words.last.endTime, entries[3].endTime);
    expect(words.first.endTime, words.last.startTime);
  });

  test('falls back to the next model when one is retired', () async {
    final transport = FakeTransport()
      ..unavailable = {CaptionTranslationService.models.first};
    final service = CaptionTranslationService(transport: transport.call);

    await service.translate([
      for (var i = 0; i < 41; i++) cue(i),
    ], language: 'Hindi');

    // Both batches go straight to the fallback once it is known to work.
    expect(transport.calls.map((call) => call.$1), [
      CaptionTranslationService.models[1],
      CaptionTranslationService.models[1],
    ]);
  });

  test('reports when no model is available', () async {
    final transport = FakeTransport()
      ..unavailable = CaptionTranslationService.models.toSet();
    final service = CaptionTranslationService(transport: transport.call);
    expect(
      service.translate([cue(1)], language: 'French'),
      throwsA(isA<CaptionTranslationException>()),
    );
  });

  test('parseReply accepts fenced JSON and rejects missing cues', () {
    expect(
      CaptionTranslationService.parseReply('```json\n{"a":" hola "}\n```', [
        'a',
      ]),
      {'a': 'hola'},
    );
    expect(
      () => CaptionTranslationService.parseReply('{"a":"hola"}', ['a', 'b']),
      throwsA(
        isA<CaptionTranslationException>().having(
          (error) => error.message,
          'message',
          contains('1 caption was missing'),
        ),
      ),
    );
    expect(
      () => CaptionTranslationService.parseReply('not json', ['a']),
      throwsA(isA<CaptionTranslationException>()),
    );
  });

  test('retimeWords covers the cue without gaps', () {
    final words = CaptionTranslationService.retimeWords(
      'uno dos tres',
      ms(1000),
      ms(2200),
    );
    expect(words, hasLength(3));
    expect(words.first.startTime, ms(1000));
    expect(words.last.endTime, ms(2200));
    for (var i = 1; i < words.length; i++) {
      expect(words[i].startTime, words[i - 1].endTime);
    }
    // Unspaced scripts become a single timed word.
    expect(CaptionTranslationService.retimeWords('你好世界', ms(0), ms(800)), [
      isA<WordTiming>().having((w) => w.word, 'word', '你好世界'),
    ]);
  });

  testWidgets('sheet translates to the chosen language and pops the result', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    String? requested;
    List<SubtitleEntry>? popped;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  popped = await showModalBottomSheet<List<SubtitleEntry>>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => TranslateCaptionsSheet(
                      cueCount: 2,
                      translate: (language, onProgress) async {
                        requested = language;
                        onProgress(2, 2);
                        return [cue(1).copyWith(text: 'hola')];
                      },
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final apply = find.byKey(const ValueKey('translate_apply'));
    expect(tester.widget<FilledButton>(apply).onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('translate_language_Spanish')));
    await tester.pump();
    expect(find.text('Translate to Spanish'), findsOneWidget);

    // A typed language overrides the chip.
    await tester.enterText(
      find.byKey(const ValueKey('translate_custom_language')),
      'Tamil',
    );
    await tester.pump();
    expect(find.text('Translate to Tamil'), findsOneWidget);

    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(requested, 'Tamil');
    expect(popped?.single.text, 'hola');
  });

  testWidgets('sheet shows the error and stays open when translation fails', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TranslateCaptionsSheet(
            cueCount: 1,
            translate: (language, onProgress) async =>
                throw const CaptionTranslationException(
                  'Groq rate limit reached. Wait a minute and try again.',
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('translate_language_French')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('translate_apply')));
    await tester.pumpAndSettle();

    expect(
      find.text('Groq rate limit reached. Wait a minute and try again.'),
      findsOneWidget,
    );
    expect(find.byType(TranslateCaptionsSheet), findsOneWidget);
  });
}
