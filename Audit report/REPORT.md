# CAPTIONCRAFT — PRE-PRODUCTION TECHNICAL AUDIT

Audit date: **2026-10-03**. Verdict: **HIGH RISK**. This is a defect and technical-risk audit; it contains no remediation designs or code changes.

The authoritative target is `/home/harneet/Work/Coding/App dev/CaptionCraft`, HEAD `3247d11e4369efd49c786035b8c7881b5a646b50`, **including the supplied dirty working tree**. There were already modified tracked files and untracked Linux/test files. Findings reference that current source, not only the committed revision.

**Repository preservation:** SHA-256 comparison of all 381 tracked/nonignored untracked files found no changes, additions or removals; the original Git status is byte-for-byte unchanged. See [integrity evidence](/home/harneet/CaptionCraft-audit-2026-10-03/evidence/repository-integrity.json). Generated diagnostic fixtures, tests, build output and this report are outside the repository. No fixes, dependency updates, configuration edits or commits were made.

## Audit scope and verification limits

Inspection covered editor timeline/state/history/persistence, preview/audio/clock/effects/keyframes/graph/masks/tracking, export and FFmpeg graphs, native lifecycle/IPC, import/download runtime and Discover, filesystem/asset-pack flows, account/cloud contracts/API-key storage, active transcription, build/package configuration, dependency/import usage and tests. Important workflows were traced across UI, state, persistence, preview and export. Model/filter tests were not treated as proof of live playback or output fidelity.

The app is Flutter/Dart; the source inventory contains 122 `lib` Dart files (95,897 lines) and 78 original Dart test files. Auditing the whole repository does not establish exhaustive behavior across codecs, hardware or OS versions. Unverified areas and conditional findings are explicit below.

| Verification | Actual result | Interpretation |
|---|---|---|
| Full Flutter suite in disposable copy | **564 passed, 21 failed**, exit 1 | Recorded current suite result; not 21 independent production defects |
| Flutter analysis, no package resolution | **7 issues**, exit 1: one missing-class error, two warnings, four infos | Eyedropper warning has reproduced runtime consequence; style infos are not findings |
| Dry-run formatting check | Exit 1; six existing files would change | Validation result only; no formatting defect or change reported |
| Additional disposable state checks | **8 checks passed** (selected runs) | Tests assert observed defects plus overlap-normalization mitigation, not corrected behavior |
| Disposable eyedropper and owner-delete checks | Passed | Real file lifetime/deletion primitives demonstrated |
| Composed GIF/project glow widget repro | Duplicate-GlobalKey exception | Reproduced invalid widget ownership; release manifestation unverified |
| Real FFmpeg media/filter fixtures | Waveform fails; sample-rate timing differs; limiter invalid ranges fail; apostrophe path fails | Actual native behavior on the installed host build |
| Python media-runtime transport tests | **4 passed** | yt-dlp/certifi mocked; not a live downloader integration proof |
| Linux debug build in disposable copy | Failed on Python-header macro redefinition under warnings-as-errors | Host/toolchain-specific; Windows packaging not executed |

Runtime versions: installed **Flutter 3.47.2 / Dart 3.13.2**, host **FFmpeg n9.0.2**. CI pins **Flutter 3.41.2**; Windows FFmpegKit packaging pins **8.1.2**. Framework assertions/golden changes and the host deReverb native abort are not silently generalized to those pinned runtimes. Logs and disposable harnesses are retained in [evidence](/home/harneet/CaptionCraft-audit-2026-10-03/evidence/README.md).

Confidence labels describe evidence strength: **Confirmed** includes deterministic code-contract violations and reproduced behavior; a Confirmed code path can still have an unexecuted platform-specific scenario. **Likely** means strongly supported runtime risk needing measurement. **Potential** is reserved for conditional hypotheses. Severity reflects workflow impact, not issue-count targets.

## Individual findings

## AUDIT-001 — Drag and trim sessions overwrite concurrent edits with their starting snapshot

**File:**  
[lib/features/editor/widgets/timeline_panel.dart:1741-1777](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/widgets/timeline_panel.dart:1741>); related [lib/features/editor/providers/editor_provider.dart:232-255,321-359](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/providers/editor_provider.dart:232>).

**Function / Class / Component:**  
`_TimelinePanelState._beginClipMove`, `_moveClipById`, `_moveClip`, `_applyTimeline`; `EditorNotifier.setTimeline`, `beginTimelineGestureEdit`, `endTimelineGestureEdit`.

**Severity:**  
🔴 Critical

**Confidence:**  
Confirmed

**Category:**  
Timeline / Concurrency / Undo/Redo / Persistence

### Problem

A drag session captures the entire timeline at pointer-down and every later pointer update replaces the current document with a transformation of that original snapshot. Another edit made while the pointer gesture is active is discarded on the next movement. The gesture history contains only the initial baseline and final state, so the lost edit is not recoverable through ordinary undo/redo.

### Evidence

- `_beginClipMove` reads the current timeline and stores it in `_ClipMoveSession` at 1741-1750.
- `_moveClipById` passes `session.timeline`, `session.track` and `session.clip` to `_moveClip` on every movement at 1763-1777. It never rebases against the current provider document.
- `_moveClip` builds every next track from its `timeline` argument at 1594-1638, then `_applyTimeline` unconditionally calls `EditorNotifier.setTimeline` at 609-620.
- Edge autoscroll likewise uses the saved snapshot at 1861-1872; trim sessions follow the same model.
- `EditorNotifier.setTimeline` permits writes while `_isTimelineGestureEditing` is true (232-255), and `endTimelineGestureEdit` records the starting baseline as one history action (337-359).
- Editor keyboard handling does not reject edits during timeline gestures: `editor_screen.dart:1075-1095`. `M` reaches `_addChapterMarker` through 1158-1159. Ctrl+D/paste reach `TimelineEditorController.execute`; `canExecute` at `timeline_editor_controller.dart:174-191` has no gesture-state guard. Its cancellation callback is bound by TimelinePanel but `cancelActiveGesture` has no callers in `lib` or `test`.
- A separate background writer exists: `_generateProjectProxies` awaits work while the editor remains available, then calls `setTimeline` with current proxy metadata (`editor_screen.dart:3161-3221`). Those changes can also be erased by a subsequent move.
- The disposable widget test starts a real pointer gesture, moves a clip, adds a marker through the real notifier while the gesture is active, verifies its presence, moves the pointer again, and verifies the marker disappeared. After gesture completion, both undo and redo still omit the marker. The test passed.

### Technical Impact

Silent loss of timeline edits and background results. Concurrent paste/duplicate can lose newly inserted clips; marker changes, track settings, and media/proxy metadata can disappear. The autosave listener subsequently persists the regressed document. The user cannot recover the intermediate edit from the resulting gesture history.

### Failure / Attack Scenario

Hold/drag a clip while pressing the marker shortcut or another timeline mutation shortcut. Alternatively, begin dragging while source proxies are finishing. A later pointer update republishes the initial document plus only the drag change, dropping the other operation.

### Reproduction

Open a timeline, start and arm a clip move, move once, add a marker without releasing the pointer, move again, release, and inspect the marker list. Undo and redo do not recover it. The disposable audit test demonstrated this using the production TimelinePanel and notifier.

### Affected Systems

Timeline gestures, shortcut/controller commands, asynchronous editor tasks, autosave, undo/redo, downstream preview and export.

## AUDIT-002 — Nested project damage is silently accepted and destroys the intact recovery copy on the next save

**File:**  
[lib/features/editor/models/timeline_models.dart:18-69,1822-1828,3297-3348](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/models/timeline_models.dart:18>); [lib/shared/models/project_model.dart:403-432,545-600,740-769](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/shared/models/project_model.dart:403>).

**Function / Class / Component:**  
`_timelineModelsFromJson`, `TimelineClip.fromJson`, `EditorTimeline.fromJson`; `Project._timelineFromData`, `ProjectLocalStorage._readLatestProject`, `_writeProject`.

**Severity:**  
🟠 Major

**Confidence:**  
Confirmed

**Category:**  
Persistence / Recovery / Project Integrity / Error Handling

### Problem

Deserialization suppresses errors for nested clips, assets, tracks and other models, dropping the failed item without surfacing a degraded-load condition. Such a partially restored document is treated as a valid recovery candidate. A newer damaged JSON document takes precedence over an older intact backup; the next normal save replaces the backup with the damaged document, removing the remaining recoverable edit.

### Evidence

- `_timelineModelsFromJson` skips non-maps and catches every parser exception without a diagnostic or status result (`timeline_models.dart:54-69`). Optional nested models similarly replace damage with defaults/null (27-51).
- A clip with `endTimeMs <= startTimeMs` throws at 1822-1828; `_timelineModelsFromJson` consequently drops the clip. JSON still parses successfully and the overall Project object loads.
- `_timelineFromData` also catches a whole-timeline restoration failure and returns a legacy single-source timeline (403-432), again without reporting degradation.
- `_readLatestProject` compares timestamps among successfully returned Project objects (746-767). It has no distinction between intact and partially dropped documents.
- `_writeProject` uses that selected persisted state, writes the next snapshot, deletes the existing backup and copies the current primary file to it (567-590).
- Disposable filesystem verification wrote an intact `.json.bak` and a newer syntactically valid `.json` with one invalid nested clip. Loading chose the newer document and omitted `overlay_clip`. Saving the loaded document caused `.json.bak` to omit that clip too. The test passed.
- Existing recovery coverage in [test/project_persistence_test.dart:96](</home/harneet/Work/Coding/App dev/CaptionCraft/test/project_persistence_test.dart:96>) exercises invalid JSON/main-file recovery, not a syntactically valid document that is partially dropped by nested model parsers.

### Technical Impact

Loss of clips, assets, effects/keyframes or entire timeline contents on damaged or incompatible project input; the ordinary save flow then removes the intact recovery snapshot. Users receive an editable project rather than a warning that content was omitted. Forward schema versions are also accepted/canonicalized without a rejection path, which increases exposure to unsupported data, though the demonstrated case used a damaged current clip.

### Failure / Attack Scenario

An interrupted write, externally damaged project, synchronization anomaly, or unsupported nested value leaves valid JSON containing an invalid clip. The app opens it with missing content and the next edit/exit/autosave replaces the recovery backup.

### Reproduction

In an isolated project storage directory, put the intact project in `.json.bak`; put a newer valid-JSON version in `.json` where one clip end equals its start. `loadProject` succeeds but drops that clip. Save it and inspect `.json.bak`: the previously intact clip is no longer present. The disposable test performed these steps outside the repository.

### Affected Systems

Local project loader, backup recovery, nested model parsing, schema compatibility, autosave and editor startup.

## AUDIT-003 — Source-range trimming retimes captions from discarded media into the retained clip

**File:**  
[lib/features/editor/screens/editor_screen.dart:5352-5456,5723-5821](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/screens/editor_screen.dart:5352>).

**Function / Class / Component:**  
`_EditorScreenState._applySourceTrim`, `_openTimingSheet`.

**Severity:**  
🟠 Major

**Confidence:**  
Confirmed

**Category:**  
Timeline / Captions / Audio-video Synchronization / Cross-system Contracts

### Problem

The Timing sheet's SOURCE TRIM operation treats linked captions as if the entire clip were changing playback speed. It scales their relative timeline positions by the new duration instead of removing captions outside the retained source range and mapping the retained source timestamps. Caption text from media that has been cut out remains in the project at unrelated times.

### Evidence

- The active `RangeSlider.onChangeEnd` calls `_applySourceTrim` at 5814-5820 with the selected source in/out timestamps.
- `_applySourceTrim` sets the new `sourceStartTime`, `sourceDuration` and timeline end at 5364-5383.
- For each linked subtitle it computes `startRatio` and `endRatio` using the old timeline duration, then multiplies them by the new duration at 5403-5423. It never tests whether the caption lies in the newly retained source range and retains its text.
- It commits that timeline and synchronizes its resulting caption positions into subtitleProvider at 5453-5456.
- By contrast, timeline trim handles clip or drop linked cues against the new timeline boundary (`timeline_panel.dart:1997-2016` and corresponding end-trim logic). The two active trimming entry points disagree.
- Disposable widget verification selected a 0-10s Base clip with a linked caption at 8-9s, opened the actual Timing sheet through `dock_primary_timing` and `dock_tool_timing`, and invoked SOURCE TRIM to 0-5s. The video source duration became 5s while the removed-source caption remained at 4-4.5s. This test passed.

### Technical Impact

Caption/audio disagreement survives save/load because both caption and timeline representations are updated with wrong values. Export can produce a valid-looking file with captions belonging to material absent from the video. Trimming the source start is also affected because the new source origin is not part of caption mapping.

### Failure / Attack Scenario

Generate captions for a source clip. Use its Timing sheet to discard the latter half. Captions describing speech in that discarded half are compressed into the retained half and still rendered/exported.

### Reproduction

Create a 10s clip with a linked cue at 8-9s; SOURCE TRIM its out point to 5s. Inspect the cue: it remains with the same text at 4-4.5s rather than being excluded. This was demonstrated by the disposable widget test.

### Affected Systems

Timing sheet, linked captions, subtitleProvider, serialized project state, animated captions, preview and export.

## AUDIT-004 — Timeline caption cloning loses per-word animation timing and transcription confidence

**File:**  
[lib/features/editor/services/timeline_editor_controller.dart:91-116,216-251,265-271,705-731,919-942](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/services/timeline_editor_controller.dart:91>); [lib/features/editor/models/timeline_models.dart:1954-1980,2835-2842](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/models/timeline_models.dart:1954>); [lib/features/editor/providers/subtitle_provider.dart:137-167](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/providers/subtitle_provider.dart:137>).

**Function / Class / Component:**  
`TimelineClipboardClip`, `TimelineEditorController.copySelection`, `duplicateSelection`, `_pasteAt`, `_commit`; `TimelineClip.toSubtitleEntry`; `SubtitleNotifier.syncFromTimeline`.

**Severity:**  
🟠 Major

**Confidence:**  
Confirmed

**Category:**  
Timeline / Captions / State Contracts / Persistence / Effects

### Problem

The ordinary timeline clipboard stores only TimelineClip objects for selected captions, but TimelineClip does not carry their word timing or confidence data. Cloning assigns fresh cue IDs. Synchronization reconstructs a new SubtitleEntry with default confidence and no word timings, and can only retain metadata for IDs already in subtitleProvider. Duplicated/pasted captions therefore lose information that determines animated-caption timing.

### Evidence

- `TimelineClipboardClip` holds a clip, track ID and relative start only (91-100); the selected-clips branch of `copySelection` populates that representation (231-248).
- `_pasteAt` clones with fresh IDs at 681-731; `_commit` synchronizes using `next.subtitleEntries` (919-942).
- `TimelineClip.toSubtitleEntry` reconstructs only id, time range, text and style (1972-1980), omitting `words` and `confidenceScore`.
- `SubtitleNotifier.syncFromTimeline` retains existing word/confidence data only when `existingById[entry.id]` exists; new IDs return the incomplete entry immediately (155-166).
- Per-word timing is consumed by actual preview/export paths: `animated_subtitle_overlay.dart:152-168,236+` and `subtitle_export_service.dart:555-580,594+`. Missing timing invokes fallback staggering rather than the original speech alignment.
- A disposable model/provider/controller test duplicated an unlinked caption with deliberately uneven word timings and confidence 0.4. The duplicated cue had `words == null` and confidence 1.0. The test passed.

### Technical Impact

Copied captions animate differently from their source, and low-confidence transcription status disappears. The reduced data is the new provider state and consequently persists. Copying linked video/caption selections shares the same clone path.

### Failure / Attack Scenario

Generate a word-timed caption, then duplicate it or its linked video using timeline keyboard/menu clipboard commands. It appears visually as a copied cue but uses generic animation timing and reports default confidence.

### Reproduction

Duplicate a cue with uneven word timings and confidence below 0.5. Inspect the newly assigned cue ID in subtitleProvider: words are null and confidence is 1.0. The disposable test confirms these values.

### Affected Systems

Timeline clipboard, caption duplication/paste, animated subtitle preview/export, confidence display, project serialization.

## AUDIT-005 — The subtitle-only paste branch moves the cue but leaves words at the original absolute time

**File:**  
[lib/features/editor/services/timeline_editor_controller.dart:216-229,617-668](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/services/timeline_editor_controller.dart:216>); [lib/features/editor/screens/editor_screen.dart:1162-1167](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/screens/editor_screen.dart:1162>).

**Function / Class / Component:**  
`TimelineEditorController.copySelection`, `_pasteAt`; `_EditorScreenState._runEditorShortcut`.

**Severity:**  
🟡 Minor

**Confidence:**  
Confirmed

**Category:**  
Captions / Clipboard / Time Contracts / Playback / Export

### Problem

The subtitle-only clipboard branch moves the cue to the requested playhead but shifts its word timestamps by the cue's relative offset inside the clipboard rather than by the actual displacement. A single copied cue has offset zero, so all words stay at the old absolute timestamps.

### Evidence

- This branch is reached when editor clip selection is empty but subtitleProvider still has a selected cue (`copySelection:216-229`). It is reachable in the active editor because Escape clears editor selection only (`editor_screen.dart:1162-1167`) while the subtitle selection remains.
- `_pasteAt` computes `offset = source.startTime - _clipboard.origin`, then `nextStart = targetStart + offset` (632-637). Words add `offset` at 638-645 rather than the move from old start to new start.
- `replaceTimelineAndSubtitleEntries` restores the prepared entries, and subsequent unchanged timeline synchronization does not validate their word ranges (`editor_provider.dart:288-318`; `subtitle_provider.dart:139-154`).
- Disposable provider/controller verification selected a word-timed cue at 1-2s, cleared only editor clip selection, copied and pasted at 5s. The new cue occupied 5-6s while its word remained at 1-2s. The test passed.

### Technical Impact

The copied cue contains invalid word timing relative to its own range. Animated captions can appear already completed, absent, or fall back to different timing in preview/export. The incorrect timestamps serialize successfully.

### Failure / Attack Scenario

Select a caption, press Escape, copy the still-selected subtitle through the shared controller, and paste at a different playhead time.

### Reproduction

Copy the 1-2s single-word cue through the subtitle-only branch and paste at 5s. Verify cue start/end 5-6s and word start/end 1-2s. The disposable test demonstrated this state.

### Affected Systems

Selection synchronization, keyboard Escape, subtitle clipboard, caption animation and persistence.

## AUDIT-006 — Composed effects duplicate GlobalKey media subtrees and break preview

**File:**  
[lib/features/editor/widgets/video_preview_panel.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/widgets/video_preview_panel.dart>)

**Function / Class / Component:**  
`_VideoPreviewPanelState._applyEditorEffectStackPreview`, `_applyMaskedEffectPreview`, `_stableMediaPreviewKey`, `_buildTrackOrderedComposition`

**Severity:**  
🟠 Major

**Confidence:**  
Confirmed

**Category:**  
Preview / Effects / Reliability

### Problem

The live effect renderer places the same widget subtree into multiple branches. This is invalid when that subtree contains the stable GlobalKey used by GIF or overlay video previews. Project-level and adjustment-layer effects act on the composed canvas, which contains those keyed media widgets. A project glow on one GIF already produces a duplicate-GlobalKey exception; no large project is required.

### Evidence

- `_stableMediaPreviewKey` at lines 1728–1730 returns one GlobalKey per clip ID.
- `_TimelineGifPreview` receives that key at lines 4261–4263 for base media and 3813–3814 for overlays. `_OverlayVideoPreview` receives it at 3864–3865.
- `_applyEditorEffectStackPreview` assigns `before = effected` at 3450. Glow/bloom/cinematicGlow/flare/glare/bokeh/lightLeak/prism insert `effected` both beneath ImageFiltered and directly in a Stack at 3485–3507.
- Any intensity below .999 inserts `before` and `effected` again at 3705–3711. Masks similarly contain both original and processed branches at 3718–3750.
- `_buildTrackOrderedComposition` invokes the project stack on the complete composed subtree at 4573–4577. Adjustment effect clips invoke the same renderer on prior composed media at 4516–4519 and 4617–4621.
- Runtime reproduction `evidence/audit_globalkey_test.dart` loads a local 32×32 GIF as base media with a default project glow. `tester.takeException()` returns `FlutterError: Multiple widgets used the same GlobalKey`, naming two Transform parents. The test fails reproducibly.
- Exact proxy rendering does not prevent the initial error: composite rendering is debounced for 1200 ms at 1546 and the live tree is built immediately. Playback can defer proxy rendering indefinitely (AUDIT-010).

### Technical Impact

Broken preview for valid effects projects; widget/state ownership becomes invalid. A project can export through the FFmpeg graph while its editable live preview throws. Release behavior was not exercised; the confirmed debug/widget failure is sufficient to demonstrate that the widget tree violates Flutter's key invariant.

### Failure / Attack Scenario

Place a GIF on the base layer, then add Glow to the Project target. The effect duplicates the keyed GIF subtree as soon as the editor rebuilds. Similar duplication applies to composed masks and partial-intensity effects on canvases containing keyed GIF/video overlays.

### Reproduction

Use `evidence/audit_globalkey_test.dart` in the isolated copy with `flutter test --no-pub evidence/audit_globalkey_test.dart`. Its media fixture is `evidence/audit.gif`, generated by local FFmpeg. Alternatively, import a GIF and apply a project glow in the desktop editor.

### Affected Systems

Preview composition, project effects, adjustment-layer effects, animated image state, overlay video decoder state, editable preview versus exported output.

### Verification Needed

Exercise this workflow in packaged Windows release mode to document the exact visible failure and whether decoder ownership is lost after the proxy eventually replaces the live tree.

## AUDIT-007 — Desktop transform proxy paints at different coordinates from its hitboxes

**File:**  
[lib/features/editor/widgets/preview_transform_controls.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/widgets/preview_transform_controls.dart>)

**Function / Class / Component:**  
`_RenderPreviewInteractionSurface.performLayout`, `.hitTest`, `_PreviewTransformControlsState`

**Severity:**  
🟠 Major

**Confidence:**  
Confirmed

**Category:**  
Selection / Preview / Desktop / UI correctness

### Problem

The custom RenderProxyBox grows around its child and assigns a centered BoxParentData offset, but inherits painting and coordinate transformation that do not apply that offset. Hit testing does subtract it. The visible media/frame, pointer target, and intended transform pivot therefore disagree. The visible rotation handle can lie outside the parent region that routes pointer events.

### Evidence

- Widget lines 770–776 describe a symmetric margin; `_PreviewInteractionSurface` is used at 826–830.
- `_RenderPreviewInteractionSurface` extends `RenderProxyBox` at 886.
- `performLayout` lays out the child, expands size by hit padding, and sets child parentData.offset at 914–925. With default controls and unit scale, the intended offset is 42 px on each axis.
- `.hitTest` subtracts this offset from the incoming position at 940–946.
- The class ends at 957 and overrides neither `paint` nor `applyPaintTransform`.
- The installed Flutter `RenderProxyBoxMixin` in `/home/harneet/.cache/flutter_sdk/packages/flutter/lib/src/rendering/proxy_box.dart:135–144` has an empty applyPaintTransform and paints the child at the parent offset. It does not use BoxParentData.offset. This is framework behavior verified in the actual local SDK, not an assumption about default rendering.
- Existing [test/preview_transform_controls_test.dart:155–188](</home/harneet/Work/Coding/App dev/CaptionCraft/test/preview_transform_controls_test.dart:155>) clicks the visible rotation handle at child top minus 30 px; the executed suite gets no rotation updates and fails at 184. Ordinary body drags pass, consistent with the failure being the outlying handle/layout contract.

### Technical Impact

Unresponsive rotation handles; touch hitboxes displaced from visible content; expanded wrapper changes layout dimensions without the claimed centered painting; transformed selection geometry can differ from exported placement. This concerns functional pointer editing, not visual styling.

### Failure / Attack Scenario

Select a desktop visual layer and drag its visible rotation knob. The knob was painted above the unshifted child and receives no rotation callback, while pointer hit tests use the centered-but-unpainted offset.

### Reproduction

Run the existing rotation test, or select a visual layer on desktop and try its rotation handle. To inspect touch behavior, hit test the lower/right versus upper/left parts of the visible child while comparing actual child-relative coordinates.

### Affected Systems

Preview transform handles, selection/hit testing, touch controls in desktop mode, media/text overlay manipulation, on-canvas versus serialized/exported transform geometry.

### Verification Needed

Test the same source on CI Flutter 3.41.2 and packaged Windows to characterize all nested layout/zoom combinations. The application's paint/hit-test mismatch itself is confirmed in the installed runtime.

## AUDIT-008 — Chroma key preview removes unrelated colors that export preserves

**File:**  
[lib/features/editor/widgets/video_preview_panel.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/widgets/video_preview_panel.dart>); [lib/core/utils/timeline_preview_composite_service.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/core/utils/timeline_preview_composite_service.dart>); [lib/core/utils/timeline_export_service.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/core/utils/timeline_export_service.dart>)

**Function / Class / Component:**  
`_applyChromaKeyPreview`, `requiresRenderedEffectPreview`, export visual filter construction

**Severity:**  
🟠 Major

**Confidence:**  
Confirmed

**Category:**  
Effects / Preview / Export / Cross-system contracts

### Problem

Live chroma key calculates alpha using a one-dimensional projection of RGB onto the key color's direction. Export uses FFmpeg colorkey, which calculates a color-distance key. Unrelated colors with the same projection disappear from preview while remaining opaque in the output. Chroma key alone does not request the exact FFmpeg preview composite, so a normal one-to-three-layer project continues using this discrepant preview.

### Evidence

- `_applyChromaKeyPreview` lines 4864–4921 derives normalized RGB weights at 4870–4889 and puts them directly in the alpha row of a ColorFilter matrix at 4915–4919. The comment at 4877–4881 explicitly acknowledges that this is not a true RGB-radius key.
- Export lines 1321–1324 use `colorkey=<color>:<similarity>:0.08`.
- `TimelinePreviewCompositeService.requiresRenderedEffectPreview` lines 321–350 checks enabled visual stacks and non-neutral color adjustments, but never checks `chromaKeyEnabled`. Its decoder-count threshold at 150–155 otherwise returns no plan for ≤3 simultaneous visual sources.
- Active UI has preset key colors, a custom ColorPicker and similarity slider in `editor_screen.dart:1930–2075`; this is user reachable.
- Numerical fixture: key RGB(200,0,0), similarity .1, source orange RGB(254,108,0). The preview weights are (.5,-.25,-.25); both colors project to 100. Alpha becomes negative and clamps to transparent. Local FFmpeg on the orange fixture with `colorkey=0xc80000:0.1:0.08` produced RGBA(254,108,0,255), fully opaque.

### Technical Impact

Incorrect visual edit decisions, visible transparency differences between preview and final exports; chroma key similarity values have different meanings across two rendering systems.

### Failure / Attack Scenario

An editor keys out a selected red shade in an orange/red image or video. Preview removes some unrelated orange regions; the exported clip retains them. The user sees no exact-preview upgrade because chroma key does not trigger one.

### Reproduction

Import an orange fixture, enable chroma key, use key color RGB(200,0,0) and similarity .1, compare live preview with export. The local read-only FFmpeg reproduction used a lavfi orange source with RGBA output; no source file was changed.

### Affected Systems

Chroma controls, preview alpha, base and overlay visual media, output composition, exact-preview trigger detection.

## AUDIT-009 — Leading-edge extension changes existing effect animation and tracking timing

**File:**  
[lib/features/editor/models/editor_effect_models.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/models/editor_effect_models.dart>); [lib/features/editor/widgets/timeline_panel.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/widgets/timeline_panel.dart>); [lib/features/editor/services/timeline_editor_controller.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/services/timeline_editor_controller.dart>)

**Function / Class / Component:**  
`EditorEffect.trimmedFromStart`, `EditorEffect.trimmedToDuration`, `EditorEffectMask.trimmedFromStart`, `EditorEffectStack.splitAt`

**Severity:**  
🟠 Major

**Confidence:**  
Confirmed

**Category:**  
Timeline / Effects / Keyframes / State integrity

### Problem

Clip-relative effect automation and mask tracking do not maintain their absolute timing when a clip's start is extended earlier. The active trim path passes a negative removed duration; the effect model clamps it to zero rather than shifting existing automation/tracking times. Clip transform keyframes use a separate implementation that does shift them, so animation channels diverge after one edit. Separately, nonlinear effect keyframe segments are restarted after splitting/trimming instead of retaining their original curve portion.

### Evidence

- Leading trim paths call `clip.effectStack.trimmedFromStart(newStart-oldStart)` in timeline_panel.dart:1954–1956 and 2240–2242. Earlier start gives a negative argument. These paths can extend clips when source media before the in point exists.
- `EditorEffect.trimmedFromStart` clamps negative durations to zero at editor_effect_models.dart:870–872 and rebuilds automation around that unshifted zero boundary at 877–914.
- Mask tracking clamps the negative duration to zero and returns the unchanged mask at 585–589.
- Ordinary clip animation handles the same extension by shifting every key time in `TimelineKeyframeEditing.forNewStart`, timeline_keyframe_editing.dart:64–72. Active clip trims invoke that method separately from effect trimming.
- For nonlinear retained segments, effect boundary sampling at 881–901 retains the original interpolation enum for a shortened segment; `trimmedToDuration` does the same at 939–955. `splitAt` invokes both at 1138–1145, and active splitting invokes it at timeline_editor_controller.dart:323.
- Disposable `evidence/audit_effect_timing.dart` imports the original model and demonstrated linear radius 0@0s→80@10s: value at old 7.5s is60; after leading extension2s the same retained frame at new 9.5s is76. For persisted easeIn automation, original7.5s=45; split 5s trailing 2.5s=35.
- Current effect UI creates linear automation, so the leading-extension defect is directly UI reachable. Nonlinear effect interpolation is supported by serialized models/presets but the current effect slider does not expose easing selection; the nonlinear subcase specifically requires such persisted/model data.
- Existing `editor_effects_foundation_test.dart:91–139` only checks linear split boundary values and ID uniqueness, so it misses retained interior curve differences and extension.

### Technical Impact

Previously authored effect changes and tracked mask trajectories move to different source/timeline moments after trim extension. Transform animation and effect animation disagree. Saved state/export retain the altered timing; this is a deterministic edit-state error, not just a display issue.

### Failure / Attack Scenario

Trim a video with available preceding source frames, add blur radius keys, then extend its left edge earlier. Retained source frames now use later blur values, while transform keyframes remain at their original absolute moments. With imported/persisted eased effect automation, splitting midway changes the trailing animation trajectory as well.

### Reproduction

Run `evidence/audit_effect_timing.dart` with the isolated copy's package config, or create linear blur radius keys, move/trim the clip to have an extendable source in point, extend its leading edge and compare the same absolute timeline positions before/after.

### Affected Systems

Trimming, splitting, effect automation, tracked masks, clip/effect clock agreement, project serialization, final output, undo/redo snapshots.

## AUDIT-010 — Playback can indefinitely omit layers and use placeholder effect semantics

**File:**  
[lib/features/editor/widgets/video_preview_panel.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/widgets/video_preview_panel.dart>); [lib/core/utils/timeline_preview_composite_service.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/core/utils/timeline_preview_composite_service.dart>)

**Function / Class / Component:**  
`_renderPreviewCompositeWhenReady`, `_livePreviewDecoderClipIds`, `_buildOverlayAsset`, `_applyEditorEffectStackPreview`

**Severity:**  
🟠 Major

**Confidence:**  
Confirmed

**Category:**  
Playback / Preview / Effects / Performance correctness

### Problem

A rendered proxy is required for complete dense/effect previews, but rendering is suspended for the entire time playback is requested. During this interval the live fallback can replace the fourth and subsequent simultaneous media layer with an 'Optimizing preview…' box and reduce many effects to unrelated approximations. Pressing Play before the proxy is ready, or editing during playback, can keep this partial rendering for the complete session; it does not eventually catch up while playing.

### Evidence

- `kMaximumLivePreviewVideoDecoders` is3 in composite_service.dart:24.
- `_livePreviewDecoderClipIds` limits visible source decoders to3 at video_preview_panel.dart:1656–1692.
- `_buildOverlayAsset` excludes clips outside that set and substitutes `_buildDeferredMediaPreview` at 3806–3811 and 3861–3904. Placeholder text is at 4137–4141.
- `_renderPreviewCompositeWhenReady` lines1567–1577 reschedules every750ms and returns while `_playRequested`. `_togglePlayPause` cancels an in-flight proxy on Play at2059–2063.
- Live effect fallbacks at3604–3639 replace pixelate/mosaic/posterize/emboss/edge/halftone/comic/sketch/stylized/sharpen/chromaticAberration/rgbSplit with the same contrast-like ColorFilter matrix. Pixel size, posterization levels, and chromatic shift are not represented by that matrix. Lens/fisheye/warp/ripple/wave all become a small uniform scale at3578–3585. Noise/grain becomes a white translucent cover at3512–3520.
- Final export uses actual pixelize/lutrgb/convolution/edgedetect/chromashift/lenscorrection/rotate filters in timeline_export_service.dart:3953–4000; the exact proxy uses the same graph via composite_service.dart:410–421.
- All enabled visual stack effects trigger `requiresRenderedEffectPreview` at321–350, proving the exact path exists; its playback scheduling leaves the approximation as the only active result during this sequence.

### Technical Impact

Incomplete multi-layer playback, preview/export differences that persist throughout playback, effects with visually unrelated parameters during rapid edits. A visible optimizing placeholder is a truthful loading indicator, but the job cannot progress until the user stops playing. This is a limitation of actual playback correctness, not an invented frame-rate benchmark.

### Failure / Attack Scenario

Import a base clip and3 video overlays, start playback immediately, and keep playback active. One layer remains a placeholder until playback is paused and the proxy finishes. Alternatively change Pixelate size during playback: live preview shows a contrast change while final export pixelates.

### Reproduction

Create4 simultaneous source decoders, press Play before the1.2-second proxy debounce, keep playing. Compare the missing layer and effect parameters with a completed proxy/final export. Static scheduling and placeholder behavior are confirmed; the exact latency of native decoding/rendering needs platform runtime measurement.

### Affected Systems

Dense overlapping media, GIFs/video overlays, effects editing during playback, proxy jobs, preview fidelity, effect controls versus render graph.

### Verification Needed

Measure paused time required to obtain a proxy for medium/large projects on packaged Windows; verify layer restoration after pause and compare representative effects frame by frame.

## AUDIT-011 — Mask tracking completion overwrites newer user edits with an old snapshot

**File:**  
[lib/features/editor/widgets/effect_stack_editor_sheet.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/widgets/effect_stack_editor_sheet.dart>); [lib/core/utils/mask_tracking_service.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/core/utils/mask_tracking_service.dart>)

**Function / Class / Component:**  
`_trackMaskForward`, `_updateMask`, `MaskTrackingService.trackForward`

**Severity:**  
🟠 Major

**Confidence:**  
Confirmed

**Category:**  
Concurrency / Effects / Background jobs / State integrity

### Problem

Tracking captures a mask and clip before asynchronous work, then replaces the current mask with that snapshot plus tracking samples. The rest of the mask controls remain active while tracking runs. A user can change mask bounds, feather, shape, inversion or clear tracking in the interim, and completion reinstates the old values. There is no comparison against the current clip/effect revision or rebase after timing edits. Closing the sheet drops the result while the unowned native jobs continue running.

### Evidence

- `_trackMaskForward` captures `effect.mask` at817 and the current timeline/clip at823–827. `_trackingEffectIds` records only an effect ID at879.
- The tracking button is disabled for this ID at686–697, but mask controls' onChanged handlers remain enabled at572–679 and755.
- Native probing/template generation/tracking are awaited at881–891. On return only `mounted` is checked at892.
- The update at893–902 uses the captured `mask` and `trackingMask`; `_updateMask` at812–814 ignores the current mask and replaces it wholesale. `_updateEffect` resolves `_target` at completion at805–807, so switching targets also loses the result instead of applying to the captured owner.
- `EditorNotifier.updateEffect` does verify the effect ID still exists at editor_provider.dart:709–710; removed effects are not resurrected. This mitigation limits the finding to edits/timing/target changes on existing resources.
- `MaskTrackingService.trackForward` uses awaited FFmpeg sessions at mask_tracking_service.dart:75–86 and109–120 without cancellation handle/timeout; the sheet has no disposal cancellation. Temporary cleanup is present at191–199 and runs after work completes, so do not claim normal finished jobs leak their files.

### Technical Impact

Recent mask edits disappear when the job completes; results can describe old source/clip timing. Tracking jobs survive UI closure and consume native resources until completion/failure. Repeated reopening can start concurrent jobs outside the prior sheet's `_trackingEffectIds` set.

### Failure / Attack Scenario

Start tracking a long clip, change mask feather or inversion while it runs, and wait. Completion restores the old feather/inversion. Trim/speed-change the underlying clip while a track job owns the old source window and the returned samples are applied without validating that window. Close/reopen the sheet and trigger tracking again to create competing jobs.

### Reproduction

Use an available native FFmpeg backend and a long moving-object fixture, start Track Forward, edit mask parameters before completion, and inspect the resulting mask JSON. The precise competing writes are demonstrated by the captured-value replacement in code; native time-to-completion was not measured here.

### Affected Systems

Mask UI, tracking native jobs, timeline/source timing, project state, effect undo snapshots, temporary processing ownership.

### Verification Needed

Run the concurrent edit/track and close/reopen/track scenarios on Windows with a real FFmpeg bridge; verify which edits disappear and how long jobs persist after closing the sheet.

## AUDIT-012 — Live edits repeatedly rebuild document-wide snapshots and quadratic preview plans

**File:**  
[lib/features/editor/widgets/timeline_panel.dart:433-460,587-621,1594-1638](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/widgets/timeline_panel.dart:433>); [lib/features/editor/screens/editor_screen.dart:1432-1435,3792-3803,3862-3884](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/screens/editor_screen.dart:1432>); [lib/features/editor/models/timeline_models.dart:2473-2482,3247-3271,3887-3966](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/models/timeline_models.dart:2473>); [lib/features/editor/services/timeline_snapping.dart:24-64](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/services/timeline_snapping.dart:24>).

**Function / Class / Component:**  
`_TimelinePanelState._moveClip`, `_applyTimeline`, `_timelineForBuild`, `_ensureRenderIndex`; `_EditorScreenState._captureProjectSnapshot`; `TimelineTrack.hasOverlappingClips`, `_canonicalizeTimelineTracks`; `TimelineSnapIndex.fromTimeline`.

**Severity:**  
🟠 Major

**Confidence:**  
Likely

**Category:**  
Performance / Timeline / State Architecture

### Problem

Dragging one clip repeatedly allocates and traverses the complete timeline, sorts all lanes for overlap checks, canonicalizes/clones every clip for the cached project snapshot, then repeats canonicalization for timeline rendering and rebuilds the global snap index. Horizontal/vertical culling bounds mounted widgets but does not bound this per-edit model work by the visible window.

Each distinct immutable timeline published during a live gesture triggers complete audio-plan construction on the Flutter UI isolate, even when only a visual transform changed and the audio fingerprint ultimately stays equal. Asset lookups repeatedly scan the entire asset list. With one asset per clip the planning path has quadratic lookup growth, plus synchronous file-stat work, project-wide JSON and hash computation per pointer update. The1.2-second visual proxy debounce does not defer these planning costs.

### Evidence

- `_moveClip` maps all tracks/clips at 1594-1638. `_applyTimeline` checks all-lane overlaps before setTimeline (609-617); `setTimeline` checks them again through `withoutTrackOverlaps` (editor_provider.dart:232-233).
- `TimelineTrack.hasOverlappingClips` allocates/sorts its entire clip list on each access (2473-2482).
- Every timeline update triggers the editor save listener at 1432-1435. Debouncing delays disk writes, but `_scheduleProjectSave` captures the complete Project immediately (3792-3803).
- That capture calls `mergeSubtitleEntries` (3862-3884). `mergeSubtitleEntries` canonicalizes all tracks before and after merging (3247-3271). `_canonicalizeTimelineTracks` copies every clip at 3897-3907 and again at 3957-3964, allocates fresh lists/tracks, and sorts them.
- TimelinePanel merges the document again for rendering at 587-605. A new timeline identity causes `_ensureRenderIndex` to sort all lanes, build all clip selections/marker lists and reconstruct the entire snap index (433-460), which enumerates and sorts all clip-keyframe targets (`timeline_snapping.dart:24-64`).
- Viewport culling is real at TimelinePanel 3233-3297, and tests check that only a window of a 1,000-clip timeline mounts. Those tests do not measure repeated edit costs for that document.

Additional preview planning evidence:

- Preview watches the complete editor state at video_preview_panel.dart:4998 and invokes both planners at5003–5015.
- `_ensurePreviewAudioMixPlan` accepts `isTimelineGestureEditing` at1069–1073 but never consults it. Its early return at1079 also requires identical timeline identity, so live gesture objects bypass it even when editRevision remains unchanged.
- Audio buildPlan walks clips, resolves assets and has-audio metadata at audio_service.dart:125–172, sorts selected items at185–192, resolves scoped effect stacks and serializes volume keys at225–303, then JSON-encodes and hashes at304–310. Source versions use statSync at 498–504.
- `assetForClip` linearly scans assets at timeline_models.dart:2990–2996; `clipHasAudio` calls it again at3001–3005. Audio planning uses both for video clips. MaximumConcurrentVisualDecoders also calls it inside the clip loop at composite_service.dart:95–112.
- Visual gestures have a short-circuit for composite construction at video_preview_panel.dart:1461–1467; no corresponding audio short-circuit exists. This prevents incorrectly attributing full composite serialization to every transform gesture, but leaves its repeated decoder-count scan and the audio work.
- Active effect-slider gesture updates invoke notifier onChange per sample at effect_stack_editor_sheet.dart:520–537 and group history via790–795.

### Technical Impact

Likely allocation/garbage-collection pressure and input latency as total clip and keyframe counts grow. Cost is at least full-document traversal plus repeated per-lane and global target sorting on each edit; no measured FPS/latency or crash claim is made. Existing 100-snapshot editor history retains many of these full changed documents (`editor_provider.dart:145-156,1915-1941`), but media blobs are not copied into those snapshots.

A likely large-project drag/trim/slider latency cliff; shared-clock/video follow-up updates contend with planning on the same UI isolate. Synchronous stat calls are sensitive to slow/removable/network-backed filesystems. The code cost and complexity are confirmed; responsiveness and frame-time impact require measurement, so this finding remains Likely.

### Failure / Attack Scenario

A large project has hundreds of clips or dense keyframes, most offscreen. Rapid dragging or edge-autoscrolling one visible clip performs repeated full-document work on the UI isolate regardless of the small number of visible widgets.

### Reproduction

Profile repeated drag/trim updates in projects of increasing total clip/keyframe counts while holding the visible window fixed. Compare allocations and UI-isolate frame work. Static code confirms scaling structure; actual performance impact remains unmeasured.

### Affected Systems

Timeline rendering/snapping, document snapshots, autosave preparation, provider listeners, undo memory, preview rebuild scheduling. Preview/audio plan construction, asset indexing, synchronous media metadata access.

### Verification Needed

Profile 10-30, 50-100 and several hundred clips with dense keyframes; measure pointer-update allocations, CPU/frame time, GC and history retention. Include edge autoscroll and ongoing playback. Do not infer benchmark values from these source paths.

## AUDIT-013 — Existing graph keys and Bézier handles cannot be individually selected by keyboard

**File:**  
[lib/features/editor/widgets/keyframe_graph_editor.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/widgets/keyframe_graph_editor.dart>)

**Function / Class / Component:**  
`KeyframeGraphEditor`, `_KeyframeGraphPainter`, graph GestureDetector

**Severity:**  
🟡 Minor

**Confidence:**  
Confirmed

**Category:**  
Accessibility / Keyframes / Graph editing

### Problem

The graph exposes arbitrary existing keyframes and Bézier handles only through pointer hit testing. Buttons support adding at the playhead, selecting all, and numeric editing, but there is no keyboard-focusable per-key/per-handle target or keyboard route for choosing an arbitrary existing keyframe. A keyboard user cannot reliably edit one existing key or select a curve handle in a multi-key channel.

### Evidence

- Canvas at1073–1100 is a GestureDetector handling tap/double-tap/pan with CustomPaint. Existing-frame/handle hit testing is at385–409; there is no Focus, Shortcuts, Actions, onKeyEvent, Semantics builder or semantics targets anywhere in the graph file.
- 'All' and Numeric buttons do exist at969–1002. Numeric is disabled until selected is non-null. All selects every frame; it is not a per-key picker. This limits the claim to arbitrary individual selection/handle editing, not a blanket assertion that all graph controls are inaccessible.
- The graph exports its selection to `_selectedKeyframeId` only through its pointer or button methods; no alternative list of existing keys is present in the graph sheet in editor_screen.dart:2540–2617.

### Technical Impact

A keyboard-only editing path is incomplete for individual existing animation keys/handles. Painted keyframe points lack individual screen-reader semantics.

### Failure / Attack Scenario

Open a clip with several keys, navigate the graph controls using Tab and try selecting and editing only the middle key or a custom Bézier handle without a pointer.

### Reproduction

Use keyboard navigation in the graph sheet; try individual existing key/handle selection. Add/All/Numeric remain available as partial operations.

### Affected Systems

Graph editor selection, curve handle manipulation, keyboard access, screen-reader identification.

## AUDIT-014 — Native audio waveforms fail and the timeline presents fabricated amplitudes

**File:**
[lib/core/utils/timeline_waveform_cache.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/core/utils/timeline_waveform_cache.dart>); [lib/features/editor/widgets/timeline_panel.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/widgets/timeline_panel.dart>).

**Function / Class / Component:**
`TimelineWaveformCache._generate`, `_enqueue`; `_CachedTimelineWaveformState._load/build`; `_WaveformPainter.paint`.

**Severity:**
🟠 Major

**Confidence:**
Confirmed

**Category:**
Audio / Timeline / Media-FFmpeg / UI correctness / Testing

### Problem

The active native waveform command maps a source audio stream directly into an image output in addition to the unlabelled `showwavespic` video output. Image2/PNG has no audio encoder, so FFmpeg rejects ordinary valid audio files. The UI silently replaces failed/missing waveforms with plausible random amplitudes seeded by the clip ID, without identifying them as unavailable or synthetic.

### Evidence

- `timeline_waveform_cache.dart:227–242`: arguments contain `-map 0:a:$audioStreamIndex`, unlabelled `-filter_complex showwavespic=...`, `-frames:v 1`, and a `.png` output. Explicit audio mapping still requests an audio output stream alongside the generated picture.
- `timeline_waveform_cache.dart:243`: return code failure becomes `false`; `_enqueue:143–148` becomes `''`, without surfacing native diagnostics.
- `timeline_panel.dart:5710–5716`: the actual widget requests this cache. It also never passes the clip's selected source audio stream, leaving the cache argument at default stream 0.
- `timeline_panel.dart:5725–5745`: null, empty or image load failure all choose the fallback.
- `timeline_panel.dart:5764–5774`: fallback amplitude is generated by an integer pseudo-random formula from `clip.id.hashCode`; it reads no audio samples.
- [test/timeline_waveform_cache_test.dart:46–64,99–118,157–175](</home/harneet/Work/Coding/App dev/CaptionCraft/test/timeline_waveform_cache_test.dart:46>): tests inject a generator that writes arbitrary bytes and returns true; none executes the real native graph or verifies that output pixels represent the source.

### Technical Impact

Real waveform data is absent from ordinary audio editing, while the visible UI gives a false source-amplitude representation. Source-stream selection cannot update this representation. Native failures are hidden.

### Failure / Attack Scenario

Import a WAV, MP3 or a video carrying audio and expose its timeline waveform. The waveform job fails; the timeline displays a pattern independent of the source, misleading trim/silence decisions.

### Reproduction

An isolated valid 1 s mono 44.1 kHz WAV was passed to the exact current argument arrangement: `-ss 0 -t 1 -i source.wav -map 0:a:0 -filter_complex showwavespic=s=320x80:colors=white -frames:v 1 wave.png`. FFmpeg exited 8; no output file was created. Diagnostic: `Automatic encoder selection failed ... Default encoder for format image2 (codec none) ... Error selecting an encoder`.

### Affected Systems

Timeline audio UI, native waveform queue/cache, selected-stream audio controls, cache tests.

## AUDIT-015 — Pitch and non-preserving stretch silently change timing for non-48 kHz sources

**File:**
[lib/core/utils/timeline_export_service.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/core/utils/timeline_export_service.dart>).

**Function / Class / Component:**
`_appendAudioMixFilters`, `_timeStretchFilters`, `_pitchShiftFilters`.

**Severity:**
🟠 Major

**Confidence:**
Confirmed

**Category:**
Audio / Export / Playback / Cross-system contracts

### Problem

Audio-mix pitch adjustment and stretch with preservePitch disabled assume the input has already been converted to 48 kHz. Their `asetrate=48000*ratio` runs before the graph's sample-rate conversion. A 44.1/32/96 kHz source is thus reinterpreted at the wrong baseline, adding an unintended pitch and speed change. Padding then conceals shortened audio behind a valid full-duration output.

### Evidence

- `timeline_export_service.dart:1550–1559`: `_timeStretchFilters(mix.timeStretch,preservePitch:...)` and `_pitchShiftFilters(mix.pitchSemitones)` precede clip-duration trim.
- `timeline_export_service.dart:1560–1564`: `aformat=sample_rates=48000:channel_layouts=stereo` is appended only after those operations.
- `timeline_export_service.dart:4303–4310`: non-preserving stretch uses `asetrate=48000*rate,aresample=48000`.
- `timeline_export_service.dart:4313–4320`: pitch uses `asetrate=48000*ratio,aresample=48000,atempo=1/ratio`.
- `timeline_export_service.dart:1605–1608`: delay, apad and timeline-duration trim make a shortened result look structurally valid.
- Active controls: `editor_screen.dart:13124–13153` exposes Pitch, Time stretch and Preserve pitch; `_updateSelectedClipAudioMix:9782–9784,9867–9870` stores these values.
- `buildPreviewAudioMixArguments:538–590` uses `_appendAudioMixFilters`, so the rendered audio preview has the same incorrect source-rate interpretation.

### Technical Impact

Pitch differs from the requested semitone adjustment; audible events occur earlier/later than clip timing; non-48 kHz tracks drift against video and other tracks; exports remain valid and can pass current validation.

### Failure / Attack Scenario

Import a common 44.1 kHz audio track, set Pitch to +2 semitones, then play/export. The audio runs at an additional 48,000/44,100 ratio rather than preserving duration. A 32 kHz source is affected more severely.

### Reproduction

Real FFmpeg used a 4 s synthetic sine and the current +2 semitone filter sequence (`asetrate=48000*1.122462,aresample=48000,atempo=0.890899,atrim=duration=4,aformat=sample_rates=48000:channel_layouts=stereo`). All executions exited 0. Measured WAV output durations were 3.67175 s for 44.1 kHz input, 2.66252 s for 32 kHz input, and 3.99608 s for 48 kHz input. The small 48 kHz difference is the atempo boundary; the large rate-dependent differences are the defect. Tests measure fixtures, not a claimed application throughput benchmark.

### Affected Systems

Clip audio inspector, rendered preview audio bus, embedded/detached/imported audio, audio meter graph, timeline export.

## AUDIT-016 — Limiter attack values accepted by the inspector are rejected by FFmpeg

**File:**
[lib/features/editor/widgets/effect_stack_editor_sheet.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/widgets/effect_stack_editor_sheet.dart>); [lib/core/utils/timeline_export_service.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/core/utils/timeline_export_service.dart>).

**Function / Class / Component:**
`_parameterSpec`; `_audioEffectFilters`.

**Severity:**
🟠 Major

**Confidence:**
Confirmed

**Category:**
Effects / Audio / Export / Contracts

### Problem

The generic Attack parameter slider permits 0.1–500 ms for a Limiter. The export/audio-preview graph forwards these values to `alimiter`, whose allowed attack interval is 0.1–80 ms. A substantial portion of an active control's range produces an invalid graph.

### Evidence

- `effect_stack_editor_sheet.dart:1883–1887`: generic attack bounds 0.1–500 ms.
- `editor_effect_models.dart:295`: Limiter defaults include an `attack` parameter, so this generic parameter spec applies to the active effect.
- `timeline_export_service.dart:2328–2331`: Limiter passes `attack` clamped to 0.01–2000, retaining UI values above 80.
- The same audio effects graph runs in rendered preview and final export.

### Technical Impact

Limiter settings that the UI explicitly allows break rendering. Playback's generated audio bus can fail; export fails rather than producing the requested composition.

### Failure / Attack Scenario

Add Limiter to a clip/track/master effect stack, move Attack above 80 ms, then preview/export.

### Reproduction

A real valid sine source with `alimiter=limit=0.891251:attack=100:release=50` exited 222, with `Value 100.000000 for parameter 'attack' out of range [0.1 - 80]`. Attack 500 had the same result. Attack 5 and 80 exited 0. The native filter's `-h filter=alimiter` also reports the 0.1–80 bounds.

### Affected Systems

Effect-stack inspector, audio preview mix, clip/track/bus/master limiters, final export.

## AUDIT-017 — Cancelling before FFmpeg starts does not cancel a local-media export

**File:**
[lib/core/utils/timeline_export_service.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/core/utils/timeline_export_service.dart>); [lib/features/editor/screens/export_video_screen.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/screens/export_video_screen.dart>).

**Function / Class / Component:**
`TimelineExportService.cancelActiveExport/export/_execute`; `_ExportVideoScreenState._cancelExport`.

**Severity:**
🟠 Major

**Confidence:**
Confirmed

**Category:**
Export / Background jobs / Cancellation / UI correctness

### Problem

Export cancellation has no persistent operation cancellation state checked by local-media preparation or before starting FFmpeg. It cancels the download token and currently running FFmpeg sessions. With all sources local, a cancel action during probe/storage/font preparation has no future effect: export proceeds to start the renderer after the cancel call completes. The UI waits for the entire export while claiming it is stopping.

### Evidence

- `timeline_export_service.dart:115–121`: cancellation only cancels `_activeDownloadCancelToken` and calls global `FFmpegService.cancelAll()`.
- `timeline_export_service.dart:174–188,232–281`: local resolution/probing await several operations; `_sourcePathForClip:823–827` returns a local file without checking the token.
- `timeline_export_service.dart:291–307`: subtitle preflight and font preparation continue without cancellation checks.
- `timeline_export_service.dart:325–333,4373–4386`: `_execute` starts FFmpeg with no cancellation check.
- `export_video_screen.dart:218–225`: UI sets `_isCancelling`, invokes cancellation, and awaits `_activeExportTask`.
- Post-render success at `export_video_screen.dart:194–205` does not check `_isCancelling`; the task can report success after a stop request.

### Technical Impact

Stop/back/window-close can remain blocked for a full render; cancelled exports can still run to completion; job ownership does not cover pre-render stages or probes. A stuck probe also lacks an application operation timeout here.

### Failure / Attack Scenario

Start export with many local files or first-time caption font extraction. Press Stop while the stage is Checking media/Resolving media. No export render session exists to cancel; the asynchronous preparation resumes and starts it afterwards.

### Reproduction

The code path is deterministic for cancel occurring between local preparation awaits and `_execute`. Runtime reproduction needs a desktop-native session with sufficiently slow local probing/font preparation to click the current UI in that interval.

### Affected Systems

Export progress route, local media probes, subtitle/font preflight, desktop close coordination.

### Verification Needed

Instrument or observe the real native run when Stop is pressed before Rendering timeline. Verify that no renderer starts after the request and how long Stop/window close waits. No repository instrumentation was added in this audit.

## AUDIT-018 — Export/transcription cancellation and progress are owned globally across unrelated FFmpeg jobs

**File:**
[lib/core/utils/ffmpeg_service.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/core/utils/ffmpeg_service.dart>); [lib/core/utils/timeline_export_service.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/core/utils/timeline_export_service.dart>); [lib/features/home/providers/transcription_pipeline.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/home/providers/transcription_pipeline.dart>).

**Function / Class / Component:**
`FFmpegService.cancelAll/extractAudio`; `TimelineExportService.cancelActiveExport/_execute`; `TranscriptionPipeline.cancel`.

**Severity:**
🟠 Major

**Confidence:**
Confirmed

**Category:**
Concurrency / Native / Background jobs / Export / Diagnostics

### Problem

Stopping one export or transcription sends FFmpegKit's no-session cancellation to all concurrently running FFmpeg jobs. Progress callbacks are likewise installed as process-global callbacks and accept statistics from every session, so unrelated work can change the visible progress and the last caller replaces another operation's callback. The global callback is never cleared after completion.

### Evidence

- `ffmpeg_service.dart:569–571`: no session ID is provided to `FFmpegKit.cancel()`.
- `timeline_export_service.dart:115–121` and `transcription_pipeline.dart:247–252` invoke it for local user cancellation.
- `timeline_export_service.dart:4380–4384` installs a global statistics callback without matching `statistics.getSessionId()` to the export.
- `ffmpeg_service.dart:54–58` independently overwrites the global callback for transcription extraction.
- No application calls to clear this callback were found. Resolved FFmpegKit `enableStatisticsCallback` stores a global callback in the factory, so it also retains the last operation/screen closure after disposal.
- Other active native work includes `FfmpegYoutubeMuxRunner.mux:youtube_download_service.dart:98–111`, proxy generation, waveform jobs, mask tracking, and audio-preview rendering.
- Download facade/provider is a persistent `Provider`, not autoDispose (`discover_provider.dart:317–331`); it keeps jobs alive when the Discover sheet closes. Export route entry `editor_screen.dart:3411–3435` contains no global worker quiescence.
- Resolved native FFmpegKit implementations explicitly route no-ID cancel to native cancel-all and ID cancel to the session-specific API. This is not mitigated by the package.

### Technical Impact

An unrelated download's mux, tracking job, preview composite or proxy generation can fail because the user cancels export. Progress can jump/backtrack based on another media duration. A disposed export/project snapshot can remain retained by the global callback until another caller replaces it.

### Failure / Attack Scenario

Start a YouTube split-stream download in Discover, return to the editor while its mux is running, start then cancel an export. The download's FFmpeg session is cancelled too even though its manager never received the user's cancellation request. Likewise start source proxies then cancel transcription/export.

### Reproduction

Observe simultaneous native session IDs for a mux/proxy and export. Cancel export and check both return codes and download state. Global cancel behavior is confirmed from the invoked API/package implementation; exact simultaneous desktop UX timing was not performed in this headless pass.

### Affected Systems

Export, transcription, Discover muxes, proxy generation, preview audio/composite, waveforms, mask tracking, progress diagnostics.

## AUDIT-019 — Linux launch cannot reach the editor, and desktop integration remains incomplete

**File:**  
[lib/main.dart:21–60](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/main.dart:21>); [lib/firebase_options.dart:39–54](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/firebase_options.dart:39>); `pubspec.yaml:14–18`; [lib/core/utils/desktop_window_close_service.dart:22–30](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/core/utils/desktop_window_close_service.dart:22>); [linux/runner/my_application.cc:23–79,111–117](</home/harneet/Work/Coding/App dev/CaptionCraft/linux/runner/my_application.cc:23>).

**Function / Class / Component:**  
`main`, `DefaultFirebaseOptions.currentPlatform`, `DesktopWindowCloseService.initialize`, Linux `my_application_activate` / `my_application_shutdown`.

**Severity:**  
🟠 Major

**Confidence:**  
Confirmed

**Category:**  
Native / Cross-platform / Build / Playback / Persistence

### Problem

The repository contains a Linux runner, but ordinary Linux startup reaches unconfigured Firebase options and selects the startup-failure screen. The Windows local-desktop fallback excludes Linux. The package set also has no Linux video_player backend. Window-close coordination is explicitly Windows-only, so even a custom launch that reaches the editor lacks its native save/export close handshake.

### Evidence

- `main.dart:21–30` selects localDesktop only for Windows. Other platforms enter Firebase initialization at 31–33; the failure becomes startupFailure at 51–60.
- `firebase_options.dart:48–54` throws UnsupportedError for Linux. [lib/app.dart:25–31](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/app.dart:25>) renders the startup failure route for that launch mode.
- `pubspec.yaml:14–18` declares video_player plus video_player_win. No Linux video-player implementation or application VideoPlayerPlatform override was found. Linux generated registration has no video-player backend.
- `DesktopWindowCloseService.initialize:22–30` returns on every non-Windows target. Linux runner window creation/shutdown has no close-request callback into editor/export registered handlers. The Windows runner does contain the handshake.
- The isolated Linux build also failed on this host in serious_python's Python headers: `_POSIX_C_SOURCE` and `_XOPEN_SOURCE` macro redefinitions treated as errors. This is a separate environment-specific build observation, not proof that every Linux toolchain fails.

### Technical Impact

The current standard Linux app cannot open editing workflows. Native media playback remains unavailable if startup is bypassed. Conditional on a custom/changed startup reaching the editor, title-bar close bypasses save and export cancellation safeguards; that conditional lost-work scenario was not exercised.

### Failure / Attack Scenario

Launch the current app on Linux: initialization produces the startup-failure route. A test/custom embedding that launches the editor directly then attempts playback or native window close encounters the additional platform gaps.

### Reproduction

Trace normal main on TargetPlatform.linux through currentPlatform and startupFailure. A full desktop reproduction was blocked by the recorded host Linux build error. The platform gating and missing player registration are directly visible in the current configuration.

### Affected Systems

Linux startup, native video/audio preview, application close, autosave barrier, export/background task lifecycle.

### Verification Needed

Run the packaged Linux build under its intended toolchain, then independently verify media-player availability and close routing in any supported local-editor launch. MacOS also has unconfigured Firebase and no Windows local fallback; its packaging/playback was not executed here.

## AUDIT-020 — FFmpeg filter-path escaping mishandles apostrophes in persistent parent directories

**File:**
[lib/core/utils/timeline_export_service.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/core/utils/timeline_export_service.dart>); [lib/core/utils/caption_font_service.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/core/utils/caption_font_service.dart>).

**Function / Class / Component:**
`_escapeFilterPath`; `_editorEffectFilters` LUT case; ASS filter construction; `CaptionFontService._prepare`.

**Severity:**
🟡 Minor

**Confidence:**
Confirmed

**Category:**
Media-FFmpeg / Export / Filesystem / Cross-platform

### Problem

Apostrophes are escaped only once and then inserted inside single-quoted filter option strings. FFmpeg's multiple tokenization layers remove the quote from the resolved path. The app sanitizes imported basenames, but it does not control Documents/Application Support parent paths, which may contain an apostrophe (such as a Windows user named O'Brien).

### Evidence

- `timeline_export_service.dart:4458–4464`: replaces apostrophe with one backslash plus apostrophe.
- `timeline_export_service.dart:4057–4060`: uses the resulting path in `lut3d=file='...'`.
- `timeline_export_service.dart:1443–1450`: uses the same escaping for ASS filename and fontsdir.
- `caption_font_service.dart:138–146`: fonts live under Application Support, retaining its parent path characters.
- LUT chooser copies through `MediaImportService.persistFile` (`effect_stack_editor_sheet.dart:942`), whose `_safeFileName:media_import_service.dart:134–146` replaces apostrophes in the basename. Therefore merely selecting a LUT named O'Brien.cube does NOT demonstrate ordinary app reachability; the realistic trigger is an apostrophe-containing parent directory or restored/pre-existing asset path.

### Technical Impact

LUT loading fails; captions/font paths can resolve incorrectly on affected accounts. A valid source/path is reported missing by the native renderer. No shell execution is involved and no command-injection vulnerability is claimed.

### Failure / Attack Scenario

Run under a supported account with an apostrophe in the Documents/Application Support path, import a LUT, and export with that LUT. The filename is safe but its directory path is still affected.

### Reproduction

An isolated real identity LUT at a path containing O'Brien was used with the exact current escaping. FFmpeg attempted OBrien, returned 254, and reported No such file or directory. Identical LUTs at normal and comma-containing filenames exited 0. Full affected Windows-account reproduction remains unperformed.

### Affected Systems

LUT export/optimized preview, ASS caption rendering/font resolution, affected platform paths.

## AUDIT-021 — Frame eyedropper deletes its image before the sampling dialog loads it

**File:**  
[lib/features/editor/widgets/advanced_color_controls.dart:1173–1204,1230–1236](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/widgets/advanced_color_controls.dart:1173>); [lib/features/editor/screens/editor_screen.dart:6392,6438](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/screens/editor_screen.dart:6392>).

**Function / Class / Component:**  
`pickFrameReferenceColor`, `_FrameReferenceDialogState.initState` / `_load`.

**Severity:**  
🟠 Major

**Confidence:**  
Confirmed

**Category:**  
Effects / UI correctness / Filesystem / Async lifecycle

### Problem

The frame picker returns showDialog's pending Future from inside a try/finally. The finally block deletes the extracted frame before the dialog is built and reads it. Dialog loading is fire-and-forget and does not catch a missing-file error.

### Evidence

- Frame extraction is awaited at 1181–1184. The dialog Future is returned without await at 1187–1195.
- Finally deletes the frame at 1196–1200 while the modal Future is still pending.
- The dialog starts `_load()` without awaiting/handling its failure at 1230; `_load` opens that path at 1236.
- Both white-balance sampling and qualifier color sampling call this function from active editor controls at 6392 and 6438.
- Analyzer reports `unawaited_return_in_try_block` at 1187.
- Disposable widget/native-stub verification created a real PNG, invoked the production function, and verified the PNG was deleted before the first dialog frame while the result remained pending. The test passed; see `evidence/eyedropper-verification.log` and `evidence/audit_eyedropper_test.dart`.

### Technical Impact

White-balance and qualifier eyedroppers can remain blank/loading and emit an unhandled filesystem error instead of accepting a color. A successful native extraction does not imply a usable sampling workflow.

### Failure / Attack Scenario

Select a clip and request a frame-based white-balance or chroma/qualifier sample. Extraction succeeds, cleanup removes its file, and the dialog subsequently attempts to load the removed path.

### Reproduction

Invoke the active eyedropper, then allow the dialog to build. The isolated harness demonstrated the incorrect lifetime without changing production code.

### Affected Systems

Advanced color controls, neutral-color white balance, qualifier sampling, temporary frame lifetime, dialog error handling.

## AUDIT-022 — Local project deletion does not authorize the owner of an ID-derived file

**File:**  
[lib/shared/models/project_model.dart:535–541,667–695](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/shared/models/project_model.dart:535>); [lib/features/home/screens/home_screen.dart:142–155,214–224,292–302,1005–1040,1883–1891](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/home/screens/home_screen.dart:142>); [lib/core/utils/firebase_service.dart:241](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/core/utils/firebase_service.dart:241>); `firestore.rules:48–55`.

**Function / Class / Component:**  
`ProjectLocalStorage.deleteProject`, `HomeScreen._reconcileProjectCopies` / `_confirmDelete`, cloud project loading.

**Severity:**  
🟠 Major

**Confidence:**  
Confirmed

**Category:**  
Security / Filesystem / Persistence / Account isolation

### Problem

Local project files share an ID-based directory across accounts. Delete removes the primary, temporary and backup files without checking the stored project's owner. The provided ownerUid is used only for the deletion marker. Save rejects an owner collision; delete bypasses that authorization invariant.

### Evidence

- Managed paths are derived from project ID under a shared app documents root at `project_model.dart:535–541`.
- `deleteProject:680–687` deletes ID-derived .json/.tmp/.bak files without loading their owner. The current UID is only used afterward at 692–693.
- Home delete passes the active account UID at 1032–1035 but supplies no additional owner validation.
- Firestore rules restrict each account's cloud collection and owner field, but permit a known project ID in another owner's own collection. Cloud loading uses doc.id (`firebase_service.dart:241`).
- Home filters owner-mismatched local documents out, displays the signed-in account's cloud document before reconciliation, then catches the conflicting local save error at 299–302. The cloud card remains usable; Delete is available even when media is missing at 1883–1891.
- A disposable real-filesystem test saved owner-A's known ID, deleted it using owner-B, and confirmed owner-A could no longer load it while owner-B's tombstone was present. Both independently written audit harnesses passed. See `evidence/project-owner-delete.log` and `evidence/audit_project_delete_test.dart`.

### Technical Impact

One account's delete action can remove another account's local project and its recovery copies, including unsynchronized edits. This is limited to managed project files: source media, arbitrary external files and the victim's cloud document are not deleted.

### Failure / Attack Scenario

A shared installation has an Alice local project. An attacker who controls Bob's cloud collection and knows Alice's project ID creates a Bob-owned document with that ID. When the installation signs into Bob, the card appears despite the rejected owner-conflicting disk reconciliation. Confirming deletion of that apparent Bob project removes Alice's local project. Shared app data, knowledge of the ID and user confirmation are prerequisites; UUID secrecy limits guessing. This cloud-driven sequence is statically reachable but was not exercised against live Firebase.

### Reproduction

In isolated managed storage save an owner-A project, then call deleteProject with the same ID and ownerUid owner-B. Reload for owner-A: null. The disposable filesystem tests demonstrated the primitive.

### Affected Systems

Local project store and backups, account switching, Home cloud/local reconciliation, delete confirmation, unsynchronized edits.

### Verification Needed

Exercise the complete known-ID account-collision card/delete sequence with a Firebase emulator or controlled test accounts. The deletion primitive is Confirmed; the remote-assisted UI attack remains conditional and was not executed.

## AUDIT-023 — The current test entry point references a nonexistent application class

**File:**  
[test/widget_test.dart:16](</home/harneet/Work/Coding/App dev/CaptionCraft/test/widget_test.dart:16>); [lib/app.dart:15](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/app.dart:15>); [.github/workflows/editor-validation.yml:44–50](</home/harneet/Work/Coding/App dev/CaptionCraft/.github/workflows/editor-validation.yml:44>).

**Function / Class / Component:**  
Template widget test; `CaptionCraftApp`; analysis/default Flutter test gate.

**Severity:**  
🟡 Minor

**Confidence:**  
Confirmed

**Category:**  
Testing / Build / Contracts

### Problem

The current working tree includes a widget test constructing MyApp, although the actual application class is CaptionCraftApp. It fails to compile and makes ordinary analysis and full test runs fail before that test can establish any application behavior.

### Evidence

- [test/widget_test.dart:16](</home/harneet/Work/Coding/App dev/CaptionCraft/test/widget_test.dart:16>) instantiates `const MyApp()`; no such class exists in the inspected application.
- [lib/app.dart:15](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/app.dart:15>) declares CaptionCraftApp.
- Isolated `flutter analyze --no-pub` reports creation_with_non_type at that exact line.
- Full `flutter test --no-pub --reporter expanded` reports a loading/compiler failure for this test. The file was already untracked in the supplied working tree and was included intentionally in the audit of the current state.
- Editor validation invokes analysis and the default test suite. Other suite failures are classified separately in the testing report rather than attributed to this compiler error.

### Technical Impact

The current source state has no clean ordinary validation result, and this test provides no coverage. This finding concerns a localized test contract, not a production application startup crash.

### Failure / Attack Scenario

Run analysis or the default tests against the current checkout.

### Reproduction

`flutter analyze --no-pub` or `flutter test --no-pub test/widget_test.dart` in an isolated copy produces the missing-class error.

### Affected Systems

Static analysis, default test suite, current working-tree validation, CI inclusion if this file is tracked later.

## AUDIT-024 — Export completion overwrites newer saved timeline state with its captured render snapshot

**File:**  
[lib/features/editor/screens/export_video_screen.dart:172-182](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/screens/export_video_screen.dart:172>); related [lib/features/editor/screens/editor_screen.dart:3411-3448,8451-8519,8668-8835](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/screens/editor_screen.dart:3411>) and [lib/shared/models/project_model.dart:362-400,567-590](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/shared/models/project_model.dart:362>).

**Function / Class / Component:**  
`_ExportVideoScreenState._runExport`; `_EditorScreenState._openExportVideoScreen`, `_pickOverlayMedia`, `_insertClipIntoTimeline`, `_scheduleProjectSave`; `Project.mergePersistedCopies`, `ProjectLocalStorage._writeProject`.

**Severity:**  
🟠 Major

**Confidence:**  
Confirmed

**Category:**  
Export / Persistence / Concurrency / Project Integrity

### Problem

Export uses a captured document for rendering, then persists that same captured document as the current project when export finishes. It assigns a new completion timestamp to the old timeline. A media import or other background editor operation can have completed and saved a newer document while the export was running. Export's fresh timestamp makes the stale timeline win persistence merging, reverting those saved tracks/clips/assets. Captured render state is appropriate for a consistent export, but it is not necessarily the latest project document.

### Evidence

- `_openExportVideoScreen` captures `editorState.timeline`, captions, style and Project at 3411-3433, then awaits a pushed MaterialPageRoute at 3424-3435. It does not invoke editor-exit preparation, set `_isLeaving`, dispose its provider ownership, or cancel other editor tasks.
- MaterialPageRoute preserves State by default: the locally installed Flutter framework `/home/harneet/.cache/flutter_sdk/packages/flutter/lib/src/material/page.dart:35-41` declares `this.maintainState = true`. The editor's provider listeners and asynchronous callbacks remain alive beneath the export route.
- A concrete clip-producing competing operation is `_pickOverlayMedia`. The OS file picker returns at 8456-8469; durable copy and ffprobe await at 8470-8497 occur afterward while the editor can again receive input. User can open export before these awaits finish. Import continuation checks only `mounted` at 8507 and calls `_insertClipIntoTimeline` at 8509-8519. There is no current-route/export-state guard. Insertion reads the live timeline at 8689-8690, adds a new media asset and clip at 8793-8828, and calls `setTimeline` at 8830.
- A second known competing operation is `_generateProjectProxies`, which awaits each proxy at 3182-3185 and later writes live asset metadata through `setTimeline` at 3193-3221. It leaves the editor available while processing.
- The mounted editor listens to every timeline change at 1432-1435. `_scheduleProjectSave` immediately captures that latest timeline and timestamp (3792-3803,3862-3884), then saves after a 650ms debounce (3822-3830).
- On export completion, `_runExport` calls `saveProject(widget.project.copyWith(timeline:widget.timeline,subtitles:widget.entries,globalStyle:widget.globalStyle,lastExportPath:outputPath,lastModifiedAt:DateTime.now()))` at 174-181. Those timeline/entry/style references are still the original render snapshot.
- `_writeProject` merges the current persisted copy with that incoming snapshot at 572-578. For the same owner, `mergePersistedCopies` chooses the newer `lastModifiedAt` as `base` at 371-373 and does not merge non-caption clip/asset changes from the other timeline. Its separate `captionsModifiedAt` handling can preserve caption entries, but it does not preserve newly inserted non-caption media, tracks, or proxy metadata (390-399).
- Disposable filesystem test `audit: export metadata save discards newer timeline edits and older queued autosave cannot restore them` passed. It saved the captured project, added/saved a new clip and asset with a later edit timestamp, then saved the exact captured-copy pattern with an even later export-completion timestamp. The loaded project kept `lastExportPath` but lost the new clip and asset. Saving the background snapshot afterward also failed to restore them because its timestamp was older.

### Technical Impact

The persisted project can revert successfully saved background edits while the live editor still displays them. The imported media file can become an orphan relative to the stored project. Reopening after interruption selects the newer export-written stale document over the previous backup. A delayed autosave snapshot formed before export completion is also discarded by timestamp merging.

A later newly captured editor save can restore the live in-memory timeline. Ordinary editor back navigation runs that fresh capture (`editor_screen.dart:1384-1403`), and Windows window-close handling asks both the export route and the editor underneath (`desktop_window_close_service.dart:56-70`). Therefore permanent loss is conditional on interruption/crash/kill before a fresh editor snapshot repairs the disk state; do not claim every successful export irreversibly loses edits. The disk regression and rejection of the earlier queued snapshot are confirmed.

### Failure / Attack Scenario

1. Start importing a large local overlay video; return from the file picker while copy/probe is still pending.
2. Start export. The render/project snapshot excludes the pending overlay.
3. Import finishes beneath the export route; it adds the overlay to live state and autosaves it.
4. Export finishes later and saves its original timeline with a new timestamp, dropping the overlay from persisted state.
5. If the app is interrupted before a new editor save captures the live state, reopening loses the overlay edit. A previously queued save with its earlier timestamp cannot repair the regression.

### Reproduction

The disposable state harness directly reproduced the competing persisted-write sequence, including the rejected delayed autosave, under one owner and one project ID. To exercise the complete UI/native timing, use a copy/probe-delayed video import or lengthy proxy batch, start a sufficiently long export while it is pending, and inspect local JSON after both finish before making any further editor edit/exit save. The native export/picker timing itself was not exercised by this state harness.

### Affected Systems

Export completion, ProjectLocalStorage timestamp merge, local autosave, background media import/proxy generation, media ownership, project reopening and recovery.

### Verification Needed

Verify the full picker/copy/probe/export interleaving on supported desktop platforms and inspect `.json`/`.bak` plus live state before any fresh save. Include interrupted reopening and ordinary graceful close to distinguish the confirmed disk regression from the close path's possible restoration.

## AUDIT-025 — Adding visual keyframes replaces source-preserving composite effects with destructive filters

**File:**  
[lib/core/utils/timeline_export_service.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/core/utils/timeline_export_service.dart>); [lib/features/editor/widgets/effect_stack_editor_sheet.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/widgets/effect_stack_editor_sheet.dart>); [lib/features/editor/widgets/video_preview_panel.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/widgets/video_preview_panel.dart>).

**Function / Class / Component:**  
`TimelineExportService.buildFfmpegArguments`, `_appendEditorEffectStackGraph`, `_appendCompositeEditorEffectGraph`, `_editorEffectFilters`; `_buildParameterSlider`; `_applyEditorEffectStackPreview`.

**Severity:**  
🟠 Major

**Confidence:**  
Confirmed

**Category:**  
Effects / Keyframes / Export / Playback / Cross-system contracts / Testing

### Problem

Adding a second keyframe to a composite visual effect changes the effect's rendering algorithm. The animated export path stops compositing the effect with the original source and instead applies replacement filters to the source itself. This happens even when both keyframe values are identical, so a supposedly constant animation changes the exported picture. Glow becomes isolated blurred highlights rather than the original plus a glow. Drop Shadow becomes a darkened, blurred and shifted original rather than a shadow behind an intact original.

### Evidence

- Active UI: `effect_stack_editor_sheet.dart:453–519` enables automation for every visual effect and exposes Add keyframe/Remove keyframe diamond controls. The diamond calls `upsertEffectParameterKeyframe` at 499–506; moving an already animated slider upserts a frame at 523–531. Glow and Drop Shadow belong to this reachable visual domain.
- State/history: `editor_provider.dart:955–975` forwards the keyframe mutation through `updateEffect`; 702–724 calls `updateEffectStack` with history enabled, and 232–253 records timeline history and publishes the edited timeline. This is active editor state rather than an unused model field.
- Save/restore: `editor_effect_models.dart:1009–1017` serializes these frames; 1020–1049 restores them. Save/reopen retains the rendering defect.
- Actual export scope: `timeline_export_service.dart:1400–1413` supplies `animationDuration: clip.duration` for scoped clip/project/track effect stacks.
- Rendering branch: `_appendEditorEffectStackGraph:3298–3301` permits the composite graph only when animation duration is null OR the total effect keyframe count is below two. With two frames it takes the simple filter path at 3353–3366. The guard uses the total number of frames, even when they animate different parameters.
- Composite types at 3404–3417 include Glow, Bloom, Cinematic Glow, Glare, Bokeh, Flare, Light Leak, Prism, Drop Shadow, Outline, Stroke and Reflection. This shared branch affects the whole family; native pixel reproduction below directly verifies Glow and Drop Shadow.
- Static Glow: 3459–3466 splits the source, isolates/blurs highlights and screen-blends them back onto the original. Animated fallback at 3905–3908 only isolates highlights and blurs the source; no original-source blend exists.
- Static Drop Shadow: 3579–3596 derives a black blurred alpha shadow and overlays the original source above it. Animated fallback at 4019–4034 blurs and darkens the entire source and uses scroll on it; no preserved original exists.
- Live Flutter preview always evaluates `effect.parameterAt` at `video_preview_panel.dart:3442–3454`; Glow retains `effected` in its Stack at 3485–3507 and Drop Shadow retains `child: effected` at 3586–3598. Merely adding a keyframe does not change this preview structure.
- Exact rendered preview also inherits the export defect: `timeline_preview_composite_service.dart:410–425` invokes the same `buildFfmpegArguments` graph.
- Existing composite compatibility tests use `buildEditorEffectGraphPlanForTesting` at [test/editor_effect_filter_compatibility_test.dart:119–147](</home/harneet/Work/Coding/App dev/CaptionCraft/test/editor_effect_filter_compatibility_test.dart:119>). That helper omits animationDuration (`timeline_export_service.dart:3635–3650`), so it always exercises the source-preserving composite branch even if passed animated data. The actual integration fixture animates Gaussian Blur ([test/editor_effect_export_integration_test.dart:94–115](</home/harneet/Work/Coding/App dev/CaptionCraft/test/editor_effect_export_integration_test.dart:94>)), not these composite types.

### Technical Impact

Valid-looking successful video exports contain a materially different effect and source appearance. The normal preview and generated preview/export can change appearance when an exact preview replaces the live path. The defect persists across save/open and is independent of whether the keyframe values change.

### Failure / Attack Scenario

Apply Glow or Drop Shadow to a clip. Add a keyframe at its beginning and another at a later playhead position without changing the slider value. Preview the intact source in the live editor, then export. The exported source is replaced by blurred highlights or a darkened blurred image despite unchanged parameters.

### Reproduction

The isolated audit test `evidence/native_effect_probe_test.dart` called the actual current `buildFfmpegArguments`, not a hand-written substitute. It rendered a 64×64 dark-gray PNG with a white 16×16 center square, one-second clip, 12 fps, intensity 1, amount 0.65, radius/blur 4. It compared no keyframes with two equal-value keyframes (4 at 0 s and 4 at 1 s). All four actual export graphs completed with FFmpeg n9.0.2 exit 0 and produced MP4s. Decoded frame at 0.2 s:

- Glow: center RGB changed from (255,255,255) to (224,224,224); background changed from (46,46,46) to (0,0,0); 12,264 of 12,288 RGB bytes differed.
- Drop Shadow: center RGB changed from (255,255,255) to (97,97,97); background changed from (46,46,46) to (19,19,19); 12,270 of 12,288 bytes differed.

Evidence artifacts: `effect-probe/results.json`, `effect-probe/glow_static.arguments.json`, `effect-probe/glow_two_identical_keys.arguments.json`, `effect-probe/dropShadow_static.arguments.json`, `effect-probe/dropShadow_two_identical_keys.arguments.json`, corresponding `.graph.txt`, `.stderr.txt` and `.mp4` files; `native-effect-probe.log`, all in `evidence/`. These values are fixture comparisons, not throughput benchmarks. Different FFmpeg codecs/builds may produce different pixel values; the algorithm branch disagreement is directly confirmed in source.

### Affected Systems

Visual effect inspector, effect animation model, undo history, persisted effect stacks, live preview, exact rendered preview, timeline export, composite-effect integration coverage.

## AUDIT-026 — Fixed-count midpoint sampling can erase or misplace effect animations

**File:**  
[lib/core/utils/timeline_export_service.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/core/utils/timeline_export_service.dart>); [lib/features/editor/models/editor_effect_models.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/models/editor_effect_models.dart>); [lib/features/editor/widgets/video_preview_panel.dart](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/editor/widgets/video_preview_panel.dart>).

**Function / Class / Component:**  
`_animatedEditorEffectFilters`, `_appendEditorEffectStackGraph`; `EditorEffect.parameterAt`; `_applyEditorEffectStackPreview`.

**Severity:**  
🟠 Major

**Confidence:**  
Confirmed

**Category:**  
Keyframes / Effects / Export / Playback / Cross-system contracts

### Problem

Export evaluates animated effect parameters only at the midpoint of evenly spaced segments, then holds each sampled filter value throughout its segment. Sampling has no relationship to the actual keyframe timestamps or output frame rate and is capped at 180 segments for the entire clip. Short animations on long clips can fall completely between samples and disappear from export. A keyframed effect's behavior therefore changes when clip duration changes even if all animation timestamps and values remain unchanged.

### Evidence

- Active UI: `effect_stack_editor_sheet.dart:458–519` enables visual parameter keyframes through Add keyframe diamonds; 523–531 records slider edits at the playhead. `editor_provider.dart:955–975` stores the frames through normal effect/history updates. `editor_effect_models.dart:1009–1049` serializes/restores the animation.
- Model semantics: `EditorEffect.parameterAt:789–822` evaluates at the requested real timestamp, honors endpoint values and interpolates between actual neighboring frames with Hold/Linear/EaseIn/EaseOut/EaseInOut.
- Live preview: `video_preview_panel.dart:3451–3452` calls `parameterAt(name,time)` for the current playback time. No 180-segment duration-based approximation exists in this path.
- Export: `_animatedEditorEffectFilters:3237–3238` chooses `ceil(durationUs / 83333).clamp(1,180)` segments. 3241–3246 chooses each segment's midpoint and evaluates effect values there. 3249–3257 merges equal neighboring samples; 3265–3273 applies the sampled filters unchanged across the whole segment using its enable interval.
- There is no special sample insertion at keyframe boundaries. For a 600-second clip, the cap produces 3.333-second intervals and the first sample is at approximately 1.667 s. Any pulse completed before that timestamp can be absent from every sample.
- Actual clip path: `timeline_export_service.dart:1400–1413` supplies full `clip.duration` and effect-scope offsets to this generator. The exact rendered preview shares the same export graph at `timeline_preview_composite_service.dart:410–425`.
- Existing native integration assertions ([test/editor_effect_export_integration_test.dart:202–224](</home/harneet/Work/Coding/App dev/CaptionCraft/test/editor_effect_export_integration_test.dart:202>)) check render exit, output size, streams and overall duration, so a valid export with erased animation passes these outcomes.

### Technical Impact

Successful exports can omit complete visual animation events, shift effect changes by segment-dependent amounts, or show coarse steps instead of the requested interpolation. Longer projects make the temporal approximation progressively coarser. Live preview and export can disagree even when every serialized keyframe is present.

### Failure / Attack Scenario

Create a ten-minute image/video clip. Keyframe Gaussian Blur radius from 2 at 0 s to 32 at 0.2 s and back to 2 at 0.4 s. Live evaluation shows a short strong blur pulse. Export samples after the entire pulse and renders radius 2 throughout.

### Reproduction

The external audit test `evidence/native_effect_probe_test.dart` called actual `buildFfmpegArguments` for precisely that 600-second clip and three Gaussian Blur keys. Model `parameterAt(radius,200 ms)` returned 32. The actual emitted graph contains only `gblur=sigma=2:enable='gte(t,0.000000)*lt(t,600.000000)'`; all 180 equal midpoint samples merged into one filter. Radius 32 and the pulse interval are absent. This is a deterministic graph/model result; no ten-minute render or benchmark was required.

Artifacts: `evidence/effect-probe/long_clip_pulse.arguments.json`, `long_clip_pulse.graph.txt`, `results.json`; `evidence/native-effect-probe.log`. Inspecting the generated graph establishes that FFmpeg has no changing filter value capable of reproducing this pulse.

### Affected Systems

Visual effect keyframes on clip/track/project/group/compound scopes, live preview, exact preview composites, final export, long clips and sparse/fast animations, native integration test coverage.

# EXECUTIVE TECHNICAL SUMMARY

The current codebase has unresolved correctness failures across editing, preview, audio processing and saved-project state. The most fragile boundary is the transition from a live, repeatedly replaced timeline document to independently running preview/background/export operations. A gesture can erase another edit; tracking can overwrite newer mask parameters; export completion can persist a stale render snapshot as the latest document. These failures violate document ownership and revision invariants rather than originating in one codec.

The highest-severity confirmed issue is **AUDIT-001**: an edit arriving during a drag disappears on the next pointer update and is absent from undo/redo. The persistence risks are **AUDIT-002**, where partial deserialization replaces intact recovery content, and **AUDIT-024**, where export completion regresses already saved media state. The latter can be restored by a fresh live-editor save, so permanent loss requires interruption before that restoration.

Preview fidelity is internally inconsistent. The live renderer uses different effect algorithms from the FFmpeg renderer, exact proxies cannot catch up during sustained playback, and composed effects can duplicate keyed media subtrees. Chroma key disagrees even without the dense-scene proxy threshold. Keyframed composite effects also change the final render algorithm, and long-clip sampling can erase short animation entirely. Export success/existence/duration checks therefore do not establish that the resulting media represents the user's edit.

Audio has confirmed sample-rate-dependent timing errors, invalid Limiter values accepted by the UI, and failed waveform generation hidden by fabricated patterns. Detached audio is an active synchronous linkage to the original media, with embedded ownership suppression; a missing asynchronous extraction pipeline was not invented. Its native handoff, playback timing and export semantics still require supported-platform listening/pixel verification.

The meaningful security finding is a cross-account local-delete authorization gap (**AUDIT-022**), limited to known-ID projects in shared application data. No reachable filename-to-shell command injection, unsafe asset ZIP traversal or arbitrary privileged process IPC was established. The cloud-assisted deletion attack requires a known victim ID and a confirmed delete action; the primitive was reproduced, the full cloud sequence was not.

The principal performance risk is repeated whole-document cloning, sorting, snapshots and quadratic asset lookup during live editing (**AUDIT-012**). Timeline viewport culling and bounded preview caches exist; they do not limit these model/planning costs. Export separately opens an input per clip and can buffer long reverse sources. No latency, FPS, memory capacity or decoder-throughput claim is supported by measurements in this audit.

The architecture is viable in parts but not internally coherent at these state and render boundaries. Immediate deeper investigation is justified by lost-edit interleaving, degraded-load recovery, stale export saves, native job cancellation scope, live/export effect parity, and supported desktop runtime behavior. Linux does not currently reach the editor through the standard entry point. The test suite contains meaningful coverage, but its current result is failing and omits several demonstrated cross-system cases.

# CODEBASE HEALTH SCORECARD

Scores are evidence-based audit judgments, not measured percentages or a count of completed features. Higher means fewer demonstrated weaknesses in the reviewed paths. Unexecuted platform behavior limits confidence in every score.

| Category | Score /10 | Evidence Summary |
|---|---:|---|
| Timeline | 4 | Lost concurrent edits; source trim retimes discarded captions; caption clipboard loses metadata. Culling does not resolve model costs. |
| Playback | 4 | Dense/effect preview remains incomplete while proxy work is gated by play; transform hit mismatch; actual hardware drift unknown. |
| Audio | 4 | Non-48 kHz timing/pitch error, invalid Limiter range, fabricated waveforms; native device/mix parity not established. |
| Export | 3 | Keyframed composite semantic change, animation pulse omission, audio errors, preparation cancellation gap, stale completion save. |
| Effects | 3 | Live approximation disagreement, keyed subtree exception, incorrect automation after extension, tracking stale writes. |
| Keyframes | 5 | Transform graph/state/export routes exist; effect timing and render sampling fail; graph individual-key keyboard path incomplete. |
| Project Persistence | 4 | Partial parsing can overwrite intact backup; export can regress newer saves; account delete ignores owner. |
| Undo/Redo | 5 | Regular immutable/history transactions are exercised; interleaved gesture action is lost to both undo and redo. |
| Frontend Architecture | 4 | Whole-document broadcasts/capture, lossy caption representations, widget-key/paint lifecycle errors. |
| Native/Desktop Layer | 5 | Global job cancellation/progress; Linux startup/player/close gaps; packaged Windows lifecycle not run. |
| Media/FFmpeg | 5 | Invalid waveform/filter contracts, sample-rate assumptions, path escaping; actual argument arrays mitigate shell exposure. |
| Filesystem Safety | 5 | Recovery preserves invalid-JSON cases but drops nested damage; owner deletion gap; affected filter paths fail. |
| Performance | 4 | Static full-document/quadratic work, per-clip export inputs and reverse buffering; quantitative behavior unprofiled. |
| Reliability | 3 | Several workflows can produce silently wrong state/output; cancellation does not own every stage or job. |
| Security | 6 | Demonstrated bounded project-owner deletion gap; no broader injection/traversal exploit confirmed; malicious native media untested. |
| Testing | 5 | 564 passes and real FFmpeg integration; 21 failures with mixed causes, uncovered state/render/concurrency invariants, no complete desktop E2E run. |
| Maintainability | 4 | Competing caption/timing/render representations already produce defects; very large active classes obscure ownership boundaries. |

# CRITICAL FINDINGS MATRIX

| ID | Area | Problem | Confidence | Failure Mode |
|---|---|---|---|---|
| AUDIT-001 | Timeline/history | Gesture republishes initial document over concurrent edits | Confirmed | Silent lost edits with no undo/redo recovery |

# MAJOR FINDINGS MATRIX

| ID | Area | Problem | Confidence | Failure Mode |
|---|---|---|---|---|
| AUDIT-002 | Persistence | Nested project damage is silently accepted and destroys the intact recovery copy on the next save | Confirmed | Silent recovery-content loss |
| AUDIT-003 | Timeline | Source-range trimming retimes captions from discarded media into the retained clip | Confirmed | Wrong captions in valid output |
| AUDIT-004 | Timeline | Timeline caption cloning loses per-word animation timing and transcription confidence | Confirmed | Persisted word/confidence loss |
| AUDIT-006 | Preview | Composed effects duplicate GlobalKey media subtrees and break preview | Confirmed | Invalid preview widget ownership |
| AUDIT-007 | Selection | Desktop transform proxy paints at different coordinates from its hitboxes | Confirmed | Unresponsive/displaced transform hit targets |
| AUDIT-008 | Effects | Chroma key preview removes unrelated colors that export preserves | Confirmed | Preview/output transparency disagreement |
| AUDIT-009 | Timeline | Leading-edge extension changes existing effect animation and tracking timing | Confirmed | Retained animation changes timing |
| AUDIT-010 | Playback | Playback can indefinitely omit layers and use placeholder effect semantics | Confirmed | Incomplete playback composition |
| AUDIT-011 | Concurrency | Mask tracking completion overwrites newer user edits with an old snapshot | Confirmed | Recent mask edits overwritten |
| AUDIT-012 | Performance | Live edits repeatedly rebuild document-wide snapshots and quadratic preview plans | Likely | Likely large-project input latency/GC |
| AUDIT-014 | Audio | Native audio waveforms fail and the timeline presents fabricated amplitudes | Confirmed | False waveform amplitude representation |
| AUDIT-015 | Audio | Pitch and non-preserving stretch silently change timing for non-48 kHz sources | Confirmed | Wrong pitch/timing and A/V drift |
| AUDIT-016 | Effects | Limiter attack values accepted by the inspector are rejected by FFmpeg | Confirmed | Audio graph/render failure |
| AUDIT-017 | Export | Cancelling before FFmpeg starts does not cancel a local-media export | Confirmed | Stop ignored before render starts |
| AUDIT-018 | Concurrency | Export/transcription cancellation and progress are owned globally across unrelated FFmpeg jobs | Confirmed | Other jobs cancelled; progress misattributed |
| AUDIT-019 | Native | Linux launch cannot reach the editor, and desktop integration remains incomplete | Confirmed | Editor unavailable on Linux |
| AUDIT-021 | Effects | Frame eyedropper deletes its image before the sampling dialog loads it | Confirmed | Missing frame/blank sampling dialog |
| AUDIT-022 | Security | Local project deletion does not authorize the owner of an ID-derived file | Confirmed | Other-owner local project/backups removed |
| AUDIT-024 | Export | Export completion overwrites newer saved timeline state with its captured render snapshot | Confirmed | Newer saved document regressed |
| AUDIT-025 | Effects | Adding visual keyframes replaces source-preserving composite effects with destructive filters | Confirmed | Effect composition changes with identical keys |
| AUDIT-026 | Keyframes | Fixed-count midpoint sampling can erase or misplace effect animations | Confirmed | Authored visual animation omitted |

# SECURITY RISK MATRIX

| ID | Attack Surface | Vulnerability | Prerequisite | Severity | Confidence |
|---|---|---|---|---|---|
| AUDIT-022 | Shared local project storage; cloud/local Home merge | Delete checks sanitized ID but not the owner of the file being deleted | Shared app data, known victim project ID, conflicting second-account project; cloud-assisted route additionally needs controlled account and user delete confirmation | Major | Primitive Confirmed; full cloud-assisted attack conditional/unexecuted |

No shell-injection finding was established: active FFmpeg and build/runtime process calls use argument arrays. Pack archive extraction normalizes/rejects traversal, symlinks, case-folded collisions and excessive content; pack download verifies archive digest and release origin. These checks were inspected before rejecting those candidate findings. Native media-parser exploit resistance, compromised package/dependency behavior and actual Firestore authorization enforcement remain runtime/security unknowns; no CVE inventory was inferred from package versions.

# DATA / PROJECT INTEGRITY MATRIX

| Severity | ID | Integrity failure | Trigger / persistence consequence |
|---|---|---|---|
| Critical | AUDIT-001 | Independent timeline edit disappears | Second document mutation during drag/trim overwritten by captured gesture; history cannot recover it; autosave can persist regression |
| Major | AUDIT-002 | Intact recovery content replaced with partial project | Valid JSON contains failed nested model; loader silently drops it; next save overwrites intact backup |
| Major | AUDIT-024 | Newer saved clips/assets replaced by export snapshot | Background import/proxy change after export capture; completion timestamp makes old timeline win; interruption before fresh capture makes loss survive reopen |
| Major | AUDIT-022 | Another owner's local project and backups deleted | Known-ID account collision; local delete uses supplied UID only for tombstone |
| Major | AUDIT-003 | Captions from removed source remain at wrong times | SOURCE TRIM scales linked cues; wrong text/timing saves and exports |
| Major | AUDIT-004 | Caption word/confidence metadata lost | Fresh timeline clipboard IDs reconstruct incomplete SubtitleEntry objects |
| Major | AUDIT-009 | Effect/tracking timing changes on retained media | Leading extension clamps negative trim to zero; nonlinear retained effect curve restarts |
| Major | AUDIT-011 | Recent mask edits overwritten | Native tracking result applies captured mask after newer controls/timing writes |
| Major | AUDIT-008 / 010 | Saved effect settings interpreted differently live/export | Chroma projection and persistent live fallback disagree with exact native graph |
| Major | AUDIT-015 / 016 | Export/audio mix wrong or rejected | Non-48 kHz asetrate assumption; valid UI Limiter attack outside filter bounds |
| Major | AUDIT-025 / 026 | Correct-looking animation state produces wrong export | Two effect keys change composition algorithm; midpoint cap misses localized automation |
| Major | AUDIT-017 / 018 | Native jobs stop outside the intended operation contract | Pre-start Stop can be ignored; global Stop interrupts different jobs. Persistence of partial native output remains unverified. |
| Minor | AUDIT-005 | Cue/word timestamps inconsistent | Subtitle-only paste moves cue but shifts words by wrong offset; invalid relation serializes |
| Minor | AUDIT-020 | Referenced LUT/font path fails in renderer | Apostrophe in durable parent directory tokenized incorrectly |

Background tracking can leave discarded work running after UI closure; the report does not claim completed jobs normally leak their temporary files. Imported media and exports intentionally survive project deletion, as the delete UI states. That behavior alone is not an orphan-leak finding.

# PERFORMANCE RISK MATRIX

No benchmark established an application throughput bottleneck. “Likely bottleneck” describes source-supported cost growth; “Needs profiling” identifies paths whose actual dominant cost is unknown.

| Area | Classification | Evidence | Complexity / likely cliff |
|---|---|---|---|
| Live timeline edit/state capture | Likely bottleneck | AUDIT-012: repeated all-lane sorting, complete canonicalization, save snapshot and snap-index regeneration per publication | Visible window stays small while total clips/keys increase; culling does not bound model work |
| Preview audio/decoder planning | Likely bottleneck | AUDIT-012: repeated linear assetForClip scans within clip loops, statSync, JSON/hash work during gestures | Independent assets with 50–100+ clips add quadratic lookup work and synchronous filesystem latency |
| Effect/transform key evaluation | Needs profiling | `timeline_models.dart:2040–2042` filters/sorts per property; preview evaluates animated transforms at frame updates | Many dense keys across animated channels increase UI-isolate work |
| Audio mix rerender | Needs profiling | `timeline_preview_audio_service.dart:314–330,375–389`; preview debounce/timeout `video_preview_panel.dart:1176–1178` | Full timeline render serialized; stale running job can delay latest bus, despite bounded cancellation timeout |
| Exact visual proxy | Needs profiling | Composite service shared export graph; AUDIT-010 playback scheduling | Heavy scenes require pause before proxy can progress; native render speed and paused wait unmeasured |
| Export demux/decode | Needs profiling | `timeline_export_service.dart:232–281,433–436`: input per enabled clip even same source | Many clips create many simultaneous native inputs despite deduplicated resolution/probe futures |
| Long reverse media | Needs profiling | Export `1307–1311` buffers source window before downscale | Long high-resolution reverse requires native memory measurement; no RAM capacity estimate made |
| Native queues/downloads | Needs profiling | Discover `_startJob:781–794` launches independent jobs; no overall job ceiling; proxy/waveform queues serialize | Many independent downloads/muxes or background jobs can contend for CPU/disk/network; lifecycle cancellation differs by job |
| Undo/document memory | Needs profiling | Provider history limit100, `editor_provider.dart:145–156,1915–1941`; immutable changed documents | Many clip/key edits retain changed structures; media blobs are not embedded in history |
| Waveforms/thumbnails | Needs profiling for load/resource cost; waveform correctness broken | AUDIT-014; queue/cache machinery and thumbnail code | Native waveform failure invalidates amplitude UI; rapid requests/selected streams need real native tests |

Bounded mechanisms were found: timeline viewport culling, three live source-decoder cap, bounded GIF resources, preview-audio cache 8/512MiB, composite cache 4/1GiB, source-capability cache 256, and removal of deleted clip keys. The decoder cap creates a correctness compromise under AUDIT-010; it is not evidence of unbounded decoding. Cache limits are configured values, not measured application RAM usage.

# WORKFLOW INTEGRITY MATRIX

Statuses refer to the complete workflow; a Known broken row can still contain many working subpaths.

| Workflow | Classification | Proven transition / unresolved boundary |
|---|---|---|
| Import → timeline | Partially verified | Persist/probe/insert traced; background completion competes with drag/export snapshot. Live picker/native import matrix not fully exercised. |
| Timeline editing | Known broken | Gesture concurrent edits lost; SOURCE TRIM captions wrong; caption cloning/word offsets inconsistent. |
| Playback | Known broken | Transform handle hit path fails; four-source/live-effect composition can remain incomplete while playing. Hardware A/V timing remains unverified. |
| Audio editing | Known broken | Pitch/stretch sample-rate contract, Limiter bounds, fabricated waveform. Native-device acoustic mix unverified. |
| Separated audio | Partially verified | Synchronous same-source linkage, duplicate separation guard, original embedded suppression, state persistence and shared export path traced. Real listening/reopen/export handoff not completed. |
| Effects | Known broken | Keyed composed subtree exception; live/export chroma/effect discrepancy; animated native composite changes semantics. |
| Keyframes | Known broken | Effect extension/eased split timing; long-clip pulse sampling omission; graph keyboard selection incomplete. Transform curves have real connected paths. |
| Save/open | Known broken | Nested damaged input silently drops content; later save replaces intact backup. Standard main/tmp/bak and queues do exist. |
| Undo/redo | Known broken | Interleaved mutation erased during one gesture is absent from both undo and redo. Routine history tests cover noninterleaved cases. |
| Export | Known broken | Wrong sample-rate audio, keyframed composite/pulse errors, pre-render Stop ignored, stale project save. Final file validity is not semantic fidelity. |
| Downloads/importers | Partially verified | URL/managed path/pack validation and mocked transport exercised; real network restrictions/native runtime/package cancellation not exercised. Global cancel can kill a background mux. |

Primary traces: **A** import/edit/trim/move/save/open/export fails at concurrent gesture, source trim and damaged reopen; **B** multiclip edit/play/export fails at dense live proxy gating and performance remains unprofiled; **C** audio/separate/adjust/save/open/export has actual linkage but sample-rate/filter/waveform failures; **D** effect UI/state/save/open/export has connected persistence but live/native semantics diverge; **E** animation/curve/edit/save/open/export fails at effect time remapping and native effect sampling/composite selection; **F** recovery/background failure is limited by silent degraded loads, stale completion writes and cancellation ownership. These are cross-boundary failures, not independent component ratings.

# INCOMPLETE IMPLEMENTATION REPORT

| Feature / system | Actual incomplete path | Evidence / qualification |
|---|---|---|
| Music media browser | Enabled Music entry opens icon-only placeholder | `editor_screen.dart:8316–8340,8429–8446`, explicit Soon badge; no false completed-feature claim |
| Immediate visual effects | Many controls change state but live fallback cannot represent the selected algorithm/parameters | AUDIT-010 and exhaustive effect table below; exact proxy/export exists but proxy is gated during play |
| Live LUT/reflection/gamma | LUT becomes fixed tint, reflection opacity, immediate colorGrade omits gamma | `video_preview_panel.dart:3600–3603,3640–3676`; final export has distinct native implementations |
| Dense scene preview | Fourth source deferred; rendering cannot catch up while playback remains requested | AUDIT-010 |
| Chroma exact preview | Chroma alone does not request proxy; live projection differs from export radius | AUDIT-008 |
| Effect animation export | Constant two-key composite changes image; short authored changes can vanish | AUDIT-025 / 026 |
| Graph keyboard editing | Existing individual keys and handles lack focus/semantic selection targets | AUDIT-013; Add/All/Numeric controls provide partial access |
| Frame sampling controls | Native frame extraction exists but file lifetime breaks dialog consumption | AUDIT-021 |
| Native waveform UI | Cache/queue/UI exist but real command fails and fallback fabricates amplitudes | AUDIT-014 |
| Linux editor integration | Runner exists; standard launch/player/close path does not provide complete editor workflow | AUDIT-019 |
| Project recovery | Invalid-JSON backups supported, valid-JSON degraded nested models accepted without status | AUDIT-002 |
| Caption clone persistence | Cue text/range/style survive but per-word/confidence state is dropped or misplaced | AUDIT-004 / 005 |

No backend-only extraction requirement was imposed on detached audio: the active implementation links an audio clip to the original asset rather than generating a new separated file. No conventional database migration/index requirement was manufactured for local project files. Cloud Firestore project/key records were reviewed under their actual ownership contracts. Caption Studio is deterministic caption processing; active Groq calls transcribe media, not model-directed tool execution. No active LLM command/tool pathway was found to justify a generic prompt-injection finding.

## Exhaustive current effect contract status

This is a contract-status table, not a repository tour. The current enum has42 visual and18 audio effect types (`editor_effect_models.dart:17–79`, audio set153–171). Every enum is exposed by the domain-filtered effect browser; UI addition is `_pickAndAddEffect` at effect_stack_editor_sheet.dart:919–969, parameter editing453–539, toggling377–385, deletion387–401, reordering760–786. All effects share `EditorEffect` state; enabled/intensity/parameters/mask/keyframes are serialized at model1009–1049, stack at1172–1189. Clip/track/project/container/bus persistence is in timeline_models.dart:1771–1820/2351–2406/3274–3345. UpdateEffectStack sends changes into normal timeline/clip/track history at editor_provider.dart:612–687. Visual keys have independent effect automation (AUDIT-009); audio effect UI explicitly excludes automation at effect_stack_editor_sheet.dart:458–519. A generic 'graph curves available for every effect' claim would be false.

All visual types can reach the exact FFmpeg preview: requiresRenderedEffectPreview321–350 → buildPlan142–319 → buildFfmpegArguments410–421; all share AUDIT-010's live/proxy gating. Audio types use rendered preview-audio bus buildPlan75–310 → export service buildPreviewAudioMixArguments539–588 → shared _appendAudioGraph1484–1680 and _audioEffectFilters2299–2414; the fallback per-clip player does not process audio effects and displays the audio-processing failure badge at video_preview_panel.dart:5264–5304 if bus creation fails. This common serialization/history route is fully traced; it does not make individual render semantics complete.

| Enum members, exhaustive | Immediate live visual/audio preview | Exact preview / final export route | Actual status |
|---|---|---|---|
| gaussianBlur | ImageFiltered Gaussian radius (3458–3465) | gblur (export3873–3874) | Wired; exact paths share export; automation timing errors AUDIT-009 apply |
| directionalBlur | Axis Gaussian approximation (3466–3476) | avgblur rectangular window (3875–3885) | Different live/kernel semantics, exact proxy only when available |
| motionBlur | Spatial Gaussian, not temporal motion (3477–3484) | tmix+avgblur (3887–3901) | Live approximation; exact processing depends on paused proxy |
| glow, bloom, cinematicGlow, flare, glare, bokeh, lightLeak, prism | Same blurred duplicate overlay (3485–3507) | Distinct composite graphs (3404–3417,3422–3620); animated versions use simplified filters (3298–3301,3905–3945) | Partial fidelity; composed live tree can fail AUDIT-006; AUDIT-025 describes animated-composite export discrepancy |
| vignette | Flutter radial-gradient overlay (3508–3511,4837–4859) | FFmpeg vignette with amount/softness (3946–3951) | Different immediate mask/parameter behavior; shared exact proxy/export |
| grain, noise | Translucent white cover (3512–3521) | FFmpeg temporal noise (3953–3954) | Live effect is placeholder; full exact proxy/export path exists |
| pixelate, mosaic, posterize, emboss, edgeDetection, halftone, comic, sketch, stylized, sharpen, chromaticAberration, rgbSplit | Same contrast-like ColorFilter matrix (3604–3639) | pixelize, lutrgb, convolution, edgedetect, unsharp, chromashift, grid (3903–3904,3955–3977,4011–4018) | Preview approximation cannot represent most actual parameters; AUDIT-010 |
| lensDistortion, fisheye, warp, ripple, wave | Uniform scale (3578–3585) | lenscorrection or timed rotate (3978–3995) | Live effect semantics differ from export |
| shake | x/y translation with fixed periods (3571–3577) | timed angular rotate uses frequency (3996–4000) | Translation versus rotation mismatch until exact proxy |
| glitch, vhs | RGB color offsets (3546–3570) | temporal noise+chroma shift (4002–4007) | Live approximation |
| scanLines, crt | Same single gradient band (3523–3545) | scanLines drawgrid / crt noise+chroma shift (4002–4010) | Live approximation |
| dropShadow, outline, stroke | Same BoxShadow; no width semantics (3586–3599) | Separate composites (3404–3417 and composite helper); animated simple filters (4019–4043) | Live approximation, animated/static render path disagreement AUDIT-025 |
| reflection | Opacity reduction (3600–3603) | Reflection composite; animated vflip+scroll (4045–4050) | Live reflection is not implemented as reflection |
| colorGrade | Matrix brightness/contrast/saturation only (3640–3651) | eq includes gamma (4052–4056) | Shared state/persistence; immediate gamma is omitted |
| lut | Fixed color tint independent of LUT file (3652–3676) | lut3d from validated copied file (4057–4060; UI929–946) | Live LUT preview placeholder, exact route exists |
| equalizer, compressor, limiter, noiseGate, deEsser, noiseReduction, hissReduction, humReduction, windReduction, clickRemoval, declip, dialogueEnhance, deReverb, reverb, delay, distortion | Shared rendered audio bus only; fallback player omits DSP | _audioEffectFilters2299–2414 and bus/master mixing1484–1680 | UI→state→history→persistence→rendered preview/export traced. DSP quality/native compatibility requires real media/device verification |
| pitch, timeStretch | Shared rendered audio bus; fallback per-clip speed ignores audio time stretch/pitch | _audioEffectFilters and resampling/stretch helpers | Wired, but AUDIT-015 confirms the sample-rate chain defect affecting exact preview/export; audio automation not exposed in UI |

Legacy-but-active visual controls outside the stack: `ClipBlurSettings` Gaussian full/region/media blur (`buildBlurredMediaPreviewForTesting`,video_preview_panel755–816), `ClipColorAdjustments` including qualifier/LUT/curves (`_applyClipMediaEffects`3405–3439), and chroma key (`AUDIT-008`). They have state/persistence/export paths; they are not dead legacy code merely because effect stacks also exist. Generic text transitions are intentionally separate caption-animation paths; supportsClipAnimation excludes text at timeline_models634–636.

## Keyframe and graph contract status

| Channel/system | UI→state | Live evaluation | Persistence / restoration / undo | Export evaluation | Qualification |
|---|---|---|---|---|---|
| positionX, positionY, scale, rotation, opacity | editor_screen `_graphPropertiesForClip`2490–2513; KeyframeGraphEditor2593–2606 → updateClip; direct updateClipTransformAt via preview3281–3293 | clip.transformAt timeline_models2066–2093; base preview4169–4219; overlay3800 and3956–3975 | TimelineKeyframe to/from JSON419–452 plus clip JSON1804/1914; graph edit transactions2611–2616, history in updateClip | _renderKeyframesFor1931–1991; expression1996–2039; scale2083,rotation2119,opacity2147,offset4108–4116 | Clip-relative; graph real curves wired, not mocked. Nonlinear export approximation sampled up to48points per segment; numerical parity/profile needed for extreme curves |
| volume | graph property conditional on clipHasAudio editor_screen2501/2505; state upsert1456–1500 | volumeAt timeline_models2122–2127; fallback audio volume preview26–67; rendered bus uses same export graph | Same clip key serialization/history | _audioVolumeFilter2251–2291 | Fallback gain envelope is wired; exact rendered preview/export uses the native mix service |
| blurStrength | graph only when clip.blur enabled editor_screen2500/2506 | _resolvedBlurAt preview4825–4834 | Same serialization/history | _renderKeyframesFor / blur filter1854–1912 | Active region effect geometry uses static transform in preview4626–4675/export1759 onward; transform automation UI is limited to visual media, so do not assert animated effect-region transforms are ordinary supported workflow |
| Effect numeric parameter automation | visual slider diamonds effect_stack_editor_sheet484–519; provider955–975 | EditorEffect.parameterAt789–822; preview3451–3453 | effect JSON1009–1049; effect histories612–687 | _animatedEditorEffectFilters3219–3275; composite bypass3298–3301 | Independent model, no Bézier graph integration. UI creates linear keys; nonlinear enum restored from JSON. AUDIT-009 and AUDIT-025 / 026 apply |
| Tracking keys | mask UI tracking request816–915 | EditorEffectMask.resolvedAt, preview3701 | mask JSON + effect JSON; entire state/history | mask GEQ expressions/tracking helpers | Real FFmpeg find_rect service exists, not fake tracking; AUDIT-011 stale result ownership, AUDIT-009 extension timing, live mask lacks feathered clip rendering |

Move keeps clip-relative keys; duplicate creates new IDs; clip transform split/trim is handled by shared TimelineKeyframeEditing with curve subdivision. These mechanisms exist and should not be reported missing. Graph channel visibility/solo/locking is explicitly session-only (`keyframe_graph_editor.dart:777–781`), so omission from project persistence is intentional, not silent animation loss. Audio effect automation is not exposed; graph animation affects clip properties, not arbitrary audio DSP effects.

# MISSING SYSTEMS REPORT

These are absent safeguards justified by demonstrated workflows, not implementation recommendations. Existing save queues, temp/backup recovery, cache bounds, standard history and Windows close handlers are not declared missing.

**System:** Concurrent timeline mutation ownership during gestures.  
**Priority:** Critical.  
**Evidence:** AUDIT-001 permits independent setTimeline/shortcut/background writes while each pointer event republishes a captured baseline.  
**Risk Created:** Silent document regression outside undo/redo.

**System:** Degraded-project-load status and recovery integrity distinction.  
**Priority:** High.  
**Evidence:** AUDIT-002 nested errors return partial models that remain ordinary recovery candidates.  
**Risk Created:** Omitted content treated as current document and intact backup overwritten.

**System:** Export metadata write ownership relative to current document revision.  
**Priority:** High.  
**Evidence:** AUDIT-024 saves captured render timeline with new timestamp.  
**Risk Created:** Already saved background edits regress on export completion.

**System:** End-to-end operation cancellation ownership.  
**Priority:** High.  
**Evidence:** AUDIT-017 lacks persistent local preparation cancellation; AUDIT-018 cancels unrelated native sessions and replaces global progress.  
**Risk Created:** Stop fails to stop future stages or kills different jobs.

**System:** Tracking result revision/target ownership and lifecycle cancellation.  
**Priority:** High.  
**Evidence:** AUDIT-011 replaces captured mask after awaited native work, checks mounted only, has no sheet-owned cancellation/timeout.  
**Risk Created:** Recent mask/source-time edits disappear; closed UI leaves native work active.

**System:** Caption metadata integrity through clipboard/model conversion.  
**Priority:** High.  
**Evidence:** AUDIT-004 / 005 split cue/word representations across providers and lossy clones.  
**Risk Created:** Silent animation/confidence loss and word times outside cue ranges.

**System:** Live-preview versus final-render semantic verification.  
**Priority:** High.  
**Evidence:** AUDIT-008 / 010 / 025 / 026; existing FFmpeg graph acceptance and several native parity tests do not compare actual live Flutter effect pixels.  
**Risk Created:** Incorrect editing feedback and valid-looking wrong export.

**System:** Honest native waveform availability/error contract.  
**Priority:** High.  
**Evidence:** AUDIT-014 maps graph failure to an empty result and synthetic pattern.  
**Risk Created:** Users edit against amplitudes unrelated to source audio.

**System:** Local-project owner authorization on deletion.  
**Priority:** High.  
**Evidence:** AUDIT-022 owner is not checked before managed project removal.  
**Risk Created:** Cross-account loss of local project/backups.

**System:** Supported non-Windows desktop startup/player/close capability contract.  
**Priority:** High where Linux is intended.  
**Evidence:** AUDIT-019 runner exists but normal launch fails and player/close wiring is incomplete.  
**Risk Created:** Platform appears buildable/configured while editor workflow is unavailable.

**System:** Individual graph key/handle keyboard and semantic selection.  
**Priority:** Medium.  
**Evidence:** AUDIT-013 pointer-only painted graph.  
**Risk Created:** Incomplete accessible animation editing.

# TESTING GAP REPORT

## Coverage interpretation

The suite contains substantial unit/model/provider/widget checks and real FFmpeg integration, including `timeline_export_integration_test.dart`, `timeline_rendering_parity_test.dart`, `editor_effect_export_integration_test.dart`, `editor_effect_filter_compatibility_test.dart`, and tracking native fixtures. Passing graph/filter tests establish their asserted outputs, not a complete desktop editing workflow. No `integration_test` desktop end-to-end suite was found in the current inventory. Tests using fake filesystem/native generators cannot validate commands they replace.

The **21 full-suite failures** divide into different evidence classes:

- Missing MyApp compilation: AUDIT-023.
- Rotation handle callback failure: independently explained by AUDIT-007.
- Lower-layer selection test stops at a finder matching two legal parent/child ValueKeys; it does not prove selection failed.
- Nearest-gap paste and locked-subtitle feedback tests assert older behavior. Current paste rejects occupied playhead/locked lane; locked mutation remained prevented. No lock bypass was established.
- Several graph/effect/Discover/inspector/Creator Lab tests hit newer-Flutter ListTile/DecoratedBox or semantics assertions. Debug compatibility fails on installed 3.47.2; CI3.41.2 behavior was not retested.
- Four golden tests differ on the installed toolchain, including asset-pack 0.38% mismatch. These are not independent functional defects.
- deReverb filter compatibility aborts host FFmpeg n9.0.2 with heap-corruption diagnostics. A minimal standalone anlmdn graph also aborted that build. Bundled8.1.2 behavior remains unknown; this is not classified as a proved packaged-app crash.

The asset-pack golden is intentionally Linux-only ([test/asset_pack_download_panel_test.dart:397–399](</home/harneet/Work/Coding/App dev/CaptionCraft/test/asset_pack_download_panel_test.dart:397>)); that skip is not abandoned functional coverage.

The dry-run formatting gate also exits1 for six existing files. It was not used to generate cosmetic findings or change those files. Logs contain the full failures; the total cannot be interpreted as a production defect count.

| Area | Meaningful existing coverage | Dangerous missing/unverified outcomes |
|---|---|---|
| Timeline | Move/trim/split, snapping/collision, tiny handles, culling, provider gestures | Interleaved independent edit during drag (AUDIT-001); Timing SOURCE TRIM captions (003); clipboard words/confidence (004/005); large-project repeated-edit allocation |
| Playback | Clock/transport decisions, controller/widget helpers, preview plans | Real Windows decoded frames/acoustic drift; handoff/buffering/missing decoder; four-source first-play proxy schedule; editing while playing |
| Audio | Ownership/suppression/mix graph foundation | 44.1/32/96 kHz pitch/stretch outcomes; UI/filter bounds; real waveform graph; mono/multichannel source timestamps/device resampling |
| Export | Real FFmpeg graph fixtures, several pixel/layer/mask/effect parity checks | Pre-render cancellation; unrelated job cancellation; current live-preview comparisons; constant two-key glow/shadow; localized animation in long clips; output media source changes/disk interruption |
| Effects | Serialization/history/defaults/filter compatibility and native graphs | Actual live pixels for LUT/pixelate/chroma/reflection/feather; keyed composition; full allowed Limiter domain; enabled/partial intensity composition under media widgets |
| Keyframes | Clip transform trim/split, curve presets, model IDs/boundaries | Effect leading extension, eased interior segment preservation, long duration pulses, native sampled curve extremes |
| Persistence | JSON roundtrip, invalid main/tmp/bak recovery | Valid JSON with dropped nested items then backup overwrite; stale export timestamp save; interrupted reopen after background task; forward-version degraded models |
| Undo/redo | Normal gesture grouping, caption batches/history | Independent action during gesture and its recoverability; asynchronous tracking/import/export ordering against history |
| Native IPC | Method routing/close/storage abstractions | Packaged Windows DLL/player/Python runtime; Linux lifecycle; native close during pending preparation/mux; malicious native media behavior |
| Filesystem | Import copying, managed path/cache pruning, project backup candidates | Disk full/permission loss at save/render stages; owner-collision delete; apostrophe parent path on Windows; crash between recovery writes; unavailable removable assets |
| Downloader | Canonical URLs/errors/metadata/managed imports, mocked transport | Live yt-dlp/native Python startup, private/deleted/restricted media, fragmented cancellation artifacts, concurrent mux+export Stop |
| Background jobs | Plan cache/generation and queue unit checks | Sheet close/reopen tracking, mutation during tracking, stale render lane occupancy, source cancellation callsite behavior |
| Concurrency | Some revision/generation and serialized storage tests | Demonstrated gesture, stale export save, mask tracking and global FFmpeg ownership races; repeated independent jobs |
| Security | Firestore rule-text contracts, URL/path/archive validation, API-vault unit checks | Emulator execution of actual Firestore rules; full account-collision deletion UI; malicious project/archive/media corpus; dependency CVE/package review not performed |

The most dangerous gaps are **document/history interleaving**, **degraded-load recovery**, **export write ordering**, **native session ownership**, and **live/output semantic parity**. The transient audit harnesses demonstrate several of these gaps; they were not added to the codebase.

# CROSS-SYSTEM CONTRACT FAILURES

| Boundary | Mismatch / violated invariant | Evidence |
|---|---|---|
| Gesture snapshot → current document | Initial snapshot remains write authority after independent mutations | AUDIT-001 |
| Nested parser → recovery selector → save | Partial successful object is treated as intact recovery candidate | AUDIT-002 |
| Source trim → linked captions | Source-range removal treated as uniform playback-rate scaling | AUDIT-003 |
| TimelineClip clipboard → SubtitleEntry | Cue representation omits words/confidence for fresh IDs | AUDIT-004 |
| Subtitle clipboard → absolute word time | Relative clipboard offset used instead of cue displacement | AUDIT-005 |
| Live composed effect → Flutter ownership | One GlobalKey subtree inserted into multiple parents | AUDIT-006 |
| Render layout/paint → hit testing | BoxParentData offset changes hit mapping but not inherited painting | AUDIT-007 |
| Chroma preview → colorkey export | RGB projection versus RGB-distance key; exact preview trigger omits chroma | AUDIT-008 |
| Trim extension → effect/mask keys | Negative removed duration clamped rather than time-shifted | AUDIT-009 |
| Play state → proxy scheduler → composition | Required proxy repeatedly deferred while missing-layer fallback plays | AUDIT-010 |
| Native tracking result → current effect | Old captured mask replaces revised mask/source timing | AUDIT-011 |
| UI gesture → audio fingerprint planner | Visual-only immutable publication forces global audio work before equality check | AUDIT-012 |
| Waveform FFmpeg → cache → UI | Native failure becomes an unlabeled synthetic waveform | AUDIT-014 |
| Source sample rate → asetrate graph | Filter assumes48k before sample-rate normalization | AUDIT-015 |
| Limiter UI range → native filter | Attack up to500 accepted; alimiter max80 | AUDIT-016 |
| Export Stop → future stages / sessions | No pre-start local cancel state; no-ID cancel affects every job | AUDIT-017 / 018 |
| Linux runner → startup/player/lifecycle | Platform executable config does not yield supported editor workflow | AUDIT-019 |
| Durable file path → filter grammar | One-layer apostrophe escaping incompatible with filter tokenization | AUDIT-020 |
| Frame extraction → modal consumption | Finally deletes resource before dialog Future finishes/loads | AUDIT-021 |
| Signed-in owner → local delete | Supplied owner marks tombstone but does not authorize removed document | AUDIT-022 |
| Test application → real application | MyApp constructor no longer exists | AUDIT-023 |
| Captured export state → current persisted project | Fresh export timestamp promotes old document over newer edits | AUDIT-024 |
| Animated effect → native composition | Second key switches composite into destructive simple filter | AUDIT-025 |
| Continuous parameterAt → sampled export | Global180 midpoint segments can omit entire authored pulses | AUDIT-026 |

# DEAD / LEGACY CODE REPORT

| Classification | Evidence | Consequence / limit |
|---|---|---|
| Confirmed unreferenced production widget | [lib/shared/widgets/loading_overlay.dart:5](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/shared/widgets/loading_overlay.dart:5>); repository search found only its own declaration/constructor | No active editor route uses it; no runtime defect attributed to absence of usage |
| Production-unreachable screen, used by tests | [lib/features/quota/screens/quota_exhausted_screen.dart:6](</home/harneet/Work/Coding/App dev/CaptionCraft/lib/features/quota/screens/quota_exhausted_screen.dart:6>); only importer is [test/ui_visual_smoke_test.dart:20](</home/harneet/Work/Coding/App dev/CaptionCraft/test/ui_visual_smoke_test.dart:20>) | Its golden does not establish an actual reachable application workflow |
| Confirmed unused private method | `_setDesktopViewerZoom`, `video_preview_panel.dart:3376`; analyzer unused_element | Dead method in a large preview class; not a playback defect by itself |
| Declared dependencies with no application/test imports found | `pubspec.yaml`: chewie, subtitle_wrapper_package, flutter_subtitle, percent_indicator; searches across lib/test found none | Confirmed unused in inspected Dart source; transitive packaging effects/dependency graphs not exhaustively measured |
| Uncalled public gesture cancel entry | `TimelineEditorController.cancelActiveGesture`; binding exists but no lib/test callers | Does not coordinate external writes during gestures; private lifecycle cancellation still exists |
| Competing active trim/clipboard implementations | Screen source-range trim versus TimelinePanel trims; subtitle-only versus TimelineClip clipboard | Demonstrated semantic/data disagreement under AUDIT-003 / 004 / 005 |
| Active screen split plus standalone fallback | Screen injects canonical callback (`editor_screen.dart:936–944`); controller delegates at304–311; standalone panel uses fallback | Both exist; current desktop split is not assumed to use the simplified fallback |
| Active dual render systems | Flutter immediate renderer versus FFmpeg proxy/export; static composite versus animated simplified filter | Demonstrated preview/output and keyframed/static disagreements, AUDIT-008 / 010 / 025 |
| Legacy controls still active | ClipBlurSettings, ClipColorAdjustments, chroma | UI/state/preview/export routes exist; they are not declared dead just because effect stacks also exist |

Global TODO/FIXME/HACK/placeholder matches were inspected rather than counted as defects. The active Music placeholder is documented above. Generated Linux template TODOs and Python test mocks do not establish missing production editor logic. No cleanup/removal recommendation is included.

Large-file ownership is relevant only because failures cross their duplicated logic: EditorScreen14,208 lines; VideoPreviewPanel8,385; TimelinePanel6,167; timeline_models4,168; timeline_export_service4,525. The audit does not treat file length alone as a defect.

# TOP TECHNICAL RISKS

| Rank | Findings | Risk and ranking basis |
|---:|---|---|
| 1 | AUDIT-001 | Common editing interaction can silently drop another action and remove its history; direct reproduction, broad document blast radius, poor detectability |
| 2 | AUDIT-002 / 024 | Recovery can discard intact content; export can promote stale saved state. Silent persistence damage, broad reopen impact, conditions explicitly bounded |
| 3 | AUDIT-025 / 026 | Authored animation changes/disappears while render exits successfully; output is structurally valid, difficult to detect in normal happy-path tests |
| 4 | AUDIT-015 | Common 44.1k audio gets unintended timing/pitch change; padded result can pass output validation and desynchronize edits |
| 5 | AUDIT-008 / 010 | Editing preview cannot reliably predict final image; dense playback never completes its proxy while play remains active |
| 6 | AUDIT-006 / 007 / 021 | Valid UI actions break preview ownership, rotation hit routing and color sampling; small-project triggers with direct evidence |
| 7 | AUDIT-017 / 018 | Stop can fail to stop the selected operation and instead cancel unrelated work; native job/progress ownership broad blast radius |
| 8 | AUDIT-003 / 004 / 005 / 009 | Trim/copy semantics silently alter caption or animation data and persist the result |
| 9 | AUDIT-011 / 022 | Tracking overwrites newer mask edits; known-ID account collision deletes managed project backups. Lower-frequency preconditions, serious state impact |
| 10 | AUDIT-012 / 019 | Large-project editing cost is likely unstable; Linux standard launch unavailable. Performance severity requires profiling; Linux configuration failure is confirmed |

This ranking weighs severity, realistic trigger, blast radius, silent detection difficulty and state integrity. It is not a remediation sequence.

# TOP 10 PRE-PRODUCTION BLOCKERS

| Finding ID | Area | Why it is a blocker | Evidence | Confidence |
|---|---|---|---|---|
| AUDIT-001 | Timeline/history | Independent edits can disappear without undo recovery | Real pointer/provider harness; captured session.timeline republishes baseline | Confirmed |
| AUDIT-002 | Project recovery | Opening damaged nested state silently omits content and can destroy intact backup | Real .json/.bak load-save harness | Confirmed |
| AUDIT-024 | Export/persistence | Export completion can revert already saved media edits | Same-owner persisted write-order harness; active background import path | Confirmed disk regression; interrupted loss conditional |
| AUDIT-025 | Animated effects export | Two identical keys alter glow/shadow result instead of preserving constant effect | Actual generated FFmpeg graphs and decoded pixel comparison | Confirmed |
| AUDIT-026 | Effect automation export | Brief authored effect can disappear on long clip | Actual 600s graph with 2→32→2 radius pulse emits sigma2 only | Confirmed |
| AUDIT-015 | Audio/export | Common non-48k source timing/pitch changes silently | Real 44.1/32/48k fixtures; graph ordering | Confirmed |
| AUDIT-010 | Playback fidelity | Dense layers/effects remain incomplete during sustained playback | Proxy reschedule while playRequested and decoder cap 3 | Confirmed code behavior; platform wait unmeasured |
| AUDIT-006 | Preview/effects | Valid project glow duplicates keyed media and throws | Real GIF/project-effect widget reproduction | Confirmed debug/widget; release manifestation unverified |
| AUDIT-008 | Chroma preview/export | Keyed colors differ between displayed composition and final output | Preview math versus real colorkey RGBA fixture | Confirmed |
| AUDIT-018 | Native concurrency | Cancelling one workflow cancels unrelated native jobs; progress is global | No-session FFmpegKit cancel and unmatched global statistics callback | Confirmed API/control flow; full concurrent UI scenario unexecuted |

Additional Major findings remain significant; this list is capped at ten, not presented as the complete stability condition. Linux-specific availability is separately documented under AUDIT-019.

# SCALABILITY / PROJECT SIZE ASSESSMENT

These are source-supported expectations, not measured capacity guarantees. Correctness defects can occur even in a one-clip project.

| Project size | Likely behavior / cost growth | Unmeasured boundaries |
|---|---|---|
| Small:1–5 clips, short timeline, few effects | Data size limits full-document overhead but does not avoid keyed project glow, chroma mismatch, source caption trim, eyedropper, non48k mix or Limiter failure. Four simultaneous decoders can already trigger deferred layers. | Native startup/device/codec compatibility; actual mix handoff and proxy wait |
| Medium:10–30 clips, multiple tracks/effects/audio | More full-document capture/index/fingerprint work per edit; overlapping scenes reach live decoder cap; repeated audio/proxy rerenders and concurrent import/export ownership become relevant. | Input latency, native throughput, audio effects/device behavior |
| Large:50–100+ clips, many tracks/keys, longer duration | Quadratic clip/asset lookup when independently imported; repeated sorting/canonicalization and key evaluation; immutable history retention; native export inputs per clip. Long clips suffer coarse global effect sampling even with few keys. | UI-isolate CPU/GC, decode/input resources, queued audio render freshness, memory |
| Stress:hundreds of elements, heavy overlap, long sessions | Offscreen elements still participate in model/snap/plan rebuilds. Dense proxies process full graphs; many native inputs and reverse buffers can dominate resources. Independent downloads/tracking can overlap without one global ownership model. | Sustained responsiveness, RAM/GPU/native resource growth, filesystem/network-backed media, shutdown and cancellation timing |

Waveforms are currently invalid as a source representation, so their apparent visual presence cannot be used as proof that native analysis scales. Thumbnail/proxy queues/cache bounds reduce some growth, but no measured large-project decoding/waveform/thumbnail benchmark exists here. Reusing one asset and importing one unique asset per clip must be distinguished because only the latter grows the linear asset list with clip count. No FPS, latency, RAM usage, maximum clip count or machine-specific capacity is invented.

# UNKNOWN / UNVERIFIED AREAS

- Packaged Windows release behavior, native Media Foundation decoding/audio device output, precise GlobalKey release manifestation, physical keyboard+pointer interleaving, dialogs and native shutdown timing.
- CI-pinned Flutter 3.41.2 repeat of newer-framework assertions/goldens; installed 3.47.2 results are recorded separately.
- Bundled FFmpegKit 8.1.2 behavior, especially the host 9.0.2 deReverb/anlmdn abort. Native malicious-media parser safety and package CVE provenance were not assessed conclusively.
- MacOS packaging/runtime and Linux intended toolchain. Linux standard-launch configuration is confirmed broken; the host build failure is toolchain-specific.
- Hardware GPU/textures, codecs/HDR/color management, source rotation/aspect metadata, variable-frame-rate and high-frame-rate sources, long-GOP seeking, multichannel/resampling/device drift.
- Corrupt/very large source files, removable/network storage, source mutation during export, actual disk-full/permission/partial native output failures, long reverse memory pressure.
- Full fragmented yt-dlp download cancellation/network restrictions and native embedded Python startup. Python transport tests mocked extraction. Runtime session directories and extra fragment/.ytdl siblings may accumulate after interrupted downloads; this needs real fixtures before being called a confirmed leak ([tools/media_runtime/main.py:94–106](</home/harneet/Work/Coding/App dev/CaptionCraft/tools/media_runtime/main.py:94>); `yt_dlp_bridge.dart:35–60`).
- Actual simultaneous export/proxy/mux cancellation UI and global-statistics interference; API scope is confirmed, timing was not exercised on desktop.
- End-to-end mask edit/trim while tracking and sheet close/reopen job ownership on a real long fixture; replacement race is confirmed from competing writes.
- Firebase emulator/live rule enforcement, controlled-account cloud collision delete route, synchronization outage behavior. Rule text/contract tests are not authorization emulator evidence.
- Raw performance profiling at small/medium/large/stress project sizes; configured resource bounds are not measured aggregate usage.
- Native decoder failure diagnostics: several overlay/audio failures are caught without detailed logs, so a passed model test cannot explain actual device errors. Stack traces/progress/native stderr differ by workflow; this audit does not claim all errors are swallowed.

# FINAL VERDICT

## HIGH RISK

Major unresolved defects affect core editing, preview, audio, export and persistence, with one reproduced Critical lost-edit/history failure. Several outputs can remain structurally valid while disagreeing with authored state, and project recovery/export writes can regress saved content. These failures are sufficient to reject technical stability on the current evidence. The verdict does not imply that every workflow fails or that every suspicious native/security path is exploitable. Unverified hardware/platform areas remain explicit, and the repository has been preserved unchanged.
