import 'dart:async';
import 'dart:typed_data';

import 'package:caption_craft/core/theme/app_theme.dart';
import 'package:caption_craft/core/utils/audio_sync_service.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/widgets/sync_by_audio_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'audio_sync_service_test.dart' as signals;

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

TimelineClip clip(String id, String label, num start) => TimelineClip(
  id: id,
  trackId: '$id-track',
  type: TimelineTrackType.audio,
  label: label,
  startTime: s(start),
  endTime: s(start + 20),
  sourceDuration: s(20),
);

void main() {
  final scene = signals.scene(seconds: 30);
  final envelopes = <String, Float32List>{
    'a': signals.env(scene),
    // Hears everything 1.5 s later: must move 1.5 s earlier than A's start.
    'b': signals.env(signals.shifted(scene, 1.5, seconds: 25)),
    'c': signals.env(signals.scene(seconds: 25, seed: 41)),
  };
  final clips = [
    clip('a', 'Cam A', 2),
    clip('b', 'Cam B', 6),
    clip('c', 'Noise', 4),
  ];

  Future<_Harness> open(
    WidgetTester tester, {
    Future<Float32List> Function(TimelineClip clip)? load,
    String? Function(Map<String, Duration> starts, String referenceId)? onApply,
  }) async {
    final harness = _Harness();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 1400);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                harness
                    .outcome = await showModalBottomSheet<SyncByAudioOutcome>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => SyncByAudioSheet(
                    clips: clips,
                    trackNames: const {
                      'a-track': 'Video',
                      'b-track': 'Overlay 1',
                      'c-track': 'Audio 2',
                    },
                    initialReferenceId: 'a',
                    align: AudioSync.align,
                    loadEnvelope: load ?? (clip) async => envelopes[clip.id]!,
                    onApply:
                        onApply ??
                        (starts, referenceId) {
                          harness.starts = starts;
                          harness.referenceId = referenceId;
                          return null;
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
    return harness;
  }

  test('background alignment matches the direct result', () async {
    final direct = AudioSync.align(envelopes['a']!, envelopes['b']!);
    final background = await alignInBackground(
      envelopes['a']!,
      envelopes['b']!,
    );
    expect(background.offset, direct.offset);
    expect(background.confidence, direct.confidence);
  });

  FilledButton syncButton(WidgetTester tester) =>
      tester.widget<FilledButton>(find.byKey(const ValueKey('sync_apply')));

  testWidgets('shows each offset and confidence, and skips weak matches', (
    tester,
  ) async {
    final harness = await open(tester);
    expect(find.text('Reference'), findsOneWidget);
    // B moves from 6 s to 0.5 s.
    expect(find.text('−5,500 ms'), findsOneWidget);
    expect(find.byKey(const ValueKey('sync_low_c')), findsOneWidget);
    expect(find.text('Sync 1 clip'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sync_apply')));
    await tester.pumpAndSettle();
    expect(harness.referenceId, 'a');
    expect(harness.starts!.keys, ['b']);
    expect(harness.starts!['b']!.inMilliseconds, closeTo(500, 5));
    expect(harness.outcome?.syncedClips, 1);
  });

  testWidgets('choosing another reference recomputes the moves', (
    tester,
  ) async {
    final harness = await open(tester);
    await tester.tap(find.byKey(const ValueKey('sync_reference_b')));
    await tester.pumpAndSettle();
    // A now moves to line up with B: from 2 s to 7.5 s.
    expect(find.text('+5,500 ms'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sync_apply')));
    await tester.pumpAndSettle();
    expect(harness.referenceId, 'b');
    expect(harness.starts!['a']!.inMilliseconds, closeTo(7500, 5));
  });

  testWidgets('sync stays disabled when nothing matches confidently', (
    tester,
  ) async {
    await open(
      tester,
      load: (clip) async => clip.id == 'b'
          ? signals.env(signals.scene(seconds: 25, seed: 77))
          : envelopes[clip.id]!,
    );
    expect(syncButton(tester).onPressed, isNull);
    expect(find.textContaining('No confident match'), findsOneWidget);
  });

  testWidgets('a clip that cannot be read shows its reason', (tester) async {
    await open(
      tester,
      load: (clip) async {
        if (clip.id == 'c') {
          throw const AudioSyncException('This clip has no audio to sync.');
        }
        return envelopes[clip.id]!;
      },
    );
    expect(find.text('This clip has no audio to sync.'), findsOneWidget);
    expect(find.text('Sync 1 clip'), findsOneWidget);
  });

  testWidgets('an apply error stays on screen', (tester) async {
    await open(
      tester,
      onApply: (_, _) => 'Syncing would overlap "Door" on "Audio 2".',
    );
    await tester.tap(find.byKey(const ValueKey('sync_apply')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sync_error')), findsOneWidget);
    expect(find.byType(SyncByAudioSheet), findsOneWidget);
  });

  testWidgets('fits a narrow phone without overflow', (tester) async {
    await open(tester);
    tester.view.physicalSize = const Size(320, 900);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Sync 1 clip'), findsOneWidget);
  });

  testWidgets('shows progress while listening', (tester) async {
    final gate = Completer<Float32List>();
    tester.view.devicePixelRatio = 1;
    // Narrow: the "Listening…" status must fit beside a long clip name.
    tester.view.physicalSize = const Size(320, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: SyncByAudioSheet(
            clips: [
              clip('a', 'A very long camera clip name for a phone', 2),
              clip('b', 'Cam B', 6),
            ],
            trackNames: const {},
            initialReferenceId: 'a',
            align: AudioSync.align,
            loadEnvelope: (_) => gate.future,
            onApply: (_, _) => null,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('Listening'), findsWidgets);
    expect(syncButton(tester).onPressed, isNull);
    gate.complete(envelopes['a']!);
    await tester.pumpAndSettle();
  });
}

class _Harness {
  SyncByAudioOutcome? outcome;
  Map<String, Duration>? starts;
  String? referenceId;
}
