import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:caption_craft/core/utils/text_to_speech_service.dart';
import 'package:caption_craft/features/editor/widgets/text_to_speech_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 16-bit mono PCM WAV of [ms] milliseconds at [rate] Hz.
Uint8List pcmWav(int ms, {int rate = 24000, bool streamingSize = false}) {
  final frames = rate * ms ~/ 1000;
  final data = Uint8List(frames * 2);
  final view = ByteData.sublistView(data);
  for (var i = 0; i < frames; i++) {
    view.setInt16(i * 2, (i % 100 - 50) * 200, Endian.little);
  }
  final header = ByteData(44);
  void ascii(int offset, String value) {
    for (var i = 0; i < value.length; i++) {
      header.setUint8(offset + i, value.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  header.setUint32(4, 36 + data.length, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little); // PCM
  header.setUint16(22, 1, Endian.little); // mono
  header.setUint32(24, rate, Endian.little);
  header.setUint32(28, rate * 2, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  header.setUint32(40, streamingSize ? 0xFFFFFFFF : data.length, Endian.little);
  return Uint8List.fromList([...header.buffer.asUint8List(), ...data]);
}

void main() {
  group('chunking', () {
    test('packs sentences up to the request limit', () {
      final chunks = TextToSpeechService.splitIntoChunks(
        'Hi there. This is short!   And so is this?',
      );
      expect(chunks, ['Hi there. This is short! And so is this?']);
    });

    test('never exceeds the limit and keeps every word in order', () {
      final sentence = List.generate(60, (i) => 'word$i').join(' ');
      final script =
          'Intro line. $sentence. ${'x' * 450} Outro, with a clause; done.';
      final chunks = TextToSpeechService.splitIntoChunks(script);
      expect(
        chunks.every(
          (chunk) => chunk.length <= TextToSpeechService.maxChunkLength,
        ),
        isTrue,
      );
      expect(chunks.join(' ').replaceAll(' ', ''), script.replaceAll(' ', ''));
    });
  });

  group('WAV stitching', () {
    test('joins parts with a breath and reports the exact length', () {
      final joined = WavStitcher.join([
        pcmWav(500),
        pcmWav(250, streamingSize: true),
      ], gap: const Duration(milliseconds: 100));
      expect(joined.duration, const Duration(milliseconds: 850));
      expect(joined.bytes.length, 44 + 24000 * 2 * 850 ~/ 1000);
    });

    test('rejects mismatched formats', () {
      expect(
        () => WavStitcher.join([pcmWav(100), pcmWav(100, rate: 48000)]),
        throwsA(isA<TextToSpeechException>()),
      );
    });

    test('output is a valid WAV for FFmpeg', () async {
      final directory = await Directory.systemTemp.createTemp('cc-tts-');
      addTearDown(() => directory.delete(recursive: true));
      final joined = WavStitcher.join([pcmWav(400), pcmWav(600)]);
      final file = File('${directory.path}/joined.wav')
        ..writeAsBytesSync(joined.bytes);
      final ProcessResult probe;
      try {
        probe = await Process.run('ffprobe', [
          '-v',
          'error',
          '-show_format',
          '-show_streams',
          '-of',
          'json',
          file.path,
        ]);
      } on ProcessException {
        markTestSkipped('FFprobe is unavailable.');
        return;
      }
      expect(probe.exitCode, 0, reason: probe.stderr.toString());
      final info = jsonDecode(probe.stdout as String) as Map<String, dynamic>;
      final stream = (info['streams'] as List).single as Map<String, dynamic>;
      expect(stream['codec_name'], 'pcm_s16le');
      expect(stream['sample_rate'], '24000');
      expect(double.parse(info['format']['duration'] as String), 1.0);
    });
  });

  test('synthesize sends each chunk in order and writes one file', () async {
    final directory = await Directory.systemTemp.createTemp('cc-tts-');
    addTearDown(() => directory.delete(recursive: true));
    final sent = <(String, String)>[];
    final service = TextToSpeechService(
      outputDirectory: directory,
      transport: ({required text, required voice}) async {
        sent.add((text, voice));
        return pcmWav(300);
      },
    );
    final script = List.generate(
      8,
      (i) =>
          'Sentence number $i is here, '
          'and it carries on for a little while longer.',
    ).join(' ');
    final progress = <int>[];
    final result = await service.synthesize(
      script,
      voice: 'troy',
      onProgress: (done, total) => progress.add(done),
    );
    final chunks = TextToSpeechService.splitIntoChunks(script);
    expect(sent.map((call) => call.$1), chunks);
    expect(sent.every((call) => call.$2 == 'troy'), isTrue);
    expect(progress.last, chunks.length);
    expect(
      result.duration,
      const Duration(milliseconds: 300) * chunks.length +
          TextToSpeechService.breath * (chunks.length - 1),
    );
    expect(File(result.path).existsSync(), isTrue);
  });

  test('synthesize refuses empty and oversized scripts', () {
    final service = TextToSpeechService(
      transport: ({required text, required voice}) async => pcmWav(10),
    );
    expect(
      service.synthesize('   ', voice: 'autumn'),
      throwsA(isA<TextToSpeechException>()),
    );
    expect(
      service.synthesize('a' * 4001, voice: 'autumn'),
      throwsA(isA<TextToSpeechException>()),
    );
  });

  testWidgets('sheet sends the script and chosen voice, then pops', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    (String, String)? request;
    ({String path, Duration duration})? popped;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () async {
                popped =
                    await showModalBottomSheet<
                      ({String path, Duration duration})
                    >(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => TextToSpeechSheet(
                        initialText: 'Welcome back',
                        placementLabel: 'at 00:04',
                        synthesize: (text, voice, onProgress) async {
                          request = (text, voice);
                          onProgress(1, 1);
                          return (
                            path: '/tmp/x.wav',
                            duration: const Duration(seconds: 1),
                          );
                        },
                      ),
                    );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tts_voice_daniel')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('tts_generate')));
    await tester.pumpAndSettle();
    expect(request, ('Welcome back', 'daniel'));
    expect(popped?.path, '/tmp/x.wav');
  });
}
