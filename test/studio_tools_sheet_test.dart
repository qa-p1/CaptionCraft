import 'package:caption_craft/features/editor/widgets/studio_tools_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const tools = [
    StudioTool(
      id: 'beats',
      section: 'Music',
      title: 'Detect beats',
      description: 'Beat markers and cut to the music',
      icon: Icons.graphic_eq_rounded,
    ),
    StudioTool(
      id: 'layout',
      section: 'Compose',
      title: 'Layouts',
      description: 'Split screen and picture in picture',
      icon: Icons.dashboard_rounded,
      hint: 'Select 2 to 4 clips',
    ),
  ];

  Future<String?> open(WidgetTester tester, {Size? size}) async {
    if (size != null) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  picked = await showModalBottomSheet<String>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => const StudioToolsSheet(tools: tools),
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
    return picked;
  }

  testWidgets('lists every tool grouped by section with its hint', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Studio tools'), findsOneWidget);
    expect(find.text('MUSIC'), findsOneWidget);
    expect(find.text('COMPOSE'), findsOneWidget);
    expect(find.text('Detect beats'), findsOneWidget);
    expect(find.text('Select 2 to 4 clips'), findsOneWidget);
  });

  testWidgets('tapping a tool returns its id', (tester) async {
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                picked = await showModalBottomSheet<String>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => const StudioToolsSheet(tools: tools),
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
    await tester.tap(find.byKey(const ValueKey('studio_tool_layout')));
    await tester.pumpAndSettle();
    expect(picked, 'layout');
  });

  testWidgets('search narrows the list and explains an empty result', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'beat');
    await tester.pumpAndSettle();
    expect(find.text('Detect beats'), findsOneWidget);
    expect(find.text('Layouts'), findsNothing);
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No tool matches "zzz"'), findsOneWidget);
  });

  testWidgets('fits a narrow phone without overflow', (tester) async {
    await open(tester, size: const Size(320, 640));
    expect(tester.takeException(), isNull);
  });
}
