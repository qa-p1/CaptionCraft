import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../../core/theme/app_theme.dart';
import 'resizable_editor_sheet.dart';

/// A finished voiceover take, recorded to a temporary file.
class VoiceoverTake {
  const VoiceoverTake({required this.filePath, required this.duration});

  final String filePath;
  final Duration duration;
}

/// The subset of a microphone recorder the voiceover sheet needs. Kept small
/// so widget tests can drive the sheet without platform channels.
abstract class VoiceoverRecorder {
  Future<bool> hasPermission();
  Future<String> start();
  Future<String?> stop();
  Future<void> cancel();
  Stream<double> levels();
  Future<void> dispose();
}

/// Records AAC (or WAV where AAC encoding is unavailable) with the `record`
/// plugin on every supported platform.
class PlatformVoiceoverRecorder implements VoiceoverRecorder {
  // Created on first use: opening the sheet must not touch the microphone
  // plugin until the person actually starts a take.
  AudioRecorder? _instance;
  AudioRecorder get _recorder => _instance ??= AudioRecorder();

  @override
  Future<bool> hasPermission() => _recorder.hasPermission();

  @override
  Future<String> start() async {
    final aac = await _recorder.isEncoderSupported(AudioEncoder.aacLc);
    final directory = await getTemporaryDirectory();
    final file = path.join(
      directory.path,
      'voiceover_${DateTime.now().millisecondsSinceEpoch}.${aac ? 'm4a' : 'wav'}',
    );
    await _recorder.start(
      RecordConfig(
        encoder: aac ? AudioEncoder.aacLc : AudioEncoder.wav,
        numChannels: 1,
        sampleRate: 48000,
        bitRate: 160000,
        noiseSuppress: true,
        echoCancel: true,
      ),
      path: file,
    );
    return file;
  }

  @override
  Future<String?> stop() => _recorder.stop();

  @override
  Future<void> cancel() => _recorder.cancel();

  /// Microphone level in 0..1, mapped from dBFS (-50 dB and below is silent).
  @override
  Stream<double> levels() => _recorder
      .onAmplitudeChanged(const Duration(milliseconds: 60))
      .map((amplitude) => ((amplitude.current + 50) / 50).clamp(0.0, 1.0));

  @override
  Future<void> dispose() async => _instance?.dispose();
}

enum _VoiceoverPhase { idle, countdown, recording, finishing }

/// Narrate over the cut: counts in, records from the playhead and returns
/// the take. The editor places it on a new audio track where recording
/// started.
class VoiceoverSheet extends StatefulWidget {
  const VoiceoverSheet({
    super.key,
    required this.startLabel,
    this.recorder,
    this.onRecordingStarted,
    this.onRecordingStopped,
    this.countdownSeconds = 3,
  });

  /// Timecode of the playhead, shown so the person knows where the take
  /// will land.
  final String startLabel;
  final VoiceoverRecorder? recorder;

  /// Called the moment audio capture begins, with whether the person asked
  /// to watch the video while narrating.
  final ValueChanged<bool>? onRecordingStarted;
  final VoidCallback? onRecordingStopped;
  final int countdownSeconds;

  @override
  State<VoiceoverSheet> createState() => _VoiceoverSheetState();
}

class _VoiceoverSheetState extends State<VoiceoverSheet> {
  late final VoiceoverRecorder _recorder =
      widget.recorder ?? PlatformVoiceoverRecorder();
  _VoiceoverPhase _phase = _VoiceoverPhase.idle;
  int _countdown = 0;
  Timer? _ticker;
  final Stopwatch _elapsed = Stopwatch();
  StreamSubscription<double>? _levelSubscription;
  final List<double> _levels = [];
  bool _playVideo = false;
  String? _error;
  bool _handedOff = false;

  @override
  void dispose() {
    _ticker?.cancel();
    _levelSubscription?.cancel();
    if (_phase == _VoiceoverPhase.recording && !_handedOff) {
      unawaited(_recorder.cancel());
      widget.onRecordingStopped?.call();
    }
    unawaited(_recorder.dispose());
    super.dispose();
  }

  Future<void> _begin() async {
    setState(() => _error = null);
    bool allowed;
    try {
      allowed = await _recorder.hasPermission();
    } catch (error) {
      allowed = false;
    }
    if (!mounted) return;
    if (!allowed) {
      setState(
        () => _error =
            'Microphone access is off. Allow it for CaptionCraft in system settings, then try again.',
      );
      return;
    }
    if (widget.countdownSeconds <= 0) {
      await _startCapture();
      return;
    }
    setState(() {
      _phase = _VoiceoverPhase.countdown;
      _countdown = widget.countdownSeconds;
    });
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      if (_countdown <= 1) {
        timer.cancel();
        unawaited(_startCapture());
      } else {
        setState(() => _countdown--);
      }
    });
  }

  Future<void> _startCapture() async {
    try {
      await _recorder.start();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _phase = _VoiceoverPhase.idle;
        _error = 'Could not start recording: $error';
      });
      return;
    }
    if (!mounted) return;
    _levels.clear();
    _levelSubscription = _recorder.levels().listen((level) {
      if (!mounted) return;
      setState(() {
        _levels.add(level);
        if (_levels.length > 160) _levels.removeAt(0);
      });
    });
    _elapsed
      ..reset()
      ..start();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (mounted) setState(() {});
    });
    setState(() => _phase = _VoiceoverPhase.recording);
    widget.onRecordingStarted?.call(_playVideo);
  }

  void _cancelCountdown() {
    _ticker?.cancel();
    setState(() => _phase = _VoiceoverPhase.idle);
  }

  Future<void> _finish() async {
    _ticker?.cancel();
    _elapsed.stop();
    await _levelSubscription?.cancel();
    _levelSubscription = null;
    setState(() => _phase = _VoiceoverPhase.finishing);
    widget.onRecordingStopped?.call();
    String? file;
    try {
      file = await _recorder.stop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _phase = _VoiceoverPhase.idle;
        _error = 'Recording failed: $error';
      });
      return;
    }
    _handedOff = true;
    if (!mounted) return;
    final duration = _elapsed.elapsed;
    if (file == null ||
        duration < const Duration(milliseconds: 400) ||
        !await File(file).exists()) {
      _handedOff = false;
      setState(() {
        _phase = _VoiceoverPhase.idle;
        _error = 'That take was too short. Hold on a little longer.';
      });
      return;
    }
    if (!mounted) return;
    Navigator.of(
      context,
    ).pop(VoiceoverTake(filePath: file, duration: duration));
  }

  Future<void> _discard() async {
    _ticker?.cancel();
    _elapsed.stop();
    await _levelSubscription?.cancel();
    _levelSubscription = null;
    widget.onRecordingStopped?.call();
    try {
      await _recorder.cancel();
    } catch (_) {
      // Nothing was kept, which is what discarding asks for.
    }
    if (!mounted) return;
    setState(() => _phase = _VoiceoverPhase.idle);
  }

  @override
  Widget build(BuildContext context) {
    final recording = _phase == _VoiceoverPhase.recording;
    return ResizableEditorSheet(
      title: 'Voiceover',
      subtitle: 'Records from the playhead at ${widget.startLabel}',
      icon: Icons.mic_rounded,
      initialHeightFactor: 0.5,
      minHeightFactor: 0.42,
      maxHeightFactor: 0.8,
      onClose: () => Navigator.of(context).maybePop(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          SizedBox(
            height: 64,
            child: CustomPaint(
              painter: _LevelPainter(
                levels: List.of(_levels),
                active: recording,
              ),
              size: Size.infinite,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            switch (_phase) {
              _VoiceoverPhase.countdown => 'Starting in $_countdown',
              _VoiceoverPhase.recording => _clock(_elapsed.elapsed),
              _VoiceoverPhase.finishing => 'Saving take…',
              _VoiceoverPhase.idle => 'Ready',
            },
            key: const ValueKey('voiceover_status'),
            style: TextStyle(
              color: recording ? kError : kTextPrimary,
              fontFamily: recording ? kMonoFontFamily : kFontFamily,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (recording) ...[
                IconButton.outlined(
                  key: const ValueKey('voiceover_discard'),
                  tooltip: 'Discard take',
                  onPressed: _discard,
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
                const SizedBox(width: 22),
              ],
              _RecordButton(
                phase: _phase,
                onPressed: switch (_phase) {
                  _VoiceoverPhase.idle => _begin,
                  _VoiceoverPhase.countdown => _cancelCountdown,
                  _VoiceoverPhase.recording => _finish,
                  _VoiceoverPhase.finishing => null,
                },
              ),
              if (recording) const SizedBox(width: 70),
            ],
          ),
          const SizedBox(height: 10),
          Text(switch (_phase) {
            _VoiceoverPhase.idle => 'Tap to record',
            _VoiceoverPhase.countdown => 'Tap to cancel',
            _VoiceoverPhase.recording => 'Tap to stop and add to timeline',
            _VoiceoverPhase.finishing => '',
          }, style: const TextStyle(color: kTextSecondary, fontSize: 13)),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(
              _error!,
              key: const ValueKey('voiceover_error'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: kError, fontSize: 13),
            ),
          ],
          const SizedBox(height: 12),
          SwitchListTile.adaptive(
            key: const ValueKey('voiceover_play_video'),
            contentPadding: EdgeInsets.zero,
            value: _playVideo,
            onChanged: _phase == _VoiceoverPhase.idle
                ? (value) => setState(() => _playVideo = value)
                : null,
            title: const Text(
              'Play video while recording',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Use headphones so the original sound stays out of the mic.',
              style: TextStyle(color: kTextSecondary, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }

  static String _clock(Duration value) {
    final minutes = value.inMinutes.toString().padLeft(2, '0');
    final seconds = (value.inSeconds % 60).toString().padLeft(2, '0');
    final tenths = (value.inMilliseconds % 1000) ~/ 100;
    return '$minutes:$seconds.$tenths';
  }
}

class _RecordButton extends StatelessWidget {
  const _RecordButton({required this.phase, required this.onPressed});

  final _VoiceoverPhase phase;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final recording = phase == _VoiceoverPhase.recording;
    return Semantics(
      button: true,
      label: recording ? 'Stop recording' : 'Record voiceover',
      child: InkResponse(
        key: const ValueKey('voiceover_record'),
        onTap: onPressed,
        radius: 44,
        child: Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: kTextPrimary, width: 3),
          ),
          alignment: Alignment.center,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: recording ? 28 : 58,
            height: recording ? 28 : 58,
            decoration: BoxDecoration(
              color: kError,
              borderRadius: BorderRadius.circular(recording ? 6 : 29),
            ),
            child: phase == _VoiceoverPhase.countdown
                ? const Icon(Icons.close_rounded, color: Colors.white)
                : null,
          ),
        ),
      ),
    );
  }
}

class _LevelPainter extends CustomPainter {
  _LevelPainter({required this.levels, required this.active});

  final List<double> levels;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    final baseline = Paint()
      ..color = kBorder
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, mid), Offset(size.width, mid), baseline);
    if (levels.isEmpty) return;
    const step = 4.0;
    final bar = Paint()
      ..color = active ? kAccent : kTextSecondary
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    final visible = math.min(levels.length, (size.width / step).floor());
    for (var i = 0; i < visible; i++) {
      final level = levels[levels.length - visible + i];
      final x = size.width - (visible - i) * step;
      final h = math.max(1.5, level * (size.height / 2 - 2));
      canvas.drawLine(Offset(x, mid - h), Offset(x, mid + h), bar);
    }
  }

  @override
  bool shouldRepaint(covariant _LevelPainter oldDelegate) => true;
}
