import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../models/timeline_models.dart';

/// Which framing guides the preview draws. Guides are a preview aid only:
/// nothing here reaches export.
@immutable
class FramingGuides {
  const FramingGuides({
    this.grid = false,
    this.gridDivisions = 3,
    this.safeAreas = false,
    this.centerCross = false,
    this.socialSafeZone = false,
  });

  /// The guides a timeline asks for: the composition grid and title/action
  /// safe areas live in its canvas settings, the centre cross and social
  /// safe zone in its workspace settings.
  factory FramingGuides.of(EditorTimeline timeline) {
    final canvas = timeline.canvasSettings;
    final workspace = timeline.workspaceSettings;
    return FramingGuides(
      grid: canvas.showGrid,
      gridDivisions: canvas.gridDivisions.clamp(2, 6),
      safeAreas: canvas.showSafeAreas,
      centerCross: workspace.showCenterCross,
      socialSafeZone: workspace.showSocialSafeZone,
    );
  }

  final bool grid;
  final int gridDivisions;

  /// Action safe (90%) and title safe (80%).
  final bool safeAreas;
  final bool centerCross;

  /// Where TikTok, Reels and Shorts put their own UI on a 9:16 frame.
  final bool socialSafeZone;

  bool get ruleOfThirds => grid && gridDivisions == 3;

  bool get any => grid || safeAreas || centerCross || socialSafeZone;

  /// Canvas-normalised areas the short-video apps cover with their UI: the
  /// top tabs, the caption/username/music band at the bottom, and the
  /// like/comment/share rail on the right. Conservative, approximate margins
  /// in the spirit of the platforms' published safe-zone templates.
  static const socialZones = [
    Rect.fromLTWH(0, 0, 1, 0.1),
    Rect.fromLTWH(0, 0.78, 1, 0.22),
    Rect.fromLTWH(0.84, 0.36, 0.16, 0.42),
  ];

  static const socialLabel = 'App UI (approximate)';

  /// The social zone is drawn on portrait canvases only (9:16 and close).
  static bool showsSocialZoneOn(Size size) =>
      size.height > 0 && size.width / size.height <= 0.7;

  @override
  bool operator ==(Object other) =>
      other is FramingGuides &&
      other.grid == grid &&
      other.gridDivisions == gridDivisions &&
      other.safeAreas == safeAreas &&
      other.centerCross == centerCross &&
      other.socialSafeZone == socialSafeZone;

  @override
  int get hashCode =>
      Object.hash(grid, gridDivisions, safeAreas, centerCross, socialSafeZone);
}

/// Draws [guides] over the canvas area it is given. Ignores pointers and
/// builds nothing when every guide is off.
class FramingGuidesOverlay extends StatelessWidget {
  const FramingGuidesOverlay({super.key, required this.guides});

  final FramingGuides guides;

  @override
  Widget build(BuildContext context) {
    if (!guides.any) return const SizedBox.shrink();
    return IgnorePointer(
      child: CustomPaint(
        key: const ValueKey('framing_guides_overlay'),
        painter: FramingGuidesPainter(guides),
        size: Size.infinite,
      ),
    );
  }
}

class FramingGuidesPainter extends CustomPainter {
  const FramingGuidesPainter(this.guides);

  final FramingGuides guides;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (guides.socialSafeZone && FramingGuides.showsSocialZoneOn(size)) {
      _paintSocialZone(canvas, size);
    }
    if (guides.grid) {
      final divisions = guides.gridDivisions.clamp(2, 6);
      final paint = Paint()
        ..color = Colors.white.withValues(alpha: 0.18)
        ..strokeWidth = 0.7;
      for (var index = 1; index < divisions; index++) {
        final x = size.width * index / divisions;
        final y = size.height * index / divisions;
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
        canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      }
    }
    if (guides.safeAreas) {
      final paint = Paint()
        ..color = Colors.white.withValues(alpha: 0.32)
        ..strokeWidth = 0.8
        ..style = PaintingStyle.stroke;
      for (final inset in const [0.05, 0.1]) {
        canvas.drawRect(
          Rect.fromLTWH(
            size.width * inset,
            size.height * inset,
            size.width * (1 - inset * 2),
            size.height * (1 - inset * 2),
          ),
          paint,
        );
      }
    }
    if (guides.centerCross) {
      final center = size.center(Offset.zero);
      const arm = 12.0;
      final paint = Paint()
        ..color = kAccent.withValues(alpha: 0.85)
        ..strokeWidth = 1.2;
      canvas.drawLine(
        center - const Offset(arm, 0),
        center + const Offset(arm, 0),
        paint,
      );
      canvas.drawLine(
        center - const Offset(0, arm),
        center + const Offset(0, arm),
        paint,
      );
    }
  }

  void _paintSocialZone(Canvas canvas, Size size) {
    final shade = Paint()..color = kError.withValues(alpha: 0.16);
    final edge = Paint()
      ..color = kError.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    final zones = [
      for (final zone in FramingGuides.socialZones)
        Rect.fromLTWH(
          zone.left * size.width,
          zone.top * size.height,
          zone.width * size.width,
          zone.height * size.height,
        ),
    ];
    for (final zone in zones) {
      canvas.drawRect(zone, shade);
    }
    for (final zone in zones) {
      canvas.drawRect(zone, edge);
    }
    // Miniatures (the guides sheet) skip the label.
    if (size.width < 80) return;
    final label = TextPainter(
      text: TextSpan(
        text: FramingGuides.socialLabel,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.78),
          fontSize: (size.width * 0.045).clamp(8.0, 12.0),
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: size.width * 0.9);
    final bottom = zones[1];
    label.paint(
      canvas,
      Offset(
        (size.width - label.width) / 2,
        bottom.top + (bottom.height - label.height) / 2,
      ),
    );
    label.dispose();
  }

  @override
  bool shouldRepaint(covariant FramingGuidesPainter oldDelegate) =>
      oldDelegate.guides != guides;
}
