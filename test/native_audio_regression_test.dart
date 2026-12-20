import 'dart:io';
import 'dart:typed_data';

import 'package:caption_craft/core/utils/timeline_export_service.dart';
import 'package:caption_craft/features/editor/models/editor_effect_models.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'deReverb safely flushes short final blocks at every room setting',
    () async {
      if (!await _hasFfmpeg()) return;
      for (final room in [0.0, 0.5, 1.0]) {
        for (final duration in [0.001, 0.01, 0.4]) {
          final filters =
              TimelineExportService.buildAudioEffectFiltersForTesting(
                EditorEffectStack(
                  effects: [
                    EditorEffect(
                      type: EditorEffectType.deReverb,
                      parameters: {'room': room},
                    ),
                  ],
                ),
              );
          final result = await _ffmpeg([
            '-f',
            'lavfi',
            '-i',
            'sine=sample_rate=44100:duration=$duration',
            '-af',
            '${filters.join(',')},atrim=duration=$duration',
            '-f',
            's16le',
            '-ac',
            '1',
            '-',
          ], binary: true);
          final samples = (result.stdout as List<int>).length ~/ 2;
          expect(samples, closeTo(duration * 48000, 1));
        }
      }
    },
  );

  test(
    'limiter clamps restored attack and release values to native bounds',
    () async {
      if (!await _hasFfmpeg()) return;
      for (final values in [
        (0.01, 0.01),
        (5.0, 50.0),
        (80.0, 8000.0),
        (500.0, 10000.0),
      ]) {
        final filters = TimelineExportService.buildAudioEffectFiltersForTesting(
          EditorEffectStack(
            effects: [
              EditorEffect(
                type: EditorEffectType.limiter,
                parameters: {'attack': values.$1, 'release': values.$2},
              ),
            ],
          ),
        );
        await _ffmpeg([
          '-f',
          'lavfi',
          '-i',
          'sine=sample_rate=48000:duration=0.2',
          '-af',
          filters.join(','),
          '-f',
          'null',
          '-',
        ]);
      }
    },
  );

  test(
    'pitch and non-preserving stretch retain timing across sample rates',
    () async {
      if (!await _hasFfmpeg()) return;
      final directory = await Directory.systemTemp.createTemp(
        'audio_rate_regression_',
      );
      addTearDown(() => directory.delete(recursive: true));
      for (final rate in [32000, 44100, 48000, 96000]) {
        final source = '${directory.path}/source$rate.wav';
        await _ffmpeg([
          '-f',
          'lavfi',
          '-i',
          'sine=frequency=440:sample_rate=$rate:duration=4',
          '-c:a',
          'pcm_s16le',
          source,
        ]);
        for (final pitch in [true, false]) {
          final duration = Duration(milliseconds: pitch ? 4000 : 3200);
          final clip = TimelineClip(
            id: 'audio',
            trackId: 'audio',
            type: TimelineTrackType.audio,
            label: 'Source',
            startTime: Duration.zero,
            endTime: duration,
            sourceDuration: const Duration(seconds: 4),
            audioMix: AudioMixSettings(
              pitchSemitones: pitch ? 2 : 0,
              timeStretch: pitch ? 1 : 1.25,
              preservePitch: false,
            ),
          );
          final track = TimelineTrack(
            id: 'audio',
            name: 'Audio',
            type: TimelineTrackType.audio,
            clips: [clip],
          );
          final timeline = EditorTimeline(tracks: [track]);
          final output = '${directory.path}/$rate-$pitch.wav';
          final arguments = TimelineExportService.buildPreviewAudioMixArguments(
            timeline: timeline,
            inputs: [
              TimelineRenderInput(
                index: 0,
                trackIndex: 0,
                track: track,
                clip: clip,
                asset: null,
                sourcePath: source,
                hasAudio: true,
                audioChannels: 1,
              ),
            ],
            timelineDuration: duration,
            outputPath: output,
          );
          arguments[arguments.indexOf('-c:a') + 1] = 'pcm_s16le';
          await _ffmpeg(arguments);
          final decoded = await _ffmpeg([
            '-i',
            output,
            '-f',
            's16le',
            '-ac',
            '1',
            '-',
          ], binary: true);
          final bytes = Uint8List.fromList(decoded.stdout as List<int>);
          final data = ByteData.sublistView(bytes);
          final samples = bytes.length ~/ 2;
          final expected = (duration.inMicroseconds / 1000000 * 48000).round();
          expect(samples, closeTo(expected, 100));
          // Padding can hide rate errors in output duration. Speech must remain
          // audible near the requested end instead of becoming padded silence.
          var peak = 0;
          for (
            var sample = (samples * 0.94).floor();
            sample < (samples * 0.97).floor();
            sample++
          ) {
            final amplitude = data.getInt16(sample * 2, Endian.little).abs();
            if (amplitude > peak) peak = amplitude;
          }
          expect(
            peak,
            greaterThan(1000),
            reason: 'rate=$rate pitch=$pitch ended early',
          );
        }
      }
    },
  );
}

Future<bool> _hasFfmpeg() async {
  try {
    if ((await Process.run('ffmpeg', ['-version'])).exitCode == 0) return true;
  } on ProcessException {
    // Native fixtures are optional on hosts without FFmpeg.
  }
  markTestSkipped('FFmpeg is unavailable.');
  return false;
}

Future<ProcessResult> _ffmpeg(
  List<String> arguments, {
  bool binary = false,
}) async {
  final result = await Process.run('ffmpeg', [
    '-hide_banner',
    '-v',
    'error',
    '-y',
    ...arguments,
  ], stdoutEncoding: binary ? null : systemEncoding);
  expect(result.exitCode, 0, reason: '${result.stderr}');
  return result;
}
