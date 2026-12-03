import 'package:caption_craft/features/editor/widgets/neutral_origin_slider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the track origin sits at the neutral value', (tester) async {
    late SliderThemeData contrast;
    late SliderThemeData exposure;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            contrast = neutralOriginSliderTheme(
              context,
              neutral: 1,
              minimum: 0.1,
              maximum: 3,
            );
            exposure = neutralOriginSliderTheme(
              context,
              neutral: 0,
              minimum: -4,
              maximum: 4,
            );
            return const SizedBox();
          },
        ),
      ),
    );
    expect(
      (contrast.trackShape! as NeutralOriginTrackShape).origin,
      closeTo(0.9 / 2.9, 1e-9),
    );
    expect((exposure.trackShape! as NeutralOriginTrackShape).origin, 0.5);
    expect(exposure.tickMarkShape, SliderTickMarkShape.noTickMark);
  });

  testWidgets('a slider paints with the neutral track at any value', (
    tester,
  ) async {
    for (final value in [-4.0, 0.0, 2.5]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => SliderTheme(
                data: neutralOriginSliderTheme(
                  context,
                  neutral: 0,
                  minimum: -4,
                  maximum: 4,
                ),
                child: Slider(value: value, min: -4, max: 4, onChanged: (_) {}),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    }
  });
}
