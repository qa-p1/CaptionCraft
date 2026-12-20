import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/effect_preset_library_service.dart';
import '../../../core/utils/mask_tracking_service.dart';
import '../../../core/utils/media_job.dart';
import '../../../core/utils/media_import_service.dart';
import '../../../shared/widgets/app_surface.dart';
import '../models/editor_effect_models.dart';
import '../models/asset_pack_models.dart';
import '../models/timeline_models.dart';
import '../providers/editor_provider.dart';
import '../providers/playback_provider.dart';
import 'resizable_editor_sheet.dart';

bool _sameTrackingInput(EditorEffectMask first, EditorEffectMask second) {
  Map<String, dynamic> input(EditorEffectMask mask) => mask.toJson()
    ..remove('feather')
    ..remove('inverted');
  return jsonEncode(input(first)) == jsonEncode(input(second));
}

@visibleForTesting
EditorEffectMask? mergeTrackedMaskResult({
  required EditorEffectMask initialMask,
  required EditorEffectMask? currentMask,
  required MaskTrackingResult result,
  required Duration timelineOffset,
  required String clipId,
}) {
  if (currentMask == null || !_sameTrackingInput(initialMask, currentMask)) {
    return null;
  }
  return currentMask.copyWith(
    trackingEnabled: true,
    trackingTargetId: clipId,
    trackingKeyframes: [
      ...currentMask.trackingKeyframes.where(
        (frame) => frame.time < timelineOffset,
      ),
      ...result.keyframes,
    ],
  );
}

@immutable
class EffectStackTargetOption {
  final EditorEffectScope scope;
  final String? targetId;
  final String label;
  final String description;

  const EffectStackTargetOption({
    required this.scope,
    required this.targetId,
    required this.label,
    required this.description,
  });

  String get key => '${scope.name}:${targetId ?? 'project'}';
}

class EffectStackEditorSheet extends ConsumerStatefulWidget {
  final EditorEffectDomain domain;
  final List<EffectStackTargetOption> targets;
  final String initialTargetKey;

  const EffectStackEditorSheet({
    super.key,
    required this.domain,
    required this.targets,
    required this.initialTargetKey,
  });

  @override
  ConsumerState<EffectStackEditorSheet> createState() =>
      _EffectStackEditorSheetState();
}

class _EffectStackEditorSheetState
    extends ConsumerState<EffectStackEditorSheet> {
  late String _targetKey;
  String? _expandedEffectId;
  bool _clipboardAvailable = false;
  final Set<String> _trackingEffectIds = <String>{};
  final Map<String, MediaJob> _trackingOperations = {};
  final EffectPresetLibraryService _presetLibrary =
      EffectPresetLibraryService();
  List<EditorEffectPreset> _globalPresets = const [];
  bool _loadingGlobalPresets = true;

  @override
  void initState() {
    super.initState();
    _targetKey =
        widget.targets.any((target) => target.key == widget.initialTargetKey)
        ? widget.initialTargetKey
        : widget.targets.first.key;
    unawaited(_loadGlobalPresets());
  }

  Future<void> _loadGlobalPresets() async {
    final presets = await _presetLibrary.load();
    if (!mounted) return;
    setState(() {
      _globalPresets = presets;
      _loadingGlobalPresets = false;
    });
  }

  EffectStackTargetOption get _target => widget.targets.firstWhere(
    (candidate) => candidate.key == _targetKey,
    orElse: () => widget.targets.first,
  );

  Duration _effectTime(EditorTimeline timeline, Duration playhead) {
    if (_target.scope != EditorEffectScope.clip &&
        _target.scope != EditorEffectScope.adjustmentLayer) {
      return playhead;
    }
    final clip = timeline.tracks
        .expand((track) => track.clips)
        .where((candidate) => candidate.id == _target.targetId)
        .firstOrNull;
    if (clip == null) return Duration.zero;
    final relative = playhead - clip.startTime;
    if (relative.isNegative) return Duration.zero;
    return relative > clip.duration ? clip.duration : relative;
  }

  @override
  Widget build(BuildContext context) {
    final timeline = ref.watch(
      editorProvider.select((state) => state.timeline),
    );
    final playhead = ref.watch(
      playbackProvider.select((state) => state.position),
    );
    final notifier = ref.read(editorProvider.notifier);
    final stack = notifier.effectStackForTarget(
      scope: _target.scope,
      targetId: _target.targetId,
    );
    final domainStack = stack.copyWith(
      effects: stack.effects
          .where((effect) => effect.domain == widget.domain)
          .toList(),
    );
    _clipboardAvailable = _clipboardAvailable || notifier.hasCopiedEffectStack;

    return AppSheetSurface(
      child: Column(
        children: [
          AppSheetHeader(
            showHandle: false,
            title: widget.domain == EditorEffectDomain.visual
                ? 'Effect stack'
                : 'Audio processing',
            subtitle:
                '${domainStack.effects.length} effect${domainStack.effects.length == 1 ? '' : 's'} · top runs first',
            icon: widget.domain == EditorEffectDomain.visual
                ? Icons.auto_awesome_motion_rounded
                : Icons.graphic_eq_rounded,
            onClose: () => Navigator.of(context).maybePop(),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: DropdownButtonFormField<String>(
              key: ValueKey('effect_target_$_targetKey'),
              initialValue: _targetKey,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Apply to',
                prefixIcon: const Icon(Icons.layers_outlined, size: 19),
                filled: true,
                fillColor: kSurfaceElevated,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(13),
                  borderSide: const BorderSide(color: kBorder),
                ),
              ),
              items: [
                for (final target in widget.targets)
                  DropdownMenuItem(
                    value: target.key,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          target.label,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: kTextPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          target.description,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: kTextSecondary,
                            fontSize: 9,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              selectedItemBuilder: (context) => [
                for (final target in widget.targets)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      target.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kTextPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() {
                  _targetKey = value;
                  _expandedEffectId = null;
                });
              },
            ),
          ),
          const SizedBox(height: 9),
          SizedBox(
            height: 42,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              scrollDirection: Axis.horizontal,
              children: [
                _ToolbarButton(
                  key: const ValueKey('effect_stack_add'),
                  icon: Icons.add_rounded,
                  label: 'Add effect',
                  emphasized: true,
                  onTap: _pickAndAddEffect,
                ),
                _ToolbarButton(
                  key: const ValueKey('effect_stack_copy'),
                  icon: Icons.copy_all_rounded,
                  label: 'Copy stack',
                  onTap: domainStack.isEmpty
                      ? null
                      : () {
                          final copied = notifier.copyEffectStackToClipboard(
                            scope: _target.scope,
                            targetId: _target.targetId,
                            domain: widget.domain,
                          );
                          if (copied) {
                            setState(() => _clipboardAvailable = true);
                            _showMessage('Effect stack copied');
                          }
                        },
                ),
                _ToolbarButton(
                  key: const ValueKey('effect_stack_paste'),
                  icon: Icons.content_paste_rounded,
                  label: 'Paste',
                  onTap: _clipboardAvailable
                      ? () => _pasteStack(append: false)
                      : null,
                ),
                _ToolbarButton(
                  key: const ValueKey('effect_stack_paste_append'),
                  icon: Icons.playlist_add_rounded,
                  label: 'Append',
                  onTap: _clipboardAvailable
                      ? () => _pasteStack(append: true)
                      : null,
                ),
                _ToolbarButton(
                  key: const ValueKey('effect_stack_presets'),
                  icon: Icons.bookmarks_outlined,
                  label: 'Presets',
                  onTap: () => _openPresets(timeline, domainStack),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: kBorder),
          Expanded(
            child: domainStack.isEmpty
                ? _EmptyStack(domain: widget.domain, onAdd: _pickAndAddEffect)
                : ReorderableListView.builder(
                    key: ValueKey('effect_stack_${_target.key}'),
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
                    buildDefaultDragHandles: false,
                    itemCount: domainStack.effects.length,
                    onReorder: (oldIndex, newIndex) =>
                        _reorderDomainEffects(oldIndex, newIndex),
                    itemBuilder: (context, index) {
                      final effect = domainStack.effects[index];
                      return _buildEffectCard(
                        timeline: timeline,
                        effect: effect,
                        index: index,
                        playhead: playhead,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildEffectCard({
    required EditorTimeline timeline,
    required EditorEffect effect,
    required int index,
    required Duration playhead,
  }) {
    final expanded = _expandedEffectId == effect.id;
    final effectTime = _effectTime(timeline, playhead);
    final parameterSpecs = _parameterSpecs(effect);
    return Container(
      key: ValueKey(effect.id),
      margin: const EdgeInsets.only(bottom: 9),
      decoration: BoxDecoration(
        color: kSurfaceElevated,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: expanded
              ? kAccent.withValues(alpha: 0.55)
              : kBorder.withValues(alpha: 0.9),
        ),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () =>
                setState(() => _expandedEffectId = expanded ? null : effect.id),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 7, 5, 7),
              child: Row(
                children: [
                  ReorderableDragStartListener(
                    index: index,
                    child: const Padding(
                      padding: EdgeInsets.all(7),
                      child: Icon(
                        Icons.drag_indicator_rounded,
                        color: kTextSecondary,
                        size: 21,
                      ),
                    ),
                  ),
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: _categoryColor(
                        effect.type,
                      ).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      _effectIcon(effect.type),
                      color: _categoryColor(effect.type),
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          effect.displayName,
                          style: TextStyle(
                            color: effect.enabled
                                ? kTextPrimary
                                : kTextSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${effect.type.category} • ${(effect.intensity * 100).round()}%',
                          style: const TextStyle(
                            color: kTextSecondary,
                            fontSize: 9,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch.adaptive(
                    value: effect.enabled,
                    onChanged: (_) => ref
                        .read(editorProvider.notifier)
                        .toggleEffect(
                          scope: _target.scope,
                          targetId: _target.targetId,
                          effectId: effect.id,
                        ),
                  ),
                  IconButton(
                    tooltip: 'Delete effect',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => ref
                        .read(editorProvider.notifier)
                        .removeEffect(
                          scope: _target.scope,
                          targetId: _target.targetId,
                          effectId: effect.id,
                        ),
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      size: 19,
                      color: kTextSecondary,
                    ),
                  ),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: kTextSecondary,
                  ),
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 180),
            crossFadeState: expanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            firstChild: const SizedBox(width: double.infinity),
            secondChild: Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Column(
                children: [
                  const Divider(height: 1, color: kBorder),
                  const SizedBox(height: 12),
                  _EffectSlider(
                    label: 'Mix',
                    value: effect.intensity,
                    minimum: 0,
                    maximum: 1,
                    divisions: 100,
                    formattedValue: '${(effect.intensity * 100).round()}%',
                    onChangeStart: _beginGesture,
                    onChanged: (value) => _updateEffect(
                      effect.id,
                      (current) => current.copyWith(intensity: value),
                    ),
                    onChangeEnd: _endGesture,
                  ),
                  for (final spec in parameterSpecs)
                    _buildParameterSlider(effect, spec, effectTime),
                  if (effect.type.supportsMask &&
                      widget.domain == EditorEffectDomain.visual)
                    _buildMaskControls(effect),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildParameterSlider(
    EditorEffect effect,
    _EffectParameterSpec spec,
    Duration effectTime,
  ) {
    final supportsAutomation = effect.domain == EditorEffectDomain.visual;
    final frames = supportsAutomation
        ? effect.keyframes
              .where((frame) => frame.parameter == spec.name)
              .toList()
        : const <EditorEffectParameterKeyframe>[];
    final hasAnimation = frames.isNotEmpty;
    final hasFrameHere = frames.any((frame) => frame.time == effectTime);
    final value =
        (supportsAutomation
                ? effect.parameterAt(
                    spec.name,
                    effectTime,
                    fallback: spec.fallback,
                  )
                : effect.parameter(spec.name, spec.fallback))
            .clamp(spec.minimum, spec.maximum)
            .toDouble();
    return _EffectSlider(
      key: ValueKey('${effect.id}_${spec.name}'),
      label: spec.label,
      value: value,
      minimum: spec.minimum,
      maximum: spec.maximum,
      divisions: spec.divisions,
      formattedValue: spec.format(value),
      trailing: supportsAutomation
          ? IconButton(
              tooltip: hasFrameHere ? 'Remove keyframe' : 'Add keyframe',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                final notifier = ref.read(editorProvider.notifier);
                if (hasFrameHere) {
                  notifier.removeEffectParameterKeyframe(
                    scope: _target.scope,
                    targetId: _target.targetId,
                    effectId: effect.id,
                    parameter: spec.name,
                    time: effectTime,
                  );
                } else {
                  notifier.upsertEffectParameterKeyframe(
                    scope: _target.scope,
                    targetId: _target.targetId,
                    effectId: effect.id,
                    parameter: spec.name,
                    time: effectTime,
                    value: value,
                  );
                }
              },
              icon: Icon(
                hasFrameHere
                    ? Icons.diamond_rounded
                    : hasAnimation
                    ? Icons.diamond_outlined
                    : Icons.add_to_photos_outlined,
                size: 17,
                color: hasFrameHere || hasAnimation ? kAccent : kTextSecondary,
              ),
            )
          : null,
      onChangeStart: _beginGesture,
      onChanged: (nextValue) {
        final notifier = ref.read(editorProvider.notifier);
        if (supportsAutomation && hasAnimation) {
          notifier.upsertEffectParameterKeyframe(
            scope: _target.scope,
            targetId: _target.targetId,
            effectId: effect.id,
            parameter: spec.name,
            time: effectTime,
            value: nextValue,
          );
        } else {
          _updateEffect(
            effect.id,
            (current) => current.withParameter(spec.name, nextValue),
          );
        }
      },
      onChangeEnd: _endGesture,
    );
  }

  Widget _buildMaskControls(EditorEffect effect) {
    final mask = effect.mask;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            color: Colors.transparent,
            child: SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text(
                'Selective mask',
                style: TextStyle(
                  color: kTextPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: const Text(
                'Limit this effect to part of the frame',
                style: TextStyle(color: kTextSecondary, fontSize: 9),
              ),
              value: mask != null,
              onChanged: (enabled) => _updateEffect(
                effect.id,
                (current) => enabled
                    ? current.copyWith(mask: const EditorEffectMask())
                    : current.copyWith(clearMask: true),
              ),
            ),
          ),
          if (mask != null) ...[
            DropdownButtonFormField<EditorEffectMaskShape>(
              key: ValueKey('${effect.id}_${mask.shape.name}_mask_shape'),
              initialValue: mask.shape,
              decoration: const InputDecoration(labelText: 'Mask shape'),
              items: const [
                DropdownMenuItem(
                  value: EditorEffectMaskShape.rectangle,
                  child: Text('Rectangle'),
                ),
                DropdownMenuItem(
                  value: EditorEffectMaskShape.ellipse,
                  child: Text('Ellipse'),
                ),
                DropdownMenuItem(
                  value: EditorEffectMaskShape.freeform,
                  child: Text('Freeform polygon'),
                ),
              ],
              onChanged: (shape) {
                if (shape == null) return;
                _updateMask(
                  effect.id,
                  mask.copyWith(
                    shape: shape,
                    points:
                        shape == EditorEffectMaskShape.freeform &&
                            mask.safePoints.length < 3
                        ? const [
                            EditorMaskPoint(0.25, 0.25),
                            EditorMaskPoint(0.75, 0.25),
                            EditorMaskPoint(0.75, 0.75),
                            EditorMaskPoint(0.25, 0.75),
                          ]
                        : mask.points,
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            if (mask.shape == EditorEffectMaskShape.freeform) ...[
              _FreeformMaskEditor(
                points: mask.safePoints,
                onChanged: (points) =>
                    _updateMask(effect.id, mask.copyWith(points: points)),
                onChangeStart: () => _beginGesture(0),
                onChangeEnd: () => _endGesture(0),
              ),
              const SizedBox(height: 8),
            ] else ...[
              _maskSlider(
                effect.id,
                mask,
                'Horizontal',
                mask.x,
                0,
                1,
                (value) => mask.copyWith(x: value),
              ),
              _maskSlider(
                effect.id,
                mask,
                'Vertical',
                mask.y,
                0,
                1,
                (value) => mask.copyWith(y: value),
              ),
              _maskSlider(
                effect.id,
                mask,
                'Width',
                mask.width,
                0.02,
                1,
                (value) => mask.copyWith(width: value),
              ),
              _maskSlider(
                effect.id,
                mask,
                'Height',
                mask.height,
                0.02,
                1,
                (value) => mask.copyWith(height: value),
              ),
            ],
            _maskSlider(effect.id, mask, 'Feather', mask.feather, 0, 1, (
              value,
            ) {
              return mask.copyWith(feather: value);
            }),
            Material(
              color: Colors.transparent,
              child: SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text(
                  'Invert mask',
                  style: TextStyle(color: kTextPrimary, fontSize: 11),
                ),
                value: mask.inverted,
                onChanged: (value) =>
                    _updateMask(effect.id, mask.copyWith(inverted: value)),
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _trackingEffectIds.contains(effect.id)
                    ? null
                    : () => _trackMaskForward(effect),
                icon: _trackingEffectIds.contains(effect.id)
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.center_focus_strong_rounded, size: 18),
                label: Text(
                  _trackingEffectIds.contains(effect.id)
                      ? 'Tracking object…'
                      : mask.hasTrackedMotion
                      ? 'Track again from playhead'
                      : 'Track object forward',
                ),
              ),
            ),
            if (mask.hasTrackedMotion)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${mask.trackingKeyframes.length} tracked samples are saved with this effect.',
                        style: const TextStyle(
                          color: kTextSecondary,
                          fontSize: 9,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _updateMask(
                        effect.id,
                        mask.copyWith(
                          trackingEnabled: false,
                          clearTrackingTargetId: true,
                          clearTrackingKeyframes: true,
                        ),
                      ),
                      child: const Text('Clear'),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _maskSlider(
    String effectId,
    EditorEffectMask mask,
    String label,
    double value,
    double minimum,
    double maximum,
    EditorEffectMask Function(double value) mapper,
  ) {
    return _EffectSlider(
      label: label,
      value: value.clamp(minimum, maximum).toDouble(),
      minimum: minimum,
      maximum: maximum,
      divisions: 100,
      formattedValue: '${(value * 100).round()}%',
      onChangeStart: _beginGesture,
      onChanged: (next) => _updateMask(effectId, mapper(next)),
      onChangeEnd: _endGesture,
    );
  }

  void _reorderDomainEffects(int oldIndex, int newIndex) {
    ref
        .read(editorProvider.notifier)
        .updateEffectStack(
          scope: _target.scope,
          targetId: _target.targetId,
          mapper: (current) {
            final reordered = current.effects
                .where((effect) => effect.domain == widget.domain)
                .toList();
            if (oldIndex < 0 || oldIndex >= reordered.length) return current;
            final adjusted = newIndex > oldIndex ? newIndex - 1 : newIndex;
            if (adjusted < 0 ||
                adjusted >= reordered.length ||
                adjusted == oldIndex) {
              return current;
            }
            final moved = reordered.removeAt(oldIndex);
            reordered.insert(adjusted, moved);
            var domainIndex = 0;
            return current.copyWith(
              effects: current.effects.map((effect) {
                if (effect.domain != widget.domain) return effect;
                return reordered[domainIndex++];
              }).toList(),
            );
          },
        );
  }

  void _beginGesture(double _) {
    ref.read(editorProvider.notifier).beginTimelineGestureEdit();
  }

  void _endGesture(double _) {
    ref.read(editorProvider.notifier).endTimelineGestureEdit();
  }

  void _updateEffect(
    String effectId,
    EditorEffect Function(EditorEffect effect) mapper,
  ) {
    ref
        .read(editorProvider.notifier)
        .updateEffect(
          scope: _target.scope,
          targetId: _target.targetId,
          effectId: effectId,
          mapper: (current) {
            final next = mapper(current);
            final currentMask = current.mask;
            if (currentMask != null &&
                (next.mask == null ||
                    !_sameTrackingInput(currentMask, next.mask!))) {
              final operation = _trackingOperations[effectId];
              if (operation != null) unawaited(operation.cancel());
            }
            return next;
          },
        );
  }

  void _updateMask(String effectId, EditorEffectMask mask) {
    _updateEffect(effectId, (effect) => effect.copyWith(mask: mask));
  }

  @override
  void dispose() {
    for (final operation in _trackingOperations.values) {
      unawaited(operation.cancel());
    }
    _trackingOperations.clear();
    super.dispose();
  }

  Future<void> _trackMaskForward(EditorEffect effect) async {
    final mask = effect.mask;
    final target = _target;
    if (mask == null || _trackingOperations.containsKey(effect.id)) return;
    if (target.scope != EditorEffectScope.clip || target.targetId == null) {
      _showMessage('Object tracking starts from an individual video clip.');
      return;
    }
    final timeline = ref.read(editorProvider).timeline;
    final clip = timeline.tracks
        .expand((track) => track.clips)
        .where((candidate) => candidate.id == target.targetId)
        .firstOrNull;
    if (clip == null || clip.type != TimelineTrackType.video) {
      _showMessage('Object tracking requires a video clip.');
      return;
    }
    final sourcePath = timeline.assetForClip(clip)?.sourcePath?.trim();
    if (sourcePath == null || sourcePath.isEmpty) {
      _showMessage('The video source is unavailable for tracking.');
      return;
    }
    final operation = MediaJob();
    _trackingOperations[effect.id] = operation;
    setState(() => _trackingEffectIds.add(effect.id));
    try {
      final sourceStat = await File(sourcePath).stat();
      operation.checkCancelled();
      if (!mounted) return;
      if (sourceStat.type != FileSystemEntityType.file) {
        _showMessage('The video source is unavailable for tracking.');
        return;
      }
      final playhead = ref.read(playbackProvider).position;
      final relativeUs = (playhead - clip.startTime).inMicroseconds
          .clamp(0, clip.duration.inMicroseconds)
          .toInt();
      final remainingUs = clip.duration.inMicroseconds - relativeUs;
      if (remainingUs < const Duration(milliseconds: 200).inMicroseconds) {
        _showMessage('Move the playhead earlier to track forward.');
        return;
      }
      final rate = clip.playbackRate.clamp(0.25, 4).toDouble();
      final declaredSpanUs = clip.sourceDuration.inMicroseconds > 0
          ? clip.sourceDuration.inMicroseconds
          : (clip.duration.inMicroseconds * rate).round();
      final remainingSourceUs = math.min(
        (remainingUs * rate).round(),
        declaredSpanUs,
      );
      final sourceStartOffsetUs = clip.isReversed
          ? math.max(
              0,
              declaredSpanUs - (relativeUs * rate).round() - remainingSourceUs,
            )
          : math.min(declaredSpanUs, (relativeUs * rate).round());
      var trackingMask = mask;
      if (mask.shape == EditorEffectMaskShape.freeform &&
          mask.safePoints.length >= 3) {
        final xs = mask.safePoints.map((point) => point.x);
        final ys = mask.safePoints.map((point) => point.y);
        final left = xs.reduce(math.min);
        final top = ys.reduce(math.min);
        trackingMask = mask.copyWith(
          x: left,
          y: top,
          width: math.max(0.02, xs.reduce(math.max) - left),
          height: math.max(0.02, ys.reduce(math.max) - top),
        );
      }
      final result = await MaskTrackingService.trackForward(
        sourcePath: sourcePath,
        sourceStartTime:
            clip.sourceStartTime + Duration(microseconds: sourceStartOffsetUs),
        sourceDuration: Duration(microseconds: remainingSourceUs),
        timelineOffset: Duration(microseconds: relativeUs),
        timelineDuration: Duration(microseconds: remainingUs),
        playbackRate: rate,
        reversed: clip.isReversed,
        initialMask: trackingMask,
        job: operation,
      );
      final currentSourceStat = await File(sourcePath).stat();
      operation.checkCancelled();
      if (!mounted || _trackingOperations[effect.id] != operation) return;
      final currentTimeline = ref.read(editorProvider).timeline;
      final currentClip = currentTimeline.tracks
          .expand((track) => track.clips)
          .where((candidate) => candidate.id == clip.id)
          .firstOrNull;
      if (currentClip == null ||
          currentTimeline.assetForClip(currentClip)?.sourcePath?.trim() !=
              sourcePath ||
          currentClip.assetId != clip.assetId ||
          currentClip.startTime != clip.startTime ||
          currentClip.endTime != clip.endTime ||
          currentClip.sourceStartTime != clip.sourceStartTime ||
          currentClip.sourceDuration != clip.sourceDuration ||
          currentClip.playbackRate != clip.playbackRate ||
          currentClip.isReversed != clip.isReversed ||
          currentSourceStat.size != sourceStat.size ||
          currentSourceStat.modified != sourceStat.modified) {
        _showMessage(
          'Tracking was discarded because the source or clip timing changed.',
        );
        return;
      }
      var applied = false;
      ref
          .read(editorProvider.notifier)
          .updateEffect(
            scope: target.scope,
            targetId: target.targetId,
            effectId: effect.id,
            mapper: (current) {
              final merged = mergeTrackedMaskResult(
                initialMask: mask,
                currentMask: current.mask,
                result: result,
                timelineOffset: Duration(microseconds: relativeUs),
                clipId: clip.id,
              );
              if (merged == null) return current;
              applied = true;
              return current.copyWith(mask: merged);
            },
          );
      _showMessage(
        applied
            ? 'Tracked ${result.keyframes.length} samples '
                  '(${(result.averageConfidence * 100).round()}% confidence).'
            : 'Tracking was discarded because the mask changed.',
      );
    } catch (error) {
      if (mounted && !operation.isCancelled) {
        _showMessage(error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (_trackingOperations[effect.id] == operation) {
        _trackingOperations.remove(effect.id);
        if (mounted) setState(() => _trackingEffectIds.remove(effect.id));
      }
    }
  }

  Future<void> _pickAndAddEffect() async {
    final type = await showModalBottomSheet<EditorEffectType>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (context) => _EffectBrowser(domain: widget.domain),
    );
    if (type == null || !mounted) return;

    String? lutPath;
    if (type == EditorEffectType.lut) {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['cube', '3dl'],
        allowMultiple: false,
      );
      final selectedPath = picked?.files.single.path;
      if (selectedPath == null || selectedPath.trim().isEmpty || !mounted) {
        return;
      }
      try {
        await validateLutFile(selectedPath);
        lutPath = await MediaImportService.persistFile(
          selectedPath,
          originalFileName: path.basename(selectedPath),
          forceCopy: true,
        );
      } catch (error) {
        _showMessage('Could not import LUT: $error');
        return;
      }
    }

    final effect = EditorEffect(
      type: type,
      customName: lutPath == null
          ? null
          : '${path.basenameWithoutExtension(lutPath)} LUT',
      parameters: lutPath == null ? null : {'path': lutPath, 'intensity': 1.0},
    );
    final added = ref
        .read(editorProvider.notifier)
        .updateEffectStack(
          scope: _target.scope,
          targetId: _target.targetId,
          mapper: (stack) => stack.add(effect),
        );
    if (added && mounted) {
      setState(() => _expandedEffectId = effect.id);
    }
  }

  void _pasteStack({required bool append}) {
    final pasted = ref
        .read(editorProvider.notifier)
        .pasteEffectStackFromClipboard(
          scope: _target.scope,
          targetId: _target.targetId,
          append: append,
          domain: widget.domain,
        );
    if (pasted) _showMessage(append ? 'Effects appended' : 'Stack pasted');
  }

  Future<void> _openPresets(
    EditorTimeline timeline,
    EditorEffectStack stack,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final presetsById = <String, EditorEffectPreset>{
          for (final preset in timeline.effectPresets) preset.id: preset,
          for (final preset in _globalPresets) preset.id: preset,
        };
        final matching =
            presetsById.values
                .where(
                  (preset) => preset.stack.effects.any(
                    (effect) => effect.domain == widget.domain,
                  ),
                )
                .toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        final globalIds = _globalPresets.map((preset) => preset.id).toSet();
        return ResizableEditorSheet(
          title: 'Effect presets',
          initialHeightFactor: 0.62,
          showHeader: false,
          contentPadding: EdgeInsets.zero,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppSheetHeader(
                  showHandle: false,
                  title: 'Effect presets',
                  subtitle: 'Reusable stacks for faster grading and styling',
                  icon: Icons.bookmarks_outlined,
                  onClose: () => Navigator.of(context).pop(),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        key: const ValueKey('effect_preset_import'),
                        tooltip: 'Import .ccfx preset',
                        onPressed: () async {
                          Navigator.of(context).pop();
                          await _importPreset();
                        },
                        icon: const Icon(Icons.file_open_outlined, size: 18),
                      ),
                      FilledButton.icon(
                        onPressed: stack.isEmpty
                            ? null
                            : () async {
                                Navigator.of(context).pop();
                                await _savePreset();
                              },
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: const Text('Save'),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
                  child: _loadingGlobalPresets
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      : matching.isEmpty
                      ? const AppEmptyState(
                          icon: Icons.bookmark_add_outlined,
                          title: 'No presets yet',
                          message:
                              'Save the current stack to reuse it in another clip or project.',
                        )
                      : ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 360),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: matching.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 6),
                            itemBuilder: (context, index) {
                              final preset = matching[index];
                              return AppPanel(
                                padding: EdgeInsets.zero,
                                color: kSurfaceElevated,
                                child: Material(
                                  color: Colors.transparent,
                                  child: ListTile(
                                    leading: const CircleAvatar(
                                      backgroundColor: kSurfaceHigh,
                                      child: Icon(
                                        Icons.auto_awesome_rounded,
                                        size: 18,
                                        color: kAccent,
                                      ),
                                    ),
                                    title: Text(preset.name),
                                    subtitle: Text(
                                      '${preset.stack.effects.length} effect${preset.stack.effects.length == 1 ? '' : 's'} · '
                                      '${globalIds.contains(preset.id) ? 'Reusable library' : 'This project'}',
                                    ),
                                    onTap: () {
                                      ref
                                          .read(editorProvider.notifier)
                                          .applyEffectPresetValue(
                                            preset: preset,
                                            scope: _target.scope,
                                            targetId: _target.targetId,
                                            domain: widget.domain,
                                          );
                                      Navigator.of(context).pop();
                                    },
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip: 'Export .ccfx preset',
                                          onPressed: () async {
                                            Navigator.of(context).pop();
                                            await _exportPreset(preset);
                                          },
                                          icon: const Icon(
                                            Icons.ios_share_rounded,
                                            size: 18,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Delete preset',
                                          onPressed: () async {
                                            Navigator.of(context).pop();
                                            await _deletePreset(preset.id);
                                          },
                                          icon: const Icon(
                                            Icons.delete_outline_rounded,
                                            size: 18,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _savePreset() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save effect preset'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Preset name',
            hintText: 'Cinematic soft glow',
          ),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || !mounted) return;
    final id = ref
        .read(editorProvider.notifier)
        .saveEffectPreset(
          name: name,
          scope: _target.scope,
          targetId: _target.targetId,
          domain: widget.domain,
        );
    if (id == null) return;
    final preset = ref
        .read(editorProvider)
        .timeline
        .effectPresets
        .where((candidate) => candidate.id == id)
        .firstOrNull;
    if (preset == null) return;
    try {
      await _presetLibrary.save(preset);
      await _loadGlobalPresets();
      _showMessage('Preset saved to the reusable library');
    } catch (error) {
      _showMessage(
        'Preset saved to this project, but library save failed: $error',
      );
    }
  }

  Future<void> _importPreset() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['ccfx'],
      allowMultiple: false,
      withData: false,
    );
    final sourcePath = result?.files.single.path;
    if (sourcePath == null || !mounted) return;
    try {
      final preset = await _presetLibrary.importPreset(sourcePath);
      await _loadGlobalPresets();
      _showMessage('${preset.name} imported');
    } catch (error) {
      _showMessage('Could not import preset: $error');
    }
  }

  Future<void> _exportPreset(EditorEffectPreset preset) async {
    var outputPath = await FilePicker.platform.saveFile(
      dialogTitle: 'Export effect preset',
      fileName: '${_safePresetFileName(preset.name)}.ccfx',
      type: FileType.custom,
      allowedExtensions: const ['ccfx'],
    );
    if (outputPath == null || !mounted) return;
    if (path.extension(outputPath).toLowerCase() != '.ccfx') {
      outputPath = '$outputPath.ccfx';
    }
    try {
      await _presetLibrary.exportPreset(preset: preset, outputPath: outputPath);
      _showMessage('Preset exported');
    } catch (error) {
      _showMessage('Could not export preset: $error');
    }
  }

  Future<void> _deletePreset(String presetId) async {
    ref.read(editorProvider.notifier).deleteEffectPreset(presetId);
    try {
      await _presetLibrary.delete(presetId);
      await _loadGlobalPresets();
      _showMessage('Preset deleted');
    } catch (error) {
      _showMessage(
        'Project preset deleted, but library cleanup failed: $error',
      );
    }
  }

  String _safePresetFileName(String value) {
    final safe = value.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    return safe.isEmpty ? 'effect_preset' : safe;
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _EffectBrowser extends StatefulWidget {
  final EditorEffectDomain domain;

  const _EffectBrowser({required this.domain});

  @override
  State<_EffectBrowser> createState() => _EffectBrowserState();
}

class _EffectBrowserState extends State<_EffectBrowser> {
  String _query = '';
  String? _category;

  @override
  Widget build(BuildContext context) {
    final all = EditorEffectType.values
        .where((type) => type.domain == widget.domain)
        .toList();
    final categories = all.map((type) => type.category).toSet().toList()
      ..sort();
    final query = _query.trim().toLowerCase();
    final visible = all.where((type) {
      return (_category == null || type.category == _category) &&
          (query.isEmpty ||
              type.label.toLowerCase().contains(query) ||
              type.category.toLowerCase().contains(query));
    }).toList();
    return ResizableEditorSheet(
      title: 'Effects',
      initialHeightFactor: 0.82,
      showHeader: false,
      scrollable: false,
      contentPadding: EdgeInsets.zero,
      child: AppSheetSurface(
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              AppSheetHeader(
                showHandle: false,
                title: widget.domain == EditorEffectDomain.visual
                    ? 'Add visual effect'
                    : 'Add audio effect',
                subtitle: '${visible.length} results · non-destructive',
                icon: widget.domain == EditorEffectDomain.visual
                    ? Icons.auto_fix_high_rounded
                    : Icons.graphic_eq_rounded,
                onClose: () => Navigator.of(context).maybePop(),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: TextField(
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: 'Search effects',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                  onChanged: (value) => setState(() => _query = value),
                ),
              ),
              SizedBox(
                height: 38,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    ChoiceChip(
                      label: const Text('All'),
                      selected: _category == null,
                      onSelected: (_) => setState(() => _category = null),
                    ),
                    const SizedBox(width: 7),
                    for (final category in categories) ...[
                      ChoiceChip(
                        label: Text(category),
                        selected: _category == category,
                        onSelected: (_) => setState(() => _category = category),
                      ),
                      const SizedBox(width: 7),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    childAspectRatio: 2.35,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final type = visible[index];
                    final color = _categoryColor(type);
                    return InkWell(
                      key: ValueKey('effect_browser_${type.name}'),
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => Navigator.of(context).pop(type),
                      child: Ink(
                        decoration: BoxDecoration(
                          color: kSurfaceElevated,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: kBorder),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.13),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  _effectIcon(type),
                                  color: color,
                                  size: 18,
                                ),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      type.label,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: kTextPrimary,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      type.category,
                                      style: const TextStyle(
                                        color: kTextSecondary,
                                        fontSize: 9.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EffectSlider extends StatelessWidget {
  final String label;
  final double value;
  final double minimum;
  final double maximum;
  final int divisions;
  final String formattedValue;
  final ValueChanged<double> onChangeStart;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;
  final Widget? trailing;

  const _EffectSlider({
    super.key,
    required this.label,
    required this.value,
    required this.minimum,
    required this.maximum,
    required this.divisions,
    required this.formattedValue,
    required this.onChangeStart,
    required this.onChanged,
    required this.onChangeEnd,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(color: kTextSecondary, fontSize: 11),
              ),
            ),
            Container(
              constraints: const BoxConstraints(minWidth: 54),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: kSurface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: kBorder),
              ),
              child: Text(
                formattedValue,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: kTextPrimary,
                  fontSize: 10,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            ?trailing,
          ],
        ),
        Slider(
          value: value.clamp(minimum, maximum).toDouble(),
          min: minimum,
          max: maximum,
          divisions: divisions,
          onChangeStart: onChangeStart,
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
        ),
      ],
    );
  }
}

class _ToolbarButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool emphasized;

  const _ToolbarButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.emphasized = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: emphasized
          ? FilledButton.icon(
              onPressed: onTap,
              icon: Icon(icon, size: 17),
              label: Text(label),
            )
          : OutlinedButton.icon(
              onPressed: onTap,
              icon: Icon(icon, size: 16),
              label: Text(label),
            ),
    );
  }
}

class _EmptyStack extends StatelessWidget {
  final EditorEffectDomain domain;
  final VoidCallback onAdd;

  const _EmptyStack({required this.domain, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: kAccent.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              child: Icon(
                domain == EditorEffectDomain.visual
                    ? Icons.auto_awesome_motion_outlined
                    : Icons.multitrack_audio_rounded,
                color: kAccent,
                size: 32,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Build a non-destructive stack',
              style: TextStyle(
                color: kTextPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Add effects, drag to change processing order, disable them temporarily, and animate parameters with keyframes.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: kTextSecondary,
                fontSize: 11,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add first effect'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FreeformMaskEditor extends StatelessWidget {
  final List<EditorMaskPoint> points;
  final ValueChanged<List<EditorMaskPoint>> onChanged;
  final VoidCallback onChangeStart;
  final VoidCallback onChangeEnd;

  const _FreeformMaskEditor({
    required this.points,
    required this.onChanged,
    required this.onChangeStart,
    required this.onChangeEnd,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Tap to add points, then drag handles around the subject.',
          style: TextStyle(color: kTextSecondary, fontSize: 9),
        ),
        const SizedBox(height: 7),
        AspectRatio(
          aspectRatio: 16 / 9,
          child: LayoutBuilder(
            builder: (context, constraints) {
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: points.length >= 16
                    ? null
                    : (details) {
                        onChanged([
                          ...points,
                          EditorMaskPoint(
                            details.localPosition.dx / constraints.maxWidth,
                            details.localPosition.dy / constraints.maxHeight,
                          ).normalized,
                        ]);
                      },
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: kBorder),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CustomPaint(painter: _FreeformMaskPainter(points)),
                        for (var index = 0; index < points.length; index++)
                          Positioned(
                            left: points[index].x * constraints.maxWidth - 12,
                            top: points[index].y * constraints.maxHeight - 12,
                            width: 24,
                            height: 24,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onPanStart: (_) => onChangeStart(),
                              onPanUpdate: (details) {
                                final updated = [...points];
                                updated[index] = EditorMaskPoint(
                                  updated[index].x +
                                      details.delta.dx / constraints.maxWidth,
                                  updated[index].y +
                                      details.delta.dy / constraints.maxHeight,
                                ).normalized;
                                onChanged(updated);
                              },
                              onPanEnd: (_) => onChangeEnd(),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: kAccent,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2,
                                  ),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Colors.black54,
                                      blurRadius: 4,
                                    ),
                                  ],
                                ),
                                child: Center(
                                  child: Text(
                                    '${index + 1}',
                                    style: const TextStyle(
                                      color: Colors.black,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Text(
              '${points.length} points',
              style: const TextStyle(color: kTextSecondary, fontSize: 9),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: points.length <= 3
                  ? null
                  : () => onChanged(points.sublist(0, points.length - 1)),
              icon: const Icon(Icons.undo_rounded, size: 15),
              label: const Text('Remove last'),
            ),
            TextButton.icon(
              onPressed: () => onChanged(const [
                EditorMaskPoint(0.25, 0.25),
                EditorMaskPoint(0.75, 0.25),
                EditorMaskPoint(0.75, 0.75),
                EditorMaskPoint(0.25, 0.75),
              ]),
              icon: const Icon(Icons.restart_alt_rounded, size: 15),
              label: const Text('Reset'),
            ),
          ],
        ),
      ],
    );
  }
}

class _FreeformMaskPainter extends CustomPainter {
  final List<EditorMaskPoint> points;

  const _FreeformMaskPainter(this.points);

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final path = Path()
      ..moveTo(points.first.x * size.width, points.first.y * size.height);
    for (final point in points.skip(1)) {
      path.lineTo(point.x * size.width, point.y * size.height);
    }
    if (points.length >= 3) path.close();
    canvas.drawPath(
      path,
      Paint()
        ..color = kAccent.withValues(alpha: 0.17)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = kAccent
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _FreeformMaskPainter oldDelegate) {
    return oldDelegate.points != points;
  }
}

class _EffectParameterSpec {
  final String name;
  final String label;
  final double minimum;
  final double maximum;
  final int divisions;
  final double fallback;
  final String Function(double value) format;

  const _EffectParameterSpec({
    required this.name,
    required this.label,
    required this.minimum,
    required this.maximum,
    required this.divisions,
    required this.fallback,
    required this.format,
  });
}

List<_EffectParameterSpec> _parameterSpecs(EditorEffect effect) {
  return effect.parameters.entries
      .where((entry) => entry.value is num && entry.key != 'intensity')
      .map(
        (entry) => _parameterSpec(effect.type, entry.key, entry.value as num),
      )
      .toList();
}

_EffectParameterSpec _parameterSpec(
  EditorEffectType type,
  String name,
  num fallback,
) {
  String label = _parameterLabel(name);
  double minimum = 0;
  double maximum = 1;
  var divisions = 100;
  String Function(double) format = (value) => '${(value * 100).round()}%';

  switch (name) {
    case 'radius':
    case 'blur':
      maximum = 80;
      divisions = 80;
      format = (value) => value.toStringAsFixed(1);
    case 'angle':
      minimum = -180;
      maximum = 180;
      divisions = 360;
      format = (value) => '${value.round()}°';
    case 'size':
      minimum = 1;
      maximum = 64;
      divisions = 63;
      format = (value) => value.round().toString();
    case 'levels':
      minimum = 2;
      maximum = 32;
      divisions = 30;
      format = (value) => value.round().toString();
    case 'frequency':
      if (type.domain == EditorEffectDomain.audio) {
        minimum = 20;
        maximum = 20000;
        divisions = 200;
        format = (value) => value >= 1000
            ? '${(value / 1000).toStringAsFixed(1)} kHz'
            : '${value.round()} Hz';
      } else {
        minimum = 0;
        maximum = 30;
        divisions = 120;
        format = (value) => value.toStringAsFixed(1);
      }
    case 'gain':
      minimum = -24;
      maximum = 24;
      divisions = 96;
      format = (value) => '${value.toStringAsFixed(1)} dB';
    case 'floor':
      minimum = -80;
      maximum = -20;
      divisions = 120;
      format = (value) => '${value.toStringAsFixed(1)} dB';
    case 'harmonics':
      minimum = 1;
      maximum = 6;
      divisions = 5;
      format = (value) => value.round().toString();
    case 'cutoff':
      minimum = 40;
      maximum = 500;
      divisions = 92;
      format = (value) => '${value.round()} Hz';
    case 'width':
      if (type.domain == EditorEffectDomain.audio) {
        minimum = 0.1;
        maximum = 10;
        divisions = 99;
        format = (value) => value.toStringAsFixed(1);
      }
    case 'threshold':
      if (type.domain == EditorEffectDomain.audio) {
        minimum = -60;
        maximum = 0;
        divisions = 120;
        format = (value) => '${value.toStringAsFixed(1)} dB';
      }
    case 'ratio':
      minimum = 1;
      maximum = 20;
      divisions = 76;
      format = (value) => '${value.toStringAsFixed(1)}:1';
    case 'attack':
      minimum = 0.1;
      maximum = type == EditorEffectType.limiter ? 80 : 500;
      divisions = 200;
      format = (value) => '${value.round()} ms';
    case 'release':
      minimum = type == EditorEffectType.limiter ? 1 : 10;
      maximum = type == EditorEffectType.limiter ? 8000 : 2000;
      divisions = 199;
      format = (value) => '${value.round()} ms';
    case 'limit':
    case 'range':
      minimum = -24;
      maximum = 0;
      divisions = 96;
      format = (value) => '${value.toStringAsFixed(1)} dB';
    case 'delayMs':
      minimum = 1;
      maximum = 2000;
      divisions = 200;
      format = (value) => '${value.round()} ms';
    case 'semitones':
      minimum = -24;
      maximum = 24;
      divisions = 48;
      format = (value) => '${value.round()} st';
    case 'rate':
      minimum = 0.25;
      maximum = 4;
      divisions = 75;
      format = (value) => '${value.toStringAsFixed(2)}×';
    case 'offsetX':
    case 'offsetY':
      minimum = -80;
      maximum = 80;
      divisions = 160;
      format = (value) => value.round().toString();
    case 'brightness':
      minimum = -1;
      maximum = 1;
      divisions = 200;
    case 'contrast':
    case 'saturation':
    case 'gamma':
      minimum = 0;
      maximum = 3;
      divisions = 150;
      format = (value) => value.toStringAsFixed(2);
  }

  return _EffectParameterSpec(
    name: name,
    label: label,
    minimum: minimum,
    maximum: maximum,
    divisions: divisions,
    fallback: fallback.toDouble(),
    format: format,
  );
}

String _parameterLabel(String name) {
  final words = name
      .replaceAllMapped(RegExp(r'([A-Z])'), (match) => ' ${match.group(1)}')
      .trim();
  return words.isEmpty
      ? 'Parameter'
      : '${words[0].toUpperCase()}${words.substring(1)}';
}

Color _categoryColor(EditorEffectType type) {
  return switch (type.category) {
    'Audio' => const Color(0xFF67E8F9),
    'Blur' => const Color(0xFF93C5FD),
    'Color' => const Color(0xFFF9A8D4),
    'Depth' => const Color(0xFFC4B5FD),
    'Lens' => const Color(0xFFFDE68A),
    _ => const Color(0xFF86EFAC),
  };
}

IconData _effectIcon(EditorEffectType type) {
  return switch (type.category) {
    'Audio' => Icons.graphic_eq_rounded,
    'Blur' => Icons.blur_on_rounded,
    'Color' => Icons.palette_outlined,
    'Depth' => Icons.layers_rounded,
    'Lens' => Icons.lens_blur_rounded,
    _ => Icons.auto_awesome_rounded,
  };
}
