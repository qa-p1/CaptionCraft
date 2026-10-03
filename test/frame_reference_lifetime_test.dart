import 'dart:io';
import 'dart:ui' as ui;

import 'package:caption_craft/features/editor/widgets/advanced_color_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'frame survives dialog load and is removed after color sampling',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'cc_frame_lifetime_',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final file = File('${directory.path}/frame.png');
      await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(const Color(0xFFCC5500), BlendMode.src);
        final picture = recorder.endRecording();
        final image = await picture.toImage(16, 9);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await file.writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
        picture.dispose();
      });
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (value) {
              context = value;
              return const Scaffold();
            },
          ),
        ),
      );
      late Future<Color?> result;
      await tester.runAsync(() async {
        result = pickFrameReferenceColor(
          context: context,
          sourcePath: 'fixture.mp4',
          sourcePosition: Duration.zero,
          title: 'Pick a color',
          instruction: 'Select a pixel',
          actionLabel: 'Use color',
          frameExtractor: (_, _) async => file.path,
        );
        await Future<void>.delayed(const Duration(milliseconds: 10));
      });
      expect(file.existsSync(), isTrue);
      await tester.pump();
      for (
        var attempt = 0;
        attempt < 20 && find.byType(RawImage).evaluate().isEmpty;
        attempt++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }
      expect(
        find.text('Could not load this frame. Close and try again.'),
        findsNothing,
      );
      expect(find.byType(RawImage), findsOneWidget);
      expect(file.existsSync(), isTrue);
      await tester.tap(find.byType(RawImage));
      await tester.pump();
      await tester.tap(find.text('Use color'));
      final sampled = await tester.runAsync(() => result);
      expect(sampled, const Color(0xFFCC5500));
      expect(file.existsSync(), isFalse);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('missing extracted frame displays a load error', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (value) {
            context = value;
            return const Scaffold();
          },
        ),
      ),
    );
    late Future<Color?> result;
    await tester.runAsync(() async {
      result = pickFrameReferenceColor(
        context: context,
        sourcePath: 'fixture.mp4',
        sourcePosition: Duration.zero,
        title: 'Pick a color',
        instruction: 'Select a pixel',
        actionLabel: 'Use color',
        frameExtractor: (_, _) async => '/missing/captioncraft-frame.png',
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
    });
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
    expect(
      find.text('Could not load this frame. Close and try again.'),
      findsOneWidget,
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tap(find.text('Cancel'));
    expect(await tester.runAsync(() => result), isNull);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
