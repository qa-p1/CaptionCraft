import 'package:caption_craft/core/theme/app_theme.dart';
import 'package:caption_craft/core/utils/audio_export_encoders.dart';
import 'package:caption_craft/features/editor/models/export_settings.dart';
import 'package:caption_craft/features/editor/widgets/export_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget dialog) => MaterialApp(
  theme: AppTheme.darkTheme,
  home: Scaffold(body: dialog),
);

void main() {
  testWidgets('audio output offers only the formats that work', (tester) async {
    ExportSettings? submitted;
    await tester.pumpWidget(
      _host(
        ExportDialog(
          onExport: (settings) => submitted = settings,
          audioEncoders: AudioExportEncoders(
            runner: (arguments) async => !arguments.contains('libmp3lame'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('export_kind_audio')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('export_audio_audioAac')), findsOneWidget);
    expect(find.byKey(const ValueKey('export_audio_audioWav')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('export_audio_audioFlac')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('export_audio_audioMp3')), findsNothing);
    // Picture options do not apply to an audio master.
    expect(find.byKey(const ValueKey('export_captions_toggle')), findsNothing);
    expect(find.text('RESOLUTION'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('export_audio_audioFlac')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('export_start')));
    await tester.pump();

    expect(submitted?.format, ExportFormat.audioFlac);
    expect(find.text('Starting…'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('MP3 appears when its encoder works and exports as MP3', (
    tester,
  ) async {
    ExportSettings? submitted;
    await tester.pumpWidget(
      _host(
        ExportDialog(
          onExport: (settings) => submitted = settings,
          audioEncoders: AudioExportEncoders(runner: (_) async => true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('export_kind_audio')));
    await tester.pumpAndSettle();
    expect(find.text('Export audio'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('export_audio_audioMp3')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('export_start')));
    await tester.pump();
    expect(submitted?.format, ExportFormat.audioMp3);
    expect(submitted?.isAudioOnly, isTrue);
  });

  testWidgets('no working audio encoder explains why nothing is offered', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        ExportDialog(
          onExport: (_) {},
          audioEncoders: AudioExportEncoders(runner: (_) async => false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('export_kind_audio')));
    await tester.pumpAndSettle();
    expect(find.textContaining('No audio encoder'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.byKey(const ValueKey('export_start')),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('switching back to video restores the video defaults', (
    tester,
  ) async {
    ExportSettings? submitted;
    await tester.pumpWidget(
      _host(
        ExportDialog(
          onExport: (settings) => submitted = settings,
          audioEncoders: AudioExportEncoders(runner: (_) async => true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('export_kind_audio')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('export_kind_video')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('export_captions_toggle')),
      findsOneWidget,
    );
    await tester.tap(find.text('Export video'));
    await tester.pump();
    expect(submitted?.format, ExportFormat.mp4H264);
  });
}
