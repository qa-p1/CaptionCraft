import 'package:caption_craft/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('application entry point renders the recovery route', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: CaptionCraftApp(
          launchMode: CaptionCraftLaunchMode.startupFailure,
        ),
      ),
    );
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.title, 'CaptionCraft');
    expect(app.theme!.brightness, Brightness.dark);
    expect(find.text('Account services are unavailable'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
