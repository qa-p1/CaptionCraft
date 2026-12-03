part of '../editor_screen.dart';

/// Shared building blocks for editor sheets.
extension _EditorSheetWidgets on _EditorScreenState {
  Widget _buildEditorSheet({
    required String title,
    required String subtitle,
    required Widget child,
    bool resizable = false,
  }) {
    final normalizedTitle = title.toLowerCase();
    final icon = normalizedTitle.contains('color')
        ? Icons.palette_outlined
        : normalizedTitle.contains('blur')
        ? Icons.blur_on_rounded
        : normalizedTitle.contains('crop')
        ? Icons.crop_rounded
        : normalizedTitle.contains('tim') || normalizedTitle.contains('speed')
        ? Icons.av_timer_rounded
        : normalizedTitle.contains('canvas') ||
              normalizedTitle.contains('format')
        ? Icons.aspect_ratio_rounded
        : normalizedTitle.contains('caption') ||
              normalizedTitle.contains('subtitle')
        ? Icons.closed_caption_rounded
        : normalizedTitle.contains('filter')
        ? Icons.filter_vintage_outlined
        : normalizedTitle.contains('transform') ||
              normalizedTitle.contains('inspector')
        ? Icons.open_with_rounded
        : Icons.tune_rounded;
    if (resizable) {
      return ResizableEditorSheet(
        title: title,
        subtitle: subtitle,
        icon: icon,
        onClose: () => Navigator.pop(context),
        child: child,
      );
    }
    return FixedEditorSheet(
      title: title,
      subtitle: subtitle,
      icon: icon,
      heightFactor: 0.52,
      onClose: () => Navigator.pop(context),
      child: child,
    );
  }

  Widget _sheetSectionTitle(String label) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        label,
        style: const TextStyle(
          color: kTextPrimary,
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _sheetSliderHeader(
    String label,
    String value, {
    VoidCallback? onReset,
  }) {
    return Row(
      children: [
        Text(label, style: TextStyle(color: kTextPrimary, fontSize: 13)),
        const Spacer(),
        if (onReset != null)
          IconButton(
            tooltip: 'Reset $label',
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            color: kTextSecondary,
            onPressed: onReset,
            icon: const Icon(Icons.restart_alt_rounded),
          ),
        Text(
          value,
          style: const TextStyle(
            color: kTextSecondary,
            fontSize: 12.5,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _audioMeterValue(String label, String value) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 92),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(color: kTextSecondary, fontSize: 9),
          ),
          Text(
            value,
            style: const TextStyle(
              color: kTextPrimary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              fontFamily: 'Space Mono',
            ),
          ),
        ],
      ),
    );
  }

  Widget _sheetActionTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        decoration: BoxDecoration(
          color: active ? kAccent.withValues(alpha: 0.12) : kSurfaceElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: active ? kAccent : kBorder),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: active ? kAccent : kTextSecondary, size: 17),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: active ? kAccent : kTextPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sheetListAction({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: kSurfaceElevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: kBorder),
        ),
        child: Icon(icon, color: kTextSecondary, size: 19),
      ),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
  }

  String _filterPresetLabel(ClipFilterPreset preset) {
    return switch (preset) {
      ClipFilterPreset.original => 'Original',
      ClipFilterPreset.cinematic => 'Cinema',
      ClipFilterPreset.warm => 'Warm',
      ClipFilterPreset.cool => 'Cool',
      ClipFilterPreset.vivid => 'Vivid',
      ClipFilterPreset.muted => 'Muted',
      ClipFilterPreset.monochrome => 'Mono',
      ClipFilterPreset.vintage => 'Vintage',
    };
  }

  String _subtitleIssueLabel(SubtitleIssueType type) {
    return switch (type) {
      SubtitleIssueType.overlap => 'Overlap',
      SubtitleIssueType.tooFast => 'Too fast',
      SubtitleIssueType.tooLong => 'Too long',
      SubtitleIssueType.tooShort => 'Too short',
      SubtitleIssueType.tooManyLines => 'Too many lines',
      SubtitleIssueType.longLine => 'Long line',
      SubtitleIssueType.lowConfidence => 'Review',
      SubtitleIssueType.empty => 'Empty',
    };
  }
}
