import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/widgets/video_preview_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A 200x100 "photo": red left half, blue right half.
Widget _photo(double width, double height) => SizedBox(
  width: width,
  height: height,
  child: const Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: ColoredBox(key: ValueKey('red'), color: Colors.red),
      ),
      Expanded(
        child: ColoredBox(key: ValueKey('blue'), color: Colors.blue),
      ),
    ],
  ),
);

void main() {
  testWidgets('a cropped still is cropped in source space before it is '
      'contained, like export', (tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 120,
            height: 120,
            child: previewSourceCroppedStill(
              image: _photo,
              sourceSize: const Size(200, 100),
              // Keep the right half only: a 100x100 blue square.
              crop: const ClipCropSettings(left: 0.5),
              fitMode: ClipFitMode.contain,
              width: 120,
              height: 120,
            )!,
          ),
        ),
      ),
    );
    final box = tester.getRect(find.byType(SizedBox).first);
    final blue = tester.getRect(find.byKey(const ValueKey('blue')));
    // The blue square is contained in the 120x120 box: it fills it.
    expect(blue.left, closeTo(box.left, 0.5));
    expect(blue.width, closeTo(120, 0.5));
    expect(blue.height, closeTo(120, 0.5));
    // The red half is clipped away.
    final redFinder = find.byKey(const ValueKey('red'));
    final red = tester.getRect(redFinder);
    expect(red.right, lessThanOrEqualTo(box.left + 0.5));
  });

  test('falls back when the crop is identity or the source size unknown', () {
    expect(
      previewSourceCroppedStill(
        image: _photo,
        sourceSize: const Size(200, 100),
        crop: const ClipCropSettings(),
        fitMode: ClipFitMode.contain,
        width: 10,
        height: 10,
      ),
      isNull,
    );
    expect(
      previewSourceCroppedStill(
        image: _photo,
        sourceSize: null,
        crop: const ClipCropSettings(left: 0.2),
        fitMode: ClipFitMode.contain,
        width: 10,
        height: 10,
      ),
      isNull,
    );
  });
}
