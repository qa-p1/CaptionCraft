import 'dart:async';
import 'dart:io';

import 'package:caption_craft/core/utils/ffmpeg_operation.dart';
import 'package:caption_craft/core/utils/timeline_export_service.dart';
import 'package:caption_craft/features/editor/models/export_settings.dart';
import 'package:caption_craft/features/editor/models/subtitle_style_model.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/shared/models/project_model.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('cancelling one workflow only cancels the sessions it owns', () async {
    final cancelledIds = <int>[];
    final selected = FFmpegOperation(
      cancelSession: (id) async => cancelledIds.add(id),
    );
    final unrelated = FFmpegOperation(
      cancelSession: (id) async => cancelledIds.add(id),
    );
    selected.registerSessionForTesting(41);
    selected.registerSessionForTesting(42);
    unrelated.registerSessionForTesting(43);
    await selected.cancel();
    expect(cancelledIds, [41, 42]);
    expect(selected.isCancelled, isTrue);
    expect(unrelated.isCancelled, isFalse);
    expect(selected.checkCancelled, throwsA(isA<FFmpegOperationCancelled>()));
    expect(
      await selected
          .execute(['-version'])
          .then<Object>((_) => 'started', onError: (Object error) => error),
      isA<FFmpegOperationCancelled>(),
    );
  });

  test(
    'Stop during local export preparation prevents a late renderer',
    () async {
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      final enteredPreparation = Completer<void>();
      final releasePreparation = Completer<String>();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(pathChannel, (_) {
        if (!enteredPreparation.isCompleted) enteredPreparation.complete();
        return releasePreparation.future;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(pathChannel, null));
      final directory = await Directory.systemTemp.createTemp('export_cancel_');
      addTearDown(() => directory.delete(recursive: true));
      final clip = TimelineClip(
        id: 'clip',
        trackId: 'base',
        type: TimelineTrackType.video,
        label: 'Local',
        startTime: Duration.zero,
        endTime: const Duration(seconds: 1),
      );
      final timeline = EditorTimeline(
        tracks: [
          TimelineTrack(
            id: 'base',
            name: 'Base',
            type: TimelineTrackType.video,
            clips: [clip],
          ),
        ],
      );
      final stages = <String>[];
      final result = TimelineExportService.export(
        project: Project(
          id: 'project',
          name: 'Project',
          videoPath: '${directory.path}/source.mp4',
          durationMs: 1000,
        ),
        timeline: timeline,
        subtitleEntries: const [],
        globalSubtitleStyle: const SubtitleStyleModel(),
        settings: const ExportSettings(),
        outputPath: '${directory.path}/output.mp4',
        onStage: stages.add,
      );
      final expectation = expectLater(
        result,
        throwsA(isA<FFmpegOperationCancelled>()),
      );
      await enteredPreparation.future;
      await TimelineExportService.cancelActiveExport();
      releasePreparation.complete(directory.path);
      await expectation;
      expect(stages, ['Checking media']);
      expect(directory.listSync(), isEmpty);
    },
  );
}
