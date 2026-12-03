import 'package:caption_craft/core/theme/app_theme.dart';
import 'package:caption_craft/core/utils/silence_detection_service.dart';
import 'package:caption_craft/features/editor/services/timeline_range_removal.dart';
import 'package:caption_craft/features/editor/widgets/remove_pauses_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('analyses on open, re-analyses per setting and returns spans', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 1400);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requested = <SilenceDetectionSettings>[];
    List<TimelineSpan>? returned;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                returned = await showModalBottomSheet<List<TimelineSpan>>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => RemovePausesSheet(
                    clipLabel: 'Interview',
                    detect: (settings) async {
                      requested.add(settings);
                      return settings.thresholdDb == -30
                          ? [
                              const TimelineSpan(
                                Duration(seconds: 1),
                                Duration(milliseconds: 1800),
                              ),
                              const TimelineSpan(
                                Duration(seconds: 4),
                                Duration(seconds: 5),
                              ),
                            ]
                          : const [];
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

    expect(requested, hasLength(1));
    expect(find.byKey(const ValueKey('pause_none')), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('pause_apply')))
          .onPressed,
      isNull,
    );

    await tester.tap(find.text('Tight'));
    await tester.pumpAndSettle();
    expect(requested, hasLength(2));
    expect(find.textContaining('saves'), findsOneWidget);
    expect(find.text('Remove 2 pauses'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pause_apply')));
    await tester.pumpAndSettle();
    expect(returned, hasLength(2));
  });
}
