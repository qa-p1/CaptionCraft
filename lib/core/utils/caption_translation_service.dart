import 'dart:convert';

import 'package:dio/dio.dart';

import '../../features/editor/models/subtitle_entry.dart';
import '../../features/editor/models/word_timing.dart';
import '../constants/groq_constants.dart';

/// Sends one batch of `{id: text}` cues and returns the raw model reply.
typedef CaptionTranslationTransport =
    Future<String> Function({
      required String model,
      required String systemPrompt,
      required String userPrompt,
    });

class CaptionTranslationException implements Exception {
  const CaptionTranslationException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Translates caption text while keeping every cue's id and timing, so the
/// result can replace the caption track as a single undoable edit and each
/// cue stays on its lane.
class CaptionTranslationService {
  CaptionTranslationService({CaptionTranslationTransport? transport})
    : _transport = transport ?? _groqTransport;

  /// Tried in order; a later model is used only when Groq rejects an earlier
  /// one as unknown or retired.
  static const models = ['openai/gpt-oss-120b', 'llama-3.3-70b-versatile'];

  /// Cues per request. Small enough to stay well inside output limits, large
  /// enough that the model sees surrounding lines for context.
  static const batchSize = 40;

  static const languages = [
    'English',
    'Spanish',
    'Hindi',
    'Hinglish (romanized Hindi)',
    'Portuguese',
    'French',
    'German',
    'Italian',
    'Arabic',
    'Bengali',
    'Urdu',
    'Indonesian',
    'Turkish',
    'Russian',
    'Japanese',
    'Korean',
    'Chinese (Simplified)',
    'Vietnamese',
    'Thai',
    'Filipino',
  ];

  final CaptionTranslationTransport _transport;

  static bool get isConfigured => GroqConstants.apiKey.isNotEmpty;

  Future<List<SubtitleEntry>> translate(
    List<SubtitleEntry> entries, {
    required String language,
    void Function(int done, int total)? onProgress,
  }) async {
    final target = language.trim();
    if (target.isEmpty) {
      throw const CaptionTranslationException('Choose a language first.');
    }
    final translatable = entries
        .where((entry) => entry.text.trim().isNotEmpty)
        .toList();
    final translated = <String, String>{};
    onProgress?.call(0, translatable.length);
    var modelIndex = 0;
    for (var start = 0; start < translatable.length; start += batchSize) {
      final batch = translatable.skip(start).take(batchSize).toList();
      final payload = {for (final entry in batch) entry.id: entry.text};
      while (true) {
        try {
          final reply = await _transport(
            model: models[modelIndex],
            systemPrompt: systemPrompt(target),
            userPrompt: jsonEncode(payload),
          );
          translated.addAll(parseReply(reply, payload.keys));
          break;
        } on TranslationModelUnavailable {
          if (++modelIndex >= models.length) {
            throw const CaptionTranslationException(
              'No translation model is available on Groq right now.',
            );
          }
        }
      }
      onProgress?.call(
        (start + batch.length).clamp(0, translatable.length),
        translatable.length,
      );
    }
    return [
      for (final entry in entries)
        if (translated[entry.id] case final text?)
          entry.copyWith(
            text: text,
            words: entry.words == null
                ? null
                : retimeWords(text, entry.startTime, entry.endTime),
            clearWords: entry.words != null && text.trim().isEmpty,
          )
        else
          entry,
    ];
  }

  static String systemPrompt(String language) =>
      'You translate video captions into $language. '
      'The user sends a JSON object mapping caption ids to caption text, in '
      'playback order. Reply with only a JSON object that has exactly the '
      'same keys, each mapped to its translation. Translate meaning, not '
      'word for word, and keep each caption about as short as the original '
      'so it still fits on screen. Keep line breaks, names, numbers, emoji '
      'and hashtags. Never merge, split, drop or add keys. If a caption is '
      'already in $language, return it unchanged.';

  /// Reads the model's JSON reply. Every requested id must come back as a
  /// string; anything else would silently desync captions from the video.
  static Map<String, String> parseReply(String reply, Iterable<String> ids) {
    var body = reply.trim();
    final fenced = RegExp(
      r'^```(?:json)?\s*([\s\S]*?)\s*```$',
    ).firstMatch(body);
    if (fenced != null) body = fenced.group(1)!;
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw const CaptionTranslationException(
        'The translation came back in an unexpected format. Try again.',
      );
    }
    if (decoded is! Map) {
      throw const CaptionTranslationException(
        'The translation came back in an unexpected format. Try again.',
      );
    }
    final result = <String, String>{};
    final missing = <String>[];
    for (final id in ids) {
      final value = decoded[id];
      if (value is String && value.trim().isNotEmpty) {
        result[id] = value.trim();
      } else {
        missing.add(id);
      }
    }
    if (missing.isNotEmpty) {
      throw CaptionTranslationException(
        '${missing.length} ${missing.length == 1 ? 'caption was' : 'captions were'} '
        'missing from the translation. Try again.',
      );
    }
    return result;
  }

  /// Spreads translated words across the cue in proportion to their length,
  /// so karaoke and word-pop styles keep animating after translation.
  /// Scripts written without spaces become one timed word.
  static List<WordTiming> retimeWords(
    String text,
    Duration start,
    Duration end,
  ) {
    final words = text
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    if (words.isEmpty || end <= start) return const [];
    final total = end.inMicroseconds - start.inMicroseconds;
    final weights = [for (final word in words) word.runes.length + 1];
    final weightSum = weights.fold<int>(0, (sum, weight) => sum + weight);
    final timings = <WordTiming>[];
    var cursor = 0;
    for (var i = 0; i < words.length; i++) {
      final next = i == words.length - 1
          ? total
          : cursor + (total * weights[i] / weightSum).round();
      timings.add(
        WordTiming(
          word: words[i],
          startTime: start + Duration(microseconds: cursor),
          endTime: start + Duration(microseconds: next),
        ),
      );
      cursor = next;
    }
    return timings;
  }

  static final Dio _dio = Dio(
    BaseOptions(
      baseUrl: GroqConstants.baseUrl,
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 90),
    ),
  );

  static Future<String> _groqTransport({
    required String model,
    required String systemPrompt,
    required String userPrompt,
  }) async {
    final apiKey = GroqConstants.apiKey;
    if (apiKey.isEmpty) {
      throw const CaptionTranslationException(
        'Connect Groq in Connected services to translate captions.',
      );
    }
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/chat/completions',
        options: Options(headers: {'Authorization': 'Bearer $apiKey'}),
        data: {
          'model': model,
          'temperature': 0.2,
          'response_format': {'type': 'json_object'},
          'messages': [
            {'role': 'system', 'content': systemPrompt},
            {'role': 'user', 'content': userPrompt},
          ],
        },
      );
      final choices = response.data?['choices'];
      Object? content;
      if (choices is List && choices.isNotEmpty) {
        final message = (choices.first as Map)['message'];
        if (message is Map) content = message['content'];
      }
      if (content is! String) {
        throw const CaptionTranslationException(
          'Groq returned an empty translation. Try again.',
        );
      }
      return content;
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      final body = error.response?.data;
      final errorBody = body is Map ? body['error'] : null;
      final code = errorBody is Map ? errorBody['code'] : null;
      if (status == 404 ||
          code == 'model_not_found' ||
          code == 'model_decommissioned') {
        throw const TranslationModelUnavailable();
      }
      throw CaptionTranslationException(switch (status) {
        401 || 403 => 'Groq rejected the API key. Check it in Settings.',
        429 => 'Groq rate limit reached. Wait a minute and try again.',
        null => 'Could not reach Groq. Check your connection.',
        _ => 'Translation failed (HTTP $status). Try again.',
      });
    }
  }
}

class TranslationModelUnavailable implements Exception {
  const TranslationModelUnavailable();
}
