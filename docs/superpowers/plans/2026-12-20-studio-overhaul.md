# CaptionCraft Studio 1.0 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn CaptionCraft 0.12 into "Studio 1.0": bring in all unmerged work, add the editing tools that CapCut, Resolve, Premiere and LumaFusion have and CaptionCraft lacks, ship on Android, iOS, macOS, Windows and Linux.

**Architecture:** Every new tool is a pure, unit-tested planner in `lib/features/editor/services/` or an FFmpeg analysis service in `lib/core/utils/` (argument builder + log/PCM parser, tested without FFmpeg), wired into the editor through one undoable timeline commit. Cutting reuses `TimelineRangeRemoval` / `TimelineEditorController.splitClip`; nothing writes the timeline directly.

**Tech Stack:** Flutter 3.41.2, Dart 3.11, Riverpod, ffmpeg_kit_flutter_new 4.6.x, flutter_test.

**Spec:** the owner's request (2026-12-20): "the greatest video editor for all platforms ... so many working features ... actual editing features ... nothing should be broken, nothing should crash ... get me the release."

## Research (2026-12-20)

Sources: CapCut desktop guide, PetaPixel on Resolve 20 and Premiere 25.2, LumaFusion App Store listing.
CaptionCraft already has: multitrack, ripple/roll/slide/slip, keyframes + graph, speed ramps, chroma key, masks, tracking, LUTs, color wheels/curves, scopes, auto captions, translation, TTS, voiceover, remove pauses, auto reframe, export presets, deshake toggle.
Gaps that top editors have and CaptionCraft lacks (this plan):

| Gap | Seen in |
| --- | --- |
| Automatic beat detection + cut-to-beat | Resolve 20 AI Detect Music Beats, CapCut auto beat |
| Scene-cut detection / split at scenes | CapCut split scene, Resolve scene cut detector |
| Text-based (transcript) editing + filler-word cuts | CapCut transcript editing + filler removal, Premiere text-based editing |
| Sync clips by audio (multicam prep) | LumaFusion Multicam Studio, Resolve multicam |
| Split-screen / PiP layouts | CapCut, VN, LumaFusion |
| Framing guides (thirds, safe areas, social UI) | LumaFusion grids and guides |
| Clip colour labels | CapCut labels, Premiere/Resolve clip colours |
| Audio-only export, frame snapshot, FCPXML/EDL interchange, chapter list | CapCut audio-only export, LumaFusion XML export to Final Cut |
| Smooth (optical-flow) slow motion | CapCut optical flow, Resolve |
| Blend modes on overlays | Premiere, Resolve, CapCut |

## Global Constraints

- Flutter 3.41.2, committed lockfile (`flutter pub get --enforce-lockfile`); no new pub dependencies.
- `dart format lib test` clean, `flutter analyze` clean, `flutter test` green before every push (CI enforces).
- Every edit is one undo step; locked tracks are never moved; failures surface as a readable message, never an exception.
- Do not break 0.12 behaviour or project files: new model fields are optional with defaults and round-trip through toJson/fromJson.
- Commits as `Claude <noreply@anthropic.com>` with the Co-Authored-By trailer.

## Review Focus

- Clip without audio stream / audio-only clip given to a video tool: readable error, no crash.
- Reversed, frozen or speed-changed clips: source→timeline time mapping honours rate; reversed/frozen refused like Remove Pauses.
- Locked tracks and empty selections: command disabled or explained.
- Very long media (1 h): analysis streams/decimates; no O(n²) on samples.
- Analysis cancelled by closing the sheet: no setState after dispose, temp files deleted.

---

### Task 0: Bring in unmerged work (subagent)
Merge `fix/audit-findings-20261003` (AUDIT-001..026) into `claude/modest-noether-23gfrv` keeping both sides' behaviour; noether's Linux FFmpegKit loading wins over the audit's CLI adapter where they overlap. Analyzer clean, full suite green.

### Task 1: Beat detection + cut to beat
- Create `lib/core/utils/beat_detection_service.dart`: `BeatDetector.detect(Float32List mono, int sampleRate) -> BeatAnalysis{double bpm, List<Duration> beats}` (spectral-flux onset envelope, autocorrelation tempo 60–200 BPM, dynamic-programming beat tracking); `BeatDetectionService.analyse(clip, path)` decodes with FFmpeg to 11025 Hz mono f32le temp file.
- Create `lib/features/editor/services/timeline_beat_tools.dart`: `beatMarkers(clip, beats, {every})`, `cutAtBeats(timeline, clipIds, beats)` -> split points.
- Tests: synthetic 120 BPM click track ±2 BPM and beats within 30 ms; silence -> no beats; every-2nd-beat thinning.

### Task 2: Scene detection
- `lib/core/utils/scene_detection_service.dart`: args `select='gt(scene,T)',showinfo`, `parseLog` -> source times; map to timeline with rate; min gap 0.5 s.
- Tests: parser on recorded showinfo lines; mapping with speed 2x and source offset.

### Task 3: Transcript editing + filler cuts
- `lib/features/editor/services/transcript_editing.dart`: words from captions -> `TranscriptWord{text,start,end,cueId}`; `spansForWords(selected, {padding})` merges adjacent; `fillerSpans(entries, fillers)`.
- Sheet `transcript_editor_sheet.dart`: tap words to strike, "Cut N words" applies `removeTimeRanges`.
- Tests: adjacency merge, filler matching ("um", "uh", "you know" as phrase), punctuation stripping.

### Task 4: Sync by audio
- `lib/core/utils/audio_sync_service.dart`: `AudioSync.offset(Float32List ref, Float32List other, int rate, {maxLag}) -> ({Duration offset, double confidence})` via envelope cross-correlation (FFT not needed at 200 Hz envelopes).
- Command moves selected clips on other tracks so their audio lines up with the reference; refuses on locked tracks or low confidence.
- Tests: shifted noise burst recovered within one envelope frame; unrelated signals -> low confidence.

### Task 5: Layouts, guides, labels
- `lib/features/editor/services/layout_templates.dart`: templates (side-by-side, top/bottom, 3-up, 2×2, PiP corners) -> `TimelineTransform` + crop per selected visual clip.
- Preview guides overlay (thirds, centre, title/action safe, 9:16 social UI) toggled from the preview.
- `TimelineClip.colorLabel` (optional) shown on timeline clips; set from clip menu.

### Task 6: Export extras
- Audio-only export (M4A/AAC, MP3, WAV, FLAC), PNG frame snapshot, FCPXML 1.10 + CMX3600 EDL writer (`timeline_interchange_export.dart`), YouTube chapter list from chapter markers.

### Task 7: Smooth slow motion + blend modes
- `TimelineClip.smoothSlowMotion` -> `minterpolate` (or `framerate` blend fallback) for rate < 1 in export; `TimelineClip.blendMode` -> `blend` filter for overlay layers in export.

### Task 8: Studio hub + UI refresh
- One "Studio tools" entry on the dock and desktop toolbar listing Tasks 1–7; visual refresh of the home screen and editor chrome.

### Task 9: macOS target + release pipeline (subagent)
- `flutter create --platforms=macos .`, entitlements (files, network, mic), `build-macos-release.yml`, release workflow that gathers all platform artifacts into one draft release via workflow_dispatch.

### Task 10: Bug hunt + release
- Run on Linux desktop (Xvfb), exercise every new sheet; code-review / find-bugs pass; CI on all platforms; draft pre-release.
