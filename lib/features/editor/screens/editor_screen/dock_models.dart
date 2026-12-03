part of '../editor_screen.dart';

class _SelectionCapabilities {
  final bool canEdit;
  final bool canAdjustAudio;
  final bool canVisualEffects;
  final bool canAnimate;
  final bool canTransition;
  final bool canArrange;
  final bool canChangeLayer;
  final bool isFilterEffect;
  final bool isBlurEffect;

  const _SelectionCapabilities({
    required this.canEdit,
    required this.canAdjustAudio,
    required this.canVisualEffects,
    required this.canAnimate,
    required this.canTransition,
    required this.canArrange,
    required this.canChangeLayer,
    required this.isFilterEffect,
    required this.isBlurEffect,
  });
}

class _ActionSpec {
  final Key? key;
  final double? width;
  final String group;
  final String label;
  final String tooltip;
  final IconData icon;
  final VoidCallback? onTap;
  final bool active;
  final bool destructive;

  const _ActionSpec({
    this.key,
    this.width,
    required this.group,
    required this.label,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.active = false,
    this.destructive = false,
  });

  _ActionSpec copyWith({
    Key? key,
    String? label,
    String? tooltip,
    IconData? icon,
    bool? destructive,
  }) {
    return _ActionSpec(
      key: key ?? this.key,
      width: width,
      group: group,
      label: label ?? this.label,
      tooltip: tooltip ?? this.tooltip,
      icon: icon ?? this.icon,
      onTap: onTap,
      active: active,
      destructive: destructive ?? this.destructive,
    );
  }
}
