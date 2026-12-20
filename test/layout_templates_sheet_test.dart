import 'package:caption_craft/core/theme/app_theme.dart';
import 'package:caption_craft/features/editor/services/layout_templates.dart';
import 'package:caption_craft/features/editor/widgets/layout_templates_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Call = ({LayoutTemplate template, LayoutGap gap, bool reverse});

Future<List<_Call>> _pump(
  WidgetTester tester, {
  List<String> labels = const ['Interview', 'B-roll'],
  double canvasAspect = 16 / 9,
  String? Function(LayoutTemplate, LayoutGap, bool)? onApply,
  ValueChanged<LayoutTemplate?>? onClosed,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(420, 900);
  addTearDown(() {
    tester.view.resetDevicePixelRatio();
    tester.view.resetPhysicalSize();
  });
  final calls = <_Call>[];
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                final result = await showModalBottomSheet<LayoutTemplate>(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) => LayoutTemplatesSheet(
                    clipLabels: labels,
                    canvasAspect: canvasAspect,
                    onApply: (template, gap, reverse) {
                      calls.add((
                        template: template,
                        gap: gap,
                        reverse: reverse,
                      ));
                      return onApply?.call(template, gap, reverse);
                    },
                  ),
                );
                onClosed?.call(result);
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
  return calls;
}

Future<void> _tap(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows a painted tile for every template and only enables the '
      'ones that fit the selection', (tester) async {
    await _pump(tester);
    for (final template in LayoutTemplates.all) {
      expect(
        find.byKey(ValueKey('layout_template_${template.kind.name}')),
        findsOneWidget,
      );
    }
    final threeColumns = tester.widget<LayoutTemplateTile>(
      find.byKey(const ValueKey('layout_template_threeColumns')),
    );
    expect(threeColumns.enabled, isFalse);
    final sideBySide = tester.widget<LayoutTemplateTile>(
      find.byKey(const ValueKey('layout_template_sideBySide')),
    );
    expect(sideBySide.enabled, isTrue);
    expect(sideBySide.selected, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('applies the chosen template, gap and order', (tester) async {
    LayoutTemplate? closedWith;
    final calls = await _pump(tester, onClosed: (value) => closedWith = value);
    await _tap(tester, 'layout_template_pipBottomRight');
    await _tap(tester, 'layout_gap_wide');
    await _tap(tester, 'layout_swap');
    await _tap(tester, 'layout_apply');

    expect(calls, hasLength(1));
    expect(calls.single.template, LayoutTemplates.pipBottomRight);
    expect(calls.single.gap, LayoutGap.wide);
    expect(calls.single.reverse, isTrue);
    expect(closedWith, LayoutTemplates.pipBottomRight);
  });

  testWidgets('the preview names the clip in each cell and swaps them', (
    tester,
  ) async {
    await _pump(tester);
    final preview = find.byKey(const ValueKey('layout_preview'));
    expect(
      find.descendant(of: preview, matching: find.text('Interview')),
      findsOneWidget,
    );
    final interviewBefore = tester.getCenter(
      find.descendant(of: preview, matching: find.text('Interview')),
    );
    await _tap(tester, 'layout_swap');
    final interviewAfter = tester.getCenter(
      find.descendant(of: preview, matching: find.text('Interview')),
    );
    expect(interviewAfter.dx, greaterThan(interviewBefore.dx));
  });

  testWidgets('a refused layout keeps the sheet open with the reason', (
    tester,
  ) async {
    await _pump(tester, onApply: (_, _, _) => 'A selected clip is locked.');
    await _tap(tester, 'layout_apply');
    expect(find.byType(LayoutTemplatesSheet), findsOneWidget);
    expect(find.text('A selected clip is locked.'), findsOneWidget);
  });

  testWidgets('with no template for the selection, Apply is off and the sheet '
      'says how many clips layouts take', (tester) async {
    final calls = await _pump(
      tester,
      labels: const ['a', 'b', 'c', 'd', 'e'],
      canvasAspect: 9 / 16,
    );
    final apply = tester.widget<FilledButton>(
      find.byKey(const ValueKey('layout_apply')),
    );
    expect(apply.onPressed, isNull);
    expect(find.textContaining('2, 3 or 4'), findsOneWidget);
    expect(calls, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
