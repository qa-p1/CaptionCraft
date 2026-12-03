import 'dart:async';
import 'dart:io';

import 'package:caption_craft/core/theme/app_theme.dart';
import 'package:caption_craft/features/editor/widgets/voiceover_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeRecorder implements VoiceoverRecorder {
  _FakeRecorder({this.permitted = true, required this.file});

  final bool permitted;
  final File file;
  final levelsController = StreamController<double>.broadcast();
  bool started = false;
  bool cancelled = false;
  bool disposed = false;

  @override
  Future<bool> hasPermission() async => permitted;

  @override
  Future<String> start() async {
    started = true;
    return file.path;
  }

  @override
  Future<String?> stop() async {
    await file.writeAsBytes([1, 2, 3]);
    return file.path;
  }

  @override
  Future<void> cancel() async => cancelled = true;

  @override
  Stream<double> levels() => levelsController.stream;

  @override
  Future<void> dispose() async {
    disposed = true;
    await levelsController.close();
  }
}

class _Result {
  VoiceoverTake? take;
}

Future<_Result> _open(
  WidgetTester tester,
  VoiceoverRecorder recorder, {
  List<bool>? started,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(430, 1600);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final result = _Result();
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                result.take = await showModalBottomSheet<VoiceoverTake>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => VoiceoverSheet(
                    startLabel: '00:04',
                    recorder: recorder,
                    countdownSeconds: 0,
                    onRecordingStarted: (play) => started?.add(play),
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
  return result;
}

Future<void> _settle(WidgetTester tester, [int ms = 50]) async {
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump();
  await tester.pump();
}

/// The sheet finishes a take with real file IO, which only completes while
/// the test yields to the real event loop.
Future<void> _settleUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 40 && !done(); i++) {
    await _settle(tester, 25);
  }
}

void main() {
  late Directory directory;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('voiceover_test_');
  });
  tearDown(() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  testWidgets('a recorded take is returned with its duration', (tester) async {
    final recorder = _FakeRecorder(file: File('${directory.path}/take.m4a'));
    final started = <bool>[];
    final result = await _open(tester, recorder, started: started);
    expect(find.text('Records from the playhead at 00:04'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('voiceover_play_video')));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('voiceover_record')));
    await _settle(tester);
    expect(recorder.started, isTrue);
    expect(started, [true]);
    expect(find.text('Tap to stop and add to timeline'), findsOneWidget);

    // Takes shorter than 0.4s are rejected as accidental taps.
    await _settle(tester, 500);
    await tester.tap(find.byKey(const ValueKey('voiceover_record')));
    await _settleUntil(tester, () => result.take != null);
    await tester.pumpAndSettle();

    expect(find.byType(VoiceoverSheet), findsNothing);
    expect(result.take?.filePath, '${directory.path}/take.m4a');
    expect(
      result.take!.duration,
      greaterThanOrEqualTo(const Duration(milliseconds: 400)),
    );
  });

  testWidgets('an accidental tap is not kept as a take', (tester) async {
    final recorder = _FakeRecorder(file: File('${directory.path}/tap.m4a'));
    final result = await _open(tester, recorder);
    await tester.tap(find.byKey(const ValueKey('voiceover_record')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('voiceover_record')));
    await _settleUntil(
      tester,
      () => find.textContaining('too short').evaluate().isNotEmpty,
    );
    expect(find.byType(VoiceoverSheet), findsOneWidget);
    expect(find.textContaining('too short'), findsOneWidget);
    expect(result.take, isNull);
  });

  testWidgets('denied microphone access explains how to fix it', (
    tester,
  ) async {
    final recorder = _FakeRecorder(
      permitted: false,
      file: File('${directory.path}/never.m4a'),
    );
    await _open(tester, recorder);
    await tester.tap(find.byKey(const ValueKey('voiceover_record')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('voiceover_error')), findsOneWidget);
    expect(find.textContaining('Microphone access is off'), findsOneWidget);
    expect(recorder.started, isFalse);
  });

  testWidgets('discarding mid-take cancels the recording', (tester) async {
    final recorder = _FakeRecorder(file: File('${directory.path}/x.m4a'));
    await _open(tester, recorder);
    await tester.tap(find.byKey(const ValueKey('voiceover_record')));
    await _settle(tester);
    expect(recorder.started, isTrue);
    await tester.tap(find.byKey(const ValueKey('voiceover_discard')));
    await _settle(tester);
    expect(recorder.cancelled, isTrue);
    expect(find.text('Tap to record'), findsOneWidget);
  });
}
