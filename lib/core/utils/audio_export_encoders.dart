import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';

import '../../features/editor/models/export_settings.dart';

/// Runs FFmpeg with [arguments] and reports whether it succeeded.
typedef FfmpegProbeRunner = Future<bool> Function(List<String> arguments);

/// Finds out which audio-only export formats the bundled FFmpeg can encode.
///
/// FFmpegKit builds differ per platform: the published Windows package, for
/// example, ships without LAME. Instead of trusting a build name, each format
/// is proven by encoding a few milliseconds of silence, so the export dialog
/// never offers a format that cannot work.
class AudioExportEncoders {
  AudioExportEncoders({FfmpegProbeRunner? runner})
    : _runner = runner ?? _runWithFfmpegKit;

  /// Shared instance backed by the app's FFmpegKit.
  static final AudioExportEncoders instance = AudioExportEncoders();

  final FfmpegProbeRunner _runner;
  Future<List<ExportFormat>>? _available;

  /// Encoder name FFmpeg uses for [format].
  static String encoderFor(ExportFormat format) => switch (format) {
    ExportFormat.audioAac => 'aac',
    ExportFormat.audioMp3 => 'libmp3lame',
    ExportFormat.audioWav => 'pcm_s16le',
    ExportFormat.audioFlac => 'flac',
    _ => throw ArgumentError.value(format, 'format', 'Not an audio format.'),
  };

  /// Human name of the format, as shown in the export dialog.
  static String displayName(ExportFormat format) => switch (format) {
    ExportFormat.audioAac => 'AAC',
    ExportFormat.audioMp3 => 'MP3',
    ExportFormat.audioWav => 'WAV',
    ExportFormat.audioFlac => 'FLAC',
    _ => format.name,
  };

  static List<String> probeArguments(ExportFormat format) => [
    '-hide_banner',
    '-loglevel',
    'error',
    '-f',
    'lavfi',
    '-i',
    'anullsrc=r=48000:cl=stereo',
    '-t',
    '0.05',
    '-c:a',
    encoderFor(format),
    '-f',
    'null',
    '-',
  ];

  /// Formats that passed their probe, in dialog order. Probes run once.
  Future<List<ExportFormat>> availableFormats() {
    final pending = _available ??= _probeAll();
    // A probe pass where nothing worked is not cached: the native library may
    // simply not have been ready yet.
    pending.then((formats) {
      if (formats.isEmpty && identical(_available, pending)) _available = null;
    });
    return pending;
  }

  Future<List<ExportFormat>> _probeAll() async {
    final available = <ExportFormat>[];
    for (final format in ExportSettings.audioFormats) {
      bool works;
      try {
        works = await _runner(probeArguments(format));
      } catch (_) {
        works = false;
      }
      if (works) available.add(format);
    }
    return List.unmodifiable(available);
  }

  /// A readable message when an FFmpeg log shows that [format]'s encoder is
  /// missing from this build; null when the failure has another cause.
  static String? describeFailure(ExportFormat format, String log) {
    if (!ExportSettings.audioFormats.contains(format)) return null;
    final normalized = log.toLowerCase();
    final encoder = encoderFor(format);
    final missing =
        normalized.contains("unknown encoder '$encoder'") ||
        normalized.contains('unknown encoder "$encoder"') ||
        normalized.contains('encoder not found') ||
        (normalized.contains(encoder) &&
            normalized.contains('not found') &&
            normalized.contains('encoder'));
    if (!missing) return null;
    return '${displayName(format)} export is not available on this device. '
        'Choose AAC, WAV or FLAC instead.';
  }

  static Future<bool> _runWithFfmpegKit(List<String> arguments) async {
    final session = await FFmpegKit.executeWithArguments(arguments);
    return ReturnCode.isSuccess(await session.getReturnCode());
  }
}
