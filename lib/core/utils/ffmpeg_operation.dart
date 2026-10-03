import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit_config.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_session.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/foundation.dart';

class FFmpegOperationCancelled implements Exception {
  @override
  String toString() => 'Operation cancelled.';
}

/// The render result shared by bundled native sessions and Linux CLI jobs.
class FFmpegResult {
  final FFmpegSession? _session;
  final int? _exitCode;
  final String? _logs;

  FFmpegResult.native(FFmpegSession session)
    : _session = session,
      _exitCode = null,
      _logs = null;

  FFmpegResult.command({required int exitCode, required String logs})
    : _session = null,
      _exitCode = exitCode,
      _logs = logs;

  Future<ReturnCode?> getReturnCode() async => _session != null
      ? await _session.getReturnCode()
      : ReturnCode(_exitCode!);

  Future<String?> getAllLogsAsString() async =>
      _session != null ? await _session.getAllLogsAsString() : _logs;
}

/// Owns cancellation from preparation through the last native render stage.
/// Other workflows retain their own native sessions and progress callbacks.
class FFmpegOperation {
  FFmpegOperation({Future<void> Function(int)? cancelSession})
    : _cancelSession = cancelSession ?? FFmpegKit.cancel;

  final Future<void> Function(int) _cancelSession;
  final Set<int> _sessionIds = {};
  final Set<Process> _processes = {};
  final Set<String> _filterScriptPaths = {};
  static Future<bool>? _optionFileSupport;
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void checkCancelled() {
    if (_cancelled) throw FFmpegOperationCancelled();
  }

  Future<void> cancel() async {
    _cancelled = true;
    await Future.wait([
      ..._sessionIds.toList().map(_cancelSession),
      ..._processes.toList().map(_stopProcess),
    ]);
  }

  Future<FFmpegResult> execute(
    List<String> arguments, {
    Duration? expectedDuration,
    void Function(double)? onProgress,
  }) async {
    checkCancelled();
    if (Platform.isLinux) {
      return _executeLinux(
        arguments,
        expectedDuration: expectedDuration,
        onProgress: onProgress,
      );
    }
    final completion = Completer<FFmpegSession>();
    var progressCallback = onProgress;
    final session = await FFmpegSession.create(
      arguments,
      (completed) {
        if (!completion.isCompleted) completion.complete(completed);
      },
      null,
      expectedDuration == null || expectedDuration <= Duration.zero
          ? null
          : (statistics) {
              if (_cancelled || statistics.getTime() <= 0) return;
              progressCallback?.call(
                (statistics.getTime() / expectedDuration.inMilliseconds).clamp(
                  0.0,
                  1.0,
                ),
              );
            },
    );
    final sessionId = session.getSessionId();
    if (sessionId == null) throw StateError('Native media session has no ID.');
    try {
      checkCancelled();
      _sessionIds.add(sessionId);
      await FFmpegKitConfig.asyncFFmpegExecute(session);
      // Cancellation can arrive while the native start request is pending.
      // Cancel again after that request to prevent a late-starting renderer.
      if (_cancelled) await _cancelSession(sessionId);
      return FFmpegResult.native(await completion.future);
    } finally {
      _sessionIds.remove(sessionId);
      // FFmpegKit retains session callbacks in its history. Release the
      // screen/pipeline callback even while that small trampoline survives.
      progressCallback = null;
    }
  }

  Future<FFmpegResult> _executeLinux(
    List<String> arguments, {
    Duration? expectedDuration,
    void Function(double)? onProgress,
  }) async {
    Directory? filterDirectory;
    final filterPaths = <String>[];
    final preparedArguments = List<String>.of(arguments);
    try {
      for (var index = 0; index + 1 < preparedArguments.length; index++) {
        final option = preparedArguments[index];
        if (!RegExp(
          r'^-(filter_complex|vf|af|filter:[va](?::\d+)?)$',
        ).hasMatch(option)) {
          continue;
        }
        final graph = preparedArguments[index + 1];
        if (utf8.encode(graph).length <= 32 * 1024) continue;
        // Linux limits each argv value independently. A dense automation graph
        // can exceed that limit even when the rest of the command is small.
        final modernOptionFiles = await (_optionFileSupport ??=
            _supportsOptionFiles());
        checkCancelled();
        filterDirectory ??= await Directory.systemTemp.createTemp(
          'captioncraft_ffmpeg_filters_',
        );
        checkCancelled();
        final path =
            '${filterDirectory.path}/graph_${filterPaths.length}.ffscript';
        await File(path).writeAsString(graph, flush: true);
        filterPaths.add(path);
        _filterScriptPaths.add(path);
        checkCancelled();
        preparedArguments[index] = modernOptionFiles
            ? '-/${option.substring(1)}'
            : switch (option) {
                '-filter_complex' => '-filter_complex_script',
                '-vf' => '-filter_script:v',
                '-af' => '-filter_script:a',
                _ => '-filter_script${option.substring('-filter'.length)}',
              };
        preparedArguments[index + 1] = path;
        index++;
      }
      checkCancelled();
      return await _runLinuxArguments(
        preparedArguments,
        expectedDuration: expectedDuration,
        onProgress: onProgress,
      );
    } finally {
      // The child and its output streams have finished before its graphs are
      // removed. This also covers cancellation during preparation and a failed
      // Process.start, so no scoped files survive a failed render.
      for (final path in filterPaths) {
        _filterScriptPaths.remove(path);
      }
      if (filterDirectory != null && await filterDirectory.exists()) {
        await filterDirectory.delete(recursive: true);
      }
    }
  }

  static Future<bool> _supportsOptionFiles() async {
    // FFmpeg removed the legacy *_script options in newer releases. Probe the
    // parser instead of assuming a particular distro's version/features.
    final missingPath =
        '${Directory.systemTemp.path}/captioncraft_ffmpeg_probe_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    final result = await Process.run('ffmpeg', [
      '-hide_banner',
      '-/filter_complex',
      missingPath,
    ]);
    final error = result.stderr.toString();
    return !error.contains('Unrecognized option') &&
        !error.contains('Option not found');
  }

  Future<FFmpegResult> _runLinuxArguments(
    List<String> arguments, {
    Duration? expectedDuration,
    void Function(double)? onProgress,
  }) async {
    final reportProgress =
        onProgress != null &&
        expectedDuration != null &&
        expectedDuration > Duration.zero;
    final process = await Process.start('ffmpeg', [
      '-nostdin',
      if (reportProgress) ...['-progress', 'pipe:1', '-nostats'],
      ...arguments,
    ]);
    _processes.add(process);
    var progressCallback = onProgress;
    final logs = StringBuffer();
    void appendLog(String line) {
      if (logs.length < 2 * 1024 * 1024) logs.writeln(line);
    }

    final stderr = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .forEach(appendLog);
    final stdout = process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .forEach((line) {
          if (reportProgress && line.startsWith('out_time_us=')) {
            final elapsedUs = int.tryParse(
              line.substring('out_time_us='.length),
            );
            if (!_cancelled && elapsedUs != null && elapsedUs >= 0) {
              progressCallback?.call(
                (elapsedUs / expectedDuration.inMicroseconds).clamp(0.0, 1.0),
              );
            }
          } else if (!reportProgress) {
            appendLog(line);
          }
        });
    try {
      // Cancellation can arrive while Process.start is creating the child.
      if (_cancelled) await _stopProcess(process);
      final exitCode = await process.exitCode;
      await Future.wait([stderr, stdout]);
      if (!_cancelled && exitCode == 0) progressCallback?.call(1);
      return FFmpegResult.command(
        exitCode: _cancelled ? ReturnCode.cancel : exitCode,
        logs: logs.toString(),
      );
    } finally {
      _processes.remove(process);
      progressCallback = null;
    }
  }

  static Future<void> _stopProcess(Process process) async {
    process.kill(ProcessSignal.sigterm);
    try {
      await process.exitCode.timeout(const Duration(seconds: 1));
    } on TimeoutException {
      process.kill(ProcessSignal.sigkill);
      await process.exitCode;
    }
  }

  @visibleForTesting
  void registerSessionForTesting(int id) => _sessionIds.add(id);

  @visibleForTesting
  List<String> get activeFilterScriptPaths =>
      List<String>.unmodifiable(_filterScriptPaths);
}
