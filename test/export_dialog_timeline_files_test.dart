import 'package:caption_craft/core/theme/app_theme.dart';
import 'package:caption_craft/core/utils/audio_export_encoders.dart';
import 'package:caption_craft/core/utils/timeline_interchange_export.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/widgets/export_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

EditorTimeline _timeline({List<TimelineMarker> markers = const []}) {
  final asset = EditorAssetReference(
    id: 'a',
    type: EditorAssetType.video,
    label: 'a.mp4',
    sourcePath: '/media/a.mp4',
    metadata: const {'durationMs': 60000, 'frameRate': 25, 'height': 720},
  );
  return EditorTimeline(
    assets: [asset],
    markers: markers,
    tracks: [
      TimelineTrack(
        id: 'base',
        name: 'Base',
        type: TimelineTrackType.video,
        section: TimelineTrackSection.baseVideo,
        clips: [
          TimelineClip(
            id: 'clip',
            trackId: 'base',
            type: TimelineTrackType.video,
            label: 'Clip',
            assetId: 'a',
            startTime: Duration.zero,
            endTime: const Duration(seconds: 60),
          ),
        ],
      ),
    ],
  );
}

class _Saved {
  String? fileName;
  String? extension;
  String? contents;
}

Future<_Saved> _pump(
  WidgetTester tester, {
  required EditorTimeline timeline,
  String? Function()? result,
}) async {
  final saved = _Saved();
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme,
      home: Scaffold(
        body: ExportDialog(
          onExport: (_) => fail('A file export must not start a render.'),
          audioEncoders: AudioExportEncoders(runner: (_) async => true),
          timeline: timeline,
          projectName: 'My Film',
          timelineFileSaver:
              ({
                required String fileName,
                required String extension,
                required String contents,
              }) async {
                saved
                  ..fileName = fileName
                  ..extension = extension
                  ..contents = contents;
                return result == null
                    ? '/exports/$fileName.$extension'
                    : result();
              },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('export_kind_timelineFile')));
  await tester.pumpAndSettle();
  return saved;
}

void main() {
  testWidgets('saves Final Cut / Resolve XML through the save flow', (
    tester,
  ) async {
    final timeline = _timeline();
    final saved = await _pump(tester, timeline: timeline);
    expect(find.text('Final Cut / Resolve XML'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('export_start')));
    await tester.pumpAndSettle();
    expect(saved.extension, 'fcpxml');
    expect(saved.fileName, 'My Film');
    expect(
      saved.contents,
      TimelineInterchangeExport.buildFcpxml(
        timeline,
        projectName: 'My Film',
        format: TimelineInterchangeExport.formatFor(timeline),
      ),
    );
    expect(find.textContaining('/exports/My Film.fcpxml'), findsOneWidget);
  });

  testWidgets('saves a CMX3600 EDL', (tester) async {
    final saved = await _pump(tester, timeline: _timeline());
    await tester.tap(find.byKey(const ValueKey('export_file_edl')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('export_start')));
    await tester.pumpAndSettle();
    expect(saved.extension, 'edl');
    expect(saved.contents, startsWith('TITLE: My Film\r\n'));
    expect(saved.contents, contains('FCM: NON-DROP FRAME'));
  });

  testWidgets('a failed save is reported in the dialog', (tester) async {
    await _pump(
      tester,
      timeline: _timeline(),
      result: () => throw const FormatException('disk is read-only'),
    );
    await tester.tap(find.byKey(const ValueKey('export_start')));
    await tester.pumpAndSettle();
    expect(find.textContaining('disk is read-only'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('YouTube chapters can be copied and explain problems', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final saved = await _pump(
      tester,
      timeline: _timeline(
        markers: [
          TimelineMarker(
            position: Duration.zero,
            label: 'Intro',
            type: TimelineMarkerType.chapter,
          ),
          TimelineMarker(
            position: const Duration(seconds: 30),
            label: 'Main',
            type: TimelineMarkerType.chapter,
          ),
        ],
      ),
    );
    await tester.tap(find.byKey(const ValueKey('export_file_youtubeChapters')));
    await tester.pumpAndSettle();
    expect(find.text('00:00 Intro\n00:30 Main'), findsOneWidget);
    expect(find.textContaining('at least 3'), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey('export_copy_chapters')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('export_copy_chapters')));
    await tester.pumpAndSettle();
    expect(copied, '00:00 Intro\n00:30 Main\n');
    await tester.tap(find.byKey(const ValueKey('export_start')));
    await tester.pumpAndSettle();
    expect(saved.extension, 'txt');
    expect(saved.fileName, 'My Film chapters');
    expect(saved.contents, '00:00 Intro\n00:30 Main\n');
  });

  testWidgets('without chapter markers there is nothing to copy or save', (
    tester,
  ) async {
    await _pump(tester, timeline: _timeline());
    await tester.tap(find.byKey(const ValueKey('export_file_youtubeChapters')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Add chapter markers'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.byKey(const ValueKey('export_start')),
    );
    expect(button.onPressed, isNull);
  });
}
