import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../constants/groq_constants.dart';

class TextToSpeechException implements Exception {
  const TextToSpeechException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Synthesizes one chunk (≤ [TextToSpeechService.maxChunkLength] chars) to
/// WAV bytes.
typedef SpeechTransport =
    Future<Uint8List> Function({required String text, required String voice});

class SpeechVoice {
  const SpeechVoice(this.id, this.label);
  final String id;
  final String label;
}

/// Text to speech through Groq (Orpheus, English) with the user's own key.
///
/// Orpheus accepts 200 characters per request, so longer scripts are split
/// at sentence boundaries, synthesized in order and stitched into one WAV
/// with a short breath between chunks.
class TextToSpeechService {
  TextToSpeechService({SpeechTransport? transport, Directory? outputDirectory})
    : _transport = transport ?? _groqTransport,
      _outputDirectory = outputDirectory;

  static const model = 'canopylabs/orpheus-v1-english';
  static const maxChunkLength = 200;
  static const maxScriptLength = 4000;
  static const breath = Duration(milliseconds: 180);

  static const voices = [
    SpeechVoice('autumn', 'Autumn'),
    SpeechVoice('diana', 'Diana'),
    SpeechVoice('hannah', 'Hannah'),
    SpeechVoice('austin', 'Austin'),
    SpeechVoice('daniel', 'Daniel'),
    SpeechVoice('troy', 'Troy'),
  ];

  final SpeechTransport _transport;
  final Directory? _outputDirectory;

  static bool get isConfigured => GroqConstants.apiKey.isNotEmpty;

  Future<({String path, Duration duration})> synthesize(
    String script, {
    required String voice,
    void Function(int done, int total)? onProgress,
  }) async {
    final text = script.trim();
    if (text.isEmpty) {
      throw const TextToSpeechException('Write something to read aloud.');
    }
    if (text.length > maxScriptLength) {
      throw const TextToSpeechException(
        'That script is too long. Keep it under $maxScriptLength characters.',
      );
    }
    final chunks = splitIntoChunks(text);
    final parts = <Uint8List>[];
    onProgress?.call(0, chunks.length);
    for (var i = 0; i < chunks.length; i++) {
      parts.add(await _transport(text: chunks[i], voice: voice));
      onProgress?.call(i + 1, chunks.length);
    }
    final wav = WavStitcher.join(parts, gap: breath);
    final directory =
        _outputDirectory ??
        Directory(p.join((await getTemporaryDirectory()).path, 'speech'));
    await directory.create(recursive: true);
    final file = File(
      p.join(
        directory.path,
        'speech_${DateTime.now().millisecondsSinceEpoch}.wav',
      ),
    );
    await file.writeAsBytes(wav.bytes, flush: true);
    return (path: file.path, duration: wav.duration);
  }

  /// Sentence-sized chunks of at most [maxChunkLength] characters. Very long
  /// sentences fall back to clause and then word boundaries.
  static List<String> splitIntoChunks(String text) {
    final normalized = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final sentences = normalized
        .split(RegExp(r'(?<=[.!?…])\s+'))
        .where((sentence) => sentence.isNotEmpty);
    final pieces = <String>[];
    for (final sentence in sentences) {
      if (sentence.length <= maxChunkLength) {
        pieces.add(sentence);
        continue;
      }
      for (final clause in sentence.split(RegExp(r'(?<=[,;:])\s+'))) {
        if (clause.length <= maxChunkLength) {
          pieces.add(clause);
          continue;
        }
        var line = '';
        for (final word in clause.split(' ')) {
          final candidate = line.isEmpty ? word : '$line $word';
          if (candidate.length <= maxChunkLength) {
            line = candidate;
            continue;
          }
          if (line.isNotEmpty) pieces.add(line);
          // A single "word" longer than a chunk is cut hard.
          var rest = word;
          while (rest.length > maxChunkLength) {
            pieces.add(rest.substring(0, maxChunkLength));
            rest = rest.substring(maxChunkLength);
          }
          line = rest;
        }
        if (line.isNotEmpty) pieces.add(line);
      }
    }
    // Pack short sentences together so delivery flows naturally.
    final chunks = <String>[];
    for (final piece in pieces) {
      if (chunks.isNotEmpty &&
          chunks.last.length + 1 + piece.length <= maxChunkLength) {
        chunks[chunks.length - 1] = '${chunks.last} $piece';
      } else {
        chunks.add(piece);
      }
    }
    return chunks;
  }

  static final Dio _dio = Dio(
    BaseOptions(
      baseUrl: GroqConstants.baseUrl,
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 90),
    ),
  );

  static Future<Uint8List> _groqTransport({
    required String text,
    required String voice,
  }) async {
    final apiKey = GroqConstants.apiKey;
    if (apiKey.isEmpty) {
      throw const TextToSpeechException(
        'Connect Groq in Connected services to generate speech.',
      );
    }
    try {
      final response = await _dio.post<List<int>>(
        '/audio/speech',
        options: Options(
          headers: {'Authorization': 'Bearer $apiKey'},
          responseType: ResponseType.bytes,
        ),
        data: {
          'model': model,
          'input': text,
          'voice': voice,
          'response_format': 'wav',
        },
      );
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) {
        throw const TextToSpeechException('Groq returned no audio. Try again.');
      }
      return Uint8List.fromList(bytes);
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      throw TextToSpeechException(switch (status) {
        400 => 'Groq could not read that text. Try rephrasing it.',
        401 || 403 => 'Groq rejected the API key. Check it in Settings.',
        404 => 'Groq\'s speech model is unavailable right now.',
        429 => 'Groq rate limit reached. Wait a minute and try again.',
        null => 'Could not reach Groq. Check your connection.',
        _ => 'Speech generation failed (HTTP $status). Try again.',
      });
    }
  }
}

/// Minimal PCM WAV joiner: same format in, one file out.
final class WavStitcher {
  const WavStitcher._();

  static ({Uint8List bytes, Duration duration}) join(
    List<Uint8List> parts, {
    Duration gap = Duration.zero,
  }) {
    if (parts.isEmpty) {
      throw const TextToSpeechException('No audio was generated.');
    }
    final decoded = parts.map(_decode).toList();
    final format = decoded.first.format;
    for (final part in decoded.skip(1)) {
      if (!_sameFormat(part.format, format)) {
        throw const TextToSpeechException(
          'Speech chunks came back in different formats.',
        );
      }
    }
    final sampleRate = _u32(format, 4);
    final blockAlign = _u16(format, 12);
    final byteRate = _u32(format, 8);
    final gapFrames = (sampleRate * gap.inMicroseconds / 1e6).round();
    final gapBytes = gapFrames * blockAlign;
    final dataLength =
        decoded.fold<int>(0, (sum, part) => sum + part.data.length) +
        gapBytes * (decoded.length - 1);

    final builder = BytesBuilder(copy: false);
    void ascii(String value) => builder.add(value.codeUnits);
    void u32(int value) => builder.add(
      (ByteData(4)..setUint32(0, value, Endian.little)).buffer.asUint8List(),
    );
    ascii('RIFF');
    u32(4 + (8 + format.length) + (8 + dataLength));
    ascii('WAVE');
    ascii('fmt ');
    u32(format.length);
    builder.add(format);
    ascii('data');
    u32(dataLength);
    final silence = Uint8List(gapBytes);
    for (var i = 0; i < decoded.length; i++) {
      if (i > 0 && gapBytes > 0) builder.add(silence);
      builder.add(decoded[i].data);
    }
    final bytes = builder.toBytes();
    final duration = Duration(
      microseconds: byteRate == 0 ? 0 : (dataLength * 1e6 / byteRate).round(),
    );
    return (bytes: bytes, duration: duration);
  }

  static ({Uint8List format, Uint8List data}) _decode(Uint8List bytes) {
    if (bytes.length < 12 ||
        String.fromCharCodes(bytes.sublist(0, 4)) != 'RIFF' ||
        String.fromCharCodes(bytes.sublist(8, 12)) != 'WAVE') {
      throw const TextToSpeechException('Groq returned audio that is not WAV.');
    }
    Uint8List? format;
    Uint8List? data;
    var offset = 12;
    final view = ByteData.sublistView(bytes);
    while (offset + 8 <= bytes.length) {
      final id = String.fromCharCodes(bytes.sublist(offset, offset + 4));
      var size = view.getUint32(offset + 4, Endian.little);
      final start = offset + 8;
      // Streaming encoders may leave the data size unset (0 or 0xFFFFFFFF).
      if (id == 'data' && (size == 0 || start + size > bytes.length)) {
        size = bytes.length - start;
      }
      final end = start + size;
      if (end > bytes.length) break;
      if (id == 'fmt ') format = bytes.sublist(start, end);
      if (id == 'data') data = bytes.sublist(start, end);
      offset = end + (size.isOdd ? 1 : 0);
    }
    if (format == null || data == null || _u16(format, 0) != 1) {
      throw const TextToSpeechException(
        'Groq returned audio in an unsupported WAV format.',
      );
    }
    return (format: format, data: data);
  }

  static bool _sameFormat(Uint8List a, Uint8List b) {
    if (a.length < 16 || b.length < 16) return false;
    for (var i = 0; i < 16; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static int _u16(Uint8List bytes, int offset) =>
      ByteData.sublistView(bytes).getUint16(offset, Endian.little);

  static int _u32(Uint8List bytes, int offset) =>
      ByteData.sublistView(bytes).getUint32(offset, Endian.little);
}
