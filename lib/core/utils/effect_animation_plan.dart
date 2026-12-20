import 'dart:math' as math;

import '../../features/editor/models/editor_effect_models.dart';
import 'ffmpeg_filter_escape.dart';

/// Samples each authored key interval independently. Key boundaries (and the
/// instant before them) preserve peaks and Hold jumps. Native numeric commands
/// interpolate between these samples, so long intervals remain smooth without
/// allocating one graph branch for each frame of a long clip.
List<Duration> effectAnimationTimes({
  required EditorEffect effect,
  required Duration duration,
  required Duration parameterTimeOffset,
  required int framesPerSecond,
}) {
  final end = duration.inMicroseconds;
  final boundaries = <int>{0, end};
  for (final key in effect.keyframes) {
    final time = key.time.inMicroseconds - parameterTimeOffset.inMicroseconds;
    if (time > 0 && time < end) {
      boundaries.add(time);
      boundaries.add(time - 1);
    }
  }
  final ordered = boundaries.toList()..sort();
  final samples = <int>{...ordered};
  final parameters = effect.keyframes.map((key) => key.parameter).toSet();
  for (var index = 0; index + 1 < ordered.length; index++) {
    final start = ordered[index];
    final finish = ordered[index + 1];
    if (finish - start <= 1) continue;
    final changing = parameters.any((parameter) {
      final first = effect.parameterAt(
        parameter,
        parameterTimeOffset + Duration(microseconds: start),
      );
      final last = effect.parameterAt(
        parameter,
        parameterTimeOffset + Duration(microseconds: finish),
      );
      return (first - last).abs() > 0.000001;
    });
    if (!changing) continue;
    final count = ((finish - start) * math.max(1, framesPerSecond) / 1000000)
        .ceil()
        .clamp(1, 48);
    for (var sample = 1; sample < count; sample++) {
      samples.add(start + ((finish - start) * sample / count).round());
    }
  }
  return (samples.toList()..sort())
      .map((time) => Duration(microseconds: time))
      .toList();
}

class AnimatedEffectGraphPlan {
  const AnimatedEffectGraphPlan({
    required this.filters,
    required this.commandFilter,
  });

  final List<String> filters;
  final String? commandFilter;
}

/// Keeps the static graph's source-preserving topology and animates supported
/// native options by sending commands to uniquely named filter instances.
/// Unsupported options use the caller's source-preserving segment fallback.
AnimatedEffectGraphPlan? planAnimatedEffectGraph({
  required List<Duration> times,
  required List<String> Function(Duration time) graphAt,
  required Duration filterTimeOffset,
  required String targetPrefix,
}) {
  final snapshots = times.map((time) => _parseGraph(graphAt(time))).toList();
  if (snapshots.isEmpty) return null;
  final initial = snapshots.first;
  if (snapshots.any((snapshot) => snapshot.length != initial.length)) {
    return null;
  }
  final changing = <int, Set<String>>{};
  for (var index = 0; index < initial.length; index++) {
    final keys = initial[index].options.keys;
    for (final key in keys) {
      if (!snapshots.any(
        (snapshot) =>
            snapshot[index].options[key] != initial[index].options[key],
      )) {
        continue;
      }
      if (!(_runtimeOptions[initial[index].name]?.contains(key) ?? false)) {
        return null;
      }
      (changing[index] ??= {}).add(key);
    }
  }
  final commands = <String>[];
  for (final entry in changing.entries) {
    final filter = initial[entry.key];
    final target = '${filter.name}@${targetPrefix}_${entry.key}';
    for (final key in entry.value) {
      for (var interval = 0; interval + 1 < times.length; interval++) {
        final first = snapshots[interval][entry.key].options[key]!;
        final last = snapshots[interval + 1][entry.key].options[key]!;
        if (first == last) continue;
        final start = _seconds(filterTimeOffset + times[interval]);
        final end = _seconds(filterTimeOffset + times[interval + 1]);
        final from = double.tryParse(first);
        final to = double.tryParse(last);
        if (from != null && to != null) {
          commands.add(
            '$start-$end [expr] $target $key $first+(${to - from})*TI',
          );
        }
        commands.add('$end [enter] $target $key ${_commandArgument(last)}');
      }
    }
  }
  return AnimatedEffectGraphPlan(
    filters: [
      for (final statement in initial.map((filter) => filter.statement).toSet())
        [
          for (var index = 0; index < initial.length; index++)
            if (initial[index].statement == statement)
              initial[index].render(
                changing.containsKey(index) ? '${targetPrefix}_$index' : null,
              ),
        ].join(','),
    ],
    commandFilter: commands.isEmpty
        ? null
        : 'sendcmd=c=${escapeFfmpegFilterValue(commands.join(';'))}',
  );
}

// These options accept runtime commands in the supported FFmpeg filter set.
const _runtimeOptions = <String, Set<String>>{
  'gblur': {'sigma', 'sigmaV', 'steps', 'planes'},
  'avgblur': {'sizeX', 'sizeY', 'planes'},
  'pixelize': {'w', 'h', 'width', 'height', 'mode', 'm', 'planes', 'p'},
  'blend': {'all_opacity', 'all_expr'},
  'lutrgb': {'r', 'g', 'b', 'a'},
  'eq': {
    'brightness',
    'contrast',
    'saturation',
    'gamma',
    'gamma_r',
    'gamma_g',
    'gamma_b',
    'gamma_weight',
  },
  'colorchannelmixer': {'rr', 'gg', 'bb', 'aa'},
  'overlay': {'x', 'y'},
  'chromashift': {'cbh', 'cbv', 'crh', 'crv'},
  'unsharp': {'luma_amount', 'chroma_amount', 'la', 'ca'},
  'hue': {'h', 'H', 's', 'b'},
};

class _GraphFilter {
  _GraphFilter(
    this.prefix,
    this.name,
    this.arguments,
    this.suffix,
    this.statement,
  ) : options = {
        for (final option in _split(arguments, ':').indexed)
          (option.$2.contains('=')
              ? option.$2.substring(0, option.$2.indexOf('='))
              : '#${option.$1}'): _unquote(
            option.$2.substring(
              option.$2.contains('=') ? option.$2.indexOf('=') + 1 : 0,
            ),
          ),
      };

  final String prefix;
  final String name;
  final String arguments;
  final String suffix;
  final int statement;
  final Map<String, String> options;

  String render(String? target) =>
      '$prefix$name${target == null ? '' : '@$target'}${arguments.isEmpty ? '' : '=$arguments'}$suffix';
}

List<_GraphFilter> _parseGraph(List<String> graph) {
  final result = <_GraphFilter>[];
  for (final statement in graph.indexed) {
    for (final text in _split(statement.$2, ',')) {
      if (text.isEmpty) continue;
      final match = RegExp(
        r'^((?:\[[^\]]+\])*)([a-zA-Z0-9_]+)(?:=(.*?))?((?:\[[^\]]+\])*)$',
      ).firstMatch(text)!;
      result.add(
        _GraphFilter(
          match[1]!,
          match[2]!,
          match[3] ?? '',
          match[4]!,
          statement.$1,
        ),
      );
    }
  }
  return result;
}

List<String> _split(String text, String delimiter) {
  final result = <String>[];
  var start = 0;
  var quoted = false;
  for (var index = 0; index < text.length; index++) {
    if (text[index] == r'\') {
      index++;
      continue;
    }
    if (text[index] == "'") quoted = !quoted;
    if (!quoted && text[index] == delimiter) {
      result.add(text.substring(start, index));
      start = index + 1;
    }
  }
  result.add(text.substring(start));
  return result;
}

String _unquote(String value) => value.startsWith("'") && value.endsWith("'")
    ? value.substring(1, value.length - 1)
    : value;

String _commandArgument(String value) =>
    "'${value.replaceAll(r'\', r'\\').replaceAll("'", "'\\''")}'";

String _seconds(Duration time) =>
    (time.inMicroseconds / 1000000).toStringAsFixed(6);
