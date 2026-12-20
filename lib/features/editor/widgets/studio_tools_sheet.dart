import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import 'resizable_editor_sheet.dart';

/// One entry in the Studio tools hub.
class StudioTool {
  const StudioTool({
    required this.id,
    required this.section,
    required this.title,
    required this.description,
    required this.icon,
    this.hint,
    this.color = kAccent,
  });

  /// Returned from the sheet when the tool is picked.
  final String id;

  /// Group heading, such as "Music" or "Compose".
  final String section;
  final String title;
  final String description;
  final IconData icon;

  /// What the tool needs right now, such as "Select a music clip". Shown
  /// under the description; the tool itself explains anything else.
  final String? hint;
  final Color color;

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return '$section $title $description'.toLowerCase().contains(q);
  }
}

/// Every pro editing tool in one searchable place. Pops with the picked
/// tool's [StudioTool.id]; the editor then opens that tool.
class StudioToolsSheet extends StatefulWidget {
  const StudioToolsSheet({super.key, required this.tools});

  final List<StudioTool> tools;

  @override
  State<StudioToolsSheet> createState() => _StudioToolsSheetState();
}

class _StudioToolsSheetState extends State<StudioToolsSheet> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visible = widget.tools.where((t) => t.matches(_query)).toList();
    final sections = <String, List<StudioTool>>{};
    for (final tool in visible) {
      sections.putIfAbsent(tool.section, () => []).add(tool);
    }
    return ResizableEditorSheet(
      title: 'Studio tools',
      subtitle: 'Pro editing tools, one tap away',
      icon: Icons.auto_awesome_motion_rounded,
      initialHeightFactor: 0.72,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _search,
            onChanged: (value) => setState(() => _query = value),
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'Search tools',
              prefixIcon: Icon(Icons.search_rounded, size: 20),
            ),
          ),
          const SizedBox(height: 14),
          if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'No tool matches "${_query.trim()}"',
                textAlign: TextAlign.center,
                style: const TextStyle(color: kTextSecondary),
              ),
            ),
          for (final entry in sections.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
              child: Text(
                entry.key.toUpperCase(),
                style: const TextStyle(
                  color: kTextTertiary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                ),
              ),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 640
                    ? 3
                    : constraints.maxWidth >= 420
                    ? 2
                    : 1;
                const gap = 10.0;
                final width =
                    (constraints.maxWidth - gap * (columns - 1)) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final tool in entry.value)
                      SizedBox(
                        width: width,
                        child: _StudioToolTile(tool: tool),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

class _StudioToolTile extends StatelessWidget {
  const _StudioToolTile({required this.tool});

  final StudioTool tool;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: kSurfaceElevated,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: ValueKey('studio_tool_${tool.id}'),
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(context).pop(tool.id),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: kBorder),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: tool.color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(tool.icon, size: 20, color: tool.color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tool.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kTextPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tool.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kTextSecondary,
                        fontSize: 12,
                        height: 1.3,
                      ),
                    ),
                    if (tool.hint != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        tool.hint!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kTextTertiary,
                          fontSize: 11.5,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
