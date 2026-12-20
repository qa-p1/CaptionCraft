import 'package:caption_craft/core/theme/app_theme.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:caption_craft/features/editor/widgets/desktop_inspector_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _inspector({
  required TimelineTrackSection section,
  ClipBlendMode mode = ClipBlendMode.normal,
  ValueChanged<ClipBlendMode>? onChanged,
}) {
  final clip = TimelineClip(
    id: 'clip',
    trackId: 'track',
    type: TimelineTrackType.image,
    label: 'Layer',
    startTime: Duration.zero,
    endTime: const Duration(seconds: 3),
    blendMode: mode,
  );
  return MaterialApp(
    theme: AppTheme.darkTheme,
    home: Scaffold(
      body: SizedBox(
        width: 340,
        height: 900,
        child: DesktopInspectorPanel(
          clip: clip,
          track: TimelineTrack(
            id: 'track',
            name: 'Layer',
            type: TimelineTrackType.image,
            section: section,
            clips: [clip],
          ),
          playheadPosition: Duration.zero,
          canEdit: true,
          canAdjustAudio: false,
          canOpenEffects: false,
          canAnimate: false,
          canOpenTiming: false,
          canEditCaptions: false,
          onTransformChanged: (_, _) {},
          onBlendModeChanged: onChanged,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('overlay layers pick a blend mode in the inspector', (
    tester,
  ) async {
    ClipBlendMode? picked;
    await tester.pumpWidget(
      _inspector(
        section: TimelineTrackSection.overlay,
        onChanged: (mode) => picked = mode,
      ),
    );
    await tester.pumpAndSettle();
    final dropdown = find.byKey(const ValueKey('inspector_blend_mode'));
    expect(dropdown, findsOneWidget);
    await tester.ensureVisible(dropdown);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Screen').last);
    await tester.pumpAndSettle();
    expect(picked, ClipBlendMode.screen);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the base layer has no blend mode control', (tester) async {
    await tester.pumpWidget(
      _inspector(section: TimelineTrackSection.baseVideo, onChanged: (_) {}),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inspector_blend_mode')), findsNothing);
  });
}
