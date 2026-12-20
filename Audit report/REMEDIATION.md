# Audit remediation

The three original reports describe the audited checkout at `3247d11`.
This checklist records the corrections to AUDIT-001 through AUDIT-026 without
changing the original report or its evidence. All fixes preserve the existing
project format and ordinary editor workflows; export history adds one optional
timestamp field.

| Finding | Correction | Regression coverage |
| --- | --- | --- |
| AUDIT-001 | External document writes finish the active gesture; stale pointer sessions stop publishing their captured document. Independent edits remain in undo/redo. | `timeline_panel_interaction_test.dart`, `editor_provider_gesture_test.dart` |
| AUDIT-002 | Scoped parse diagnostics distinguish intact recovery candidates from tolerant, partial model loads. Damaged nested data cannot replace an intact backup; saves fail when no intact candidate exists. | `project_persistence_test.dart`, model/legacy parsing suites |
| AUDIT-003 | Source trim maps captions and words through source offsets, speed and reverse. Discarded cues are removed and boundary cues clipped, with atomic timeline/caption undo. | `timeline_source_trim_test.dart`, actual Timing-sheet interaction in `editor_source_trim_integration_test.dart` |
| AUDIT-004 | Timeline clipboard snapshots retain authoritative cue metadata; clone/duplicate/paste preserve word timing, confidence and style. | `timeline_editor_controller_test.dart`, timeline interaction suites |
| AUDIT-005 | Subtitle-only paste shifts each word by the cue's actual timeline displacement. | `timeline_editor_controller_test.dart` |
| AUDIT-006 | Effect preview owns one live media subtree. Effects needing source composition use the exact rendered proxy without cloning keyed controllers. | `preview_effect_ownership_test.dart`, `video_preview_blur_test.dart` |
| AUDIT-007 | Desktop preview painting and hit testing use the same coordinate transform. | `preview_transform_controls_test.dart` |
| AUDIT-008 | Chroma key requests exact FFmpeg composition; the inaccurate live RGB projection was removed. | `preview_effect_ownership_test.dart`, composite planning tests |
| AUDIT-009 | Leading extensions shift effect/mask timing; trims and splits preserve eased interpolation subranges. | `editor_effects_foundation_test.dart`, `timeline_model_regression_test.dart` |
| AUDIT-010 | Complete proxy rendering continues during requested playback. Pending/error status stays visible until the matching composition is active. | `preview_effect_ownership_test.dart`, `timeline_preview_composite_service_test.dart` |
| AUDIT-011 | Tracking has scoped cancellation and generation/input guards. Accepted completion merges into the current mask, preserving newer feather/inversion edits. | `mask_tracking_ownership_test.dart` |
| AUDIT-012 | Gesture updates defer audio planning and full autosave preparation; unchanged track indexes and snap targets are reused. Asset lookup uses maps, overlap checks are linear on sorted lanes, and unchanged caption merges retain identity. | `preview_planning_gesture_test.dart`, large timeline culling tests, final-gesture autosave in `editor_screen_entry_test.dart` |
| AUDIT-013 | Existing graph keys have keyboard selection; keyboard controls select and edit individual Bezier handles with semantics. | `keyframe_graph_keyboard_test.dart`, `keyframe_graph_editor_test.dart` |
| AUDIT-014 | Waveform FFmpeg output maps the generated image and selected audio stream. Missing/loading waveforms show honest status instead of fabricated amplitudes. | Real silent/sine and selected-stream fixtures in `timeline_waveform_cache_test.dart` |
| AUDIT-015 | Pitch/stretch resample to the declared 48 kHz rate before `asetrate`, preserving source layout until channel routing. | Real 32/44.1/48/96 kHz audible-tail fixtures in `native_audio_regression_test.dart` |
| AUDIT-016 | Inspector and backend limiter ranges agree with FFmpeg; invalid persisted extremes are bounded. | Native minimum/maximum/restored-value fixtures in `native_audio_regression_test.dart` |
| AUDIT-017 | Cancellation ownership begins before preparation and is checked across export stages and UI completion. Pre-start Stop cannot launch a renderer or report success later. | `native_operation_cancellation_test.dart` |
| AUDIT-018 | Export, transcription, preview, tracking and downloads cancel only their own sessions/processes and receive their own progress callbacks. | Scoped native cancellation tests and independent simultaneous Linux jobs in `linux_media_adapter_test.dart` |
| AUDIT-019 | Linux gets local startup, a Linux video backend, a GTK save/export close handshake and CLI FFmpeg/ffprobe adapters. CMake confines Python build settings to its process/plugin. | Linux library startup tests, actual Linux build/launch, real media/probe/download/proxy tests |
| AUDIT-020 | Shared escaping handles both FFmpeg filter parser layers, including apostrophes and POSIX backslashes. Filter paths are passed as arguments without shell parsing. | Actual native LUT/ASS/tracking filename fixtures in `ffmpeg_filter_path_test.dart` |
| AUDIT-021 | Eyedropper frame files remain alive until their dialog finishes; failed image loads get an explicit error. | Actual sampling/dialog file lifetime in `frame_reference_lifetime_test.dart` |
| AUDIT-022 | Deletion checks ownership in every readable primary/temp/backup before deleting any file or writing a tombstone. Unknown damaged ownership fails safely. | Owned, foreign, mixed-copy and malformed recovery deletion cases in `project_persistence_test.dart` |
| AUDIT-023 | The obsolete `MyApp` counter smoke test now tests the actual `CaptionCraftApp` startup/recovery route. | `widget_test.dart`, `app_startup_failure_test.dart` |
| AUDIT-024 | Export completion updates history on the latest persisted project through its existing write queue. Independent export clocks preserve later metadata without promoting the captured render document; deleted projects stay deleted. | Stale/new save ordering, recovery clocks, account isolation and deletion in `export_metadata_persistence_test.dart` |
| AUDIT-025 | Animated visual effects retain the same source-preserving composite graph as their static versions. Constant key values have identical rendering. | All twelve composite families and actual Glow/Drop Shadow pixel parity in `animated_effect_native_regression_test.dart` |
| AUDIT-026 | Animation planning uses authored boundaries, Hold edges and output frame rate rather than a global midpoint count. Dense graphs use scoped filter files on Linux when needed. | Long-clip short pulse pixels, Hold/global offsets/dense keys in `animated_effect_native_regression_test.dart`, `effect_animation_plan_test.dart`, `linux_media_adapter_test.dart` |

## Validation and limits

The staged application source was checked in an isolated directory, preserving
the committed package versions apart from Flutter 3.47.2's four SDK-pinned test
dependencies (`matcher`, `meta`, `test_api`, `vector_math`). Those SDK adaptations
are confined to validation and are not part of the commit. Dependency resolution
otherwise retained the existing versions and added the Linux player's nine
packages. The development checkout's earlier dependency upgrades remain local.

| Check | Result |
| --- | --- |
| Flutter analyzer | No issues found |
| Full staged Flutter suite | 660 passed; four pre-existing golden comparisons failed |
| Python media runtime | Four tests passed |
| Linux debug build | Built successfully |
| Linux native startup | Launched with the Linux player registered; isolated 12-second smoke run |

The baseline suite had 564 passing tests and 21 failures on the same host. The
four remaining failures are the asset-pack golden and three UI smoke goldens.
The asset-pack/login/home pixel counts match the baseline (1302/3547/5718).
The phone editor's baseline was 102663 differing pixels; after the intentional
waveform availability change it is 103239. Golden fixtures were not regenerated
against a different SDK. The Discover Material ancestor assertion and the host
FFmpeg `anlmdn` final-block crash were also corrected during validation.

Focused tests include real FFmpeg media, filter graphs, waveform images and
pixel/sample comparisons, in addition to Flutter model and widget tests. The
native host uses Flutter 3.47.2, Dart 3.13.2 and FFmpeg 9; repository CI pins
Flutter 3.41.2. That pinned SDK was unavailable from the attempted official
download endpoint, so no result is claimed for it. Windows, Android and iOS
native binaries were not executed on this Linux host.

Large-document hot paths were reduced and invocation/culling regressions added.
Device frame-time, memory and latency measurements across the audit's proposed
project sizes still require platform profiling; no FPS claim is made here.

Linux runtime requirements and scoped build configuration are described in
[`docs/media-runtime.md`](../docs/media-runtime.md).

## Merge into the 0.12 line

The fixes were merged onto the 0.12 branch, which had already replaced parts of
the audited code. Differences from the table above:

- AUDIT-017/018: the 0.12 line already scopes cancellation and progress with
  `MediaJob` (per-session attach/detach, cancel-before-start). That model was
  kept; `FFmpegOperation` was not taken. Mask tracking now takes a `MediaJob`,
  the export screen re-checks cancellation between its final stages, and the
  download/import backends refuse to start a job that was cancelled first.
- AUDIT-019: Linux keeps the 0.12 approach (FFmpegKit's own Linux plugin, the
  bundle `lib/` on `LD_LIBRARY_PATH`, the runner's existing close handshake and
  CMake site-packages handling). The CLI FFmpeg/ffprobe adapters, the Linux
  filter-script files and their two Linux adapter test files were not taken.
- AUDIT-001: commands that group several edits (split every track) use
  `EditorNotifier.runAsSingleEdit`, and drag-to-reorder tracks publishes as
  part of its gesture, so the new gesture-ownership rule keeps them one undo
  step. Ripple, roll and slide trims added in 0.12 publish as gesture
  updates. Slip (Timing sheet) goes through the source-trim path, so it
  remaps linked captions like AUDIT-003.
- AUDIT-004/005/007 and the waveform stream mapping in AUDIT-014 were already
  fixed on the 0.12 line; its versions were kept.
- The phone editor golden was regenerated for the waveform availability change
  (AUDIT-014): fabricated waveform bars are no longer drawn.
