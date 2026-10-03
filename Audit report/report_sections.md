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

@@MAJOR_MATRIX@@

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

Bounded mechanisms were found: timeline viewport culling, three live source-decoder cap, bounded GIF resources, preview-audio cache8/512MiB, composite cache4/1GiB, source-capability cache256, and removal of deleted clip keys. The decoder cap creates a correctness compromise under AUDIT-010; it is not evidence of unbounded decoding. Cache limits are configured values, not measured application RAM usage.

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

@@EFFECT_TABLE@@

## Keyframe and graph contract status

@@KEYFRAME_TABLE@@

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
- Several graph/effect/Discover/inspector/Creator Lab tests hit newer-Flutter ListTile/DecoratedBox or semantics assertions. Debug compatibility fails on installed3.47.2; CI3.41.2 behavior was not retested.
- Four golden tests differ on the installed toolchain, including asset-pack0.38% mismatch. These are not independent functional defects.
- deReverb filter compatibility aborts host FFmpeg n9.0.2 with heap-corruption diagnostics. A minimal standalone anlmdn graph also aborted that build. Bundled8.1.2 behavior remains unknown; this is not classified as a proved packaged-app crash.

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
| Confirmed unreferenced production widget | `lib/shared/widgets/loading_overlay.dart:5`; repository search found only its own declaration/constructor | No active editor route uses it; no runtime defect attributed to absence of usage |
| Production-unreachable screen, used by tests | `lib/features/quota/screens/quota_exhausted_screen.dart:6`; only importer is `test/ui_visual_smoke_test.dart:20` | Its golden does not establish an actual reachable application workflow |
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
| 4 | AUDIT-015 | Common44.1k audio gets unintended timing/pitch change; padded result can pass output validation and desynchronize edits |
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
| AUDIT-026 | Effect automation export | Brief authored effect can disappear on long clip | Actual600s graph with2→32→2 radius pulse emits sigma2 only | Confirmed |
| AUDIT-015 | Audio/export | Common non48k source timing/pitch changes silently | Real44.1/32/48k fixtures; graph ordering | Confirmed |
| AUDIT-010 | Playback fidelity | Dense layers/effects remain incomplete during sustained playback | Proxy reschedule while playRequested and decoder cap3 | Confirmed code behavior; platform wait unmeasured |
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
- CI-pinned Flutter3.41.2 repeat of newer-framework assertions/goldens; installed3.47.2 results are recorded separately.
- Bundled FFmpegKit8.1.2 behavior, especially the host9.0.2 deReverb/anlmdn abort. Native malicious-media parser safety and package CVE provenance were not assessed conclusively.
- MacOS packaging/runtime and Linux intended toolchain. Linux standard-launch configuration is confirmed broken; the host build failure is toolchain-specific.
- Hardware GPU/textures, codecs/HDR/color management, source rotation/aspect metadata, variable-frame-rate and high-frame-rate sources, long-GOP seeking, multichannel/resampling/device drift.
- Corrupt/very large source files, removable/network storage, source mutation during export, actual disk-full/permission/partial native output failures, long reverse memory pressure.
- Full fragmented yt-dlp download cancellation/network restrictions and native embedded Python startup. Python transport tests mocked extraction. Runtime session directories and extra fragment/.ytdl siblings may accumulate after interrupted downloads; this needs real fixtures before being called a confirmed leak (`tools/media_runtime/main.py:94–106`; `yt_dlp_bridge.dart:35–60`).
- Actual simultaneous export/proxy/mux cancellation UI and global-statistics interference; API scope is confirmed, timing was not exercised on desktop.
- End-to-end mask edit/trim while tracking and sheet close/reopen job ownership on a real long fixture; replacement race is confirmed from competing writes.
- Firebase emulator/live rule enforcement, controlled-account cloud collision delete route, synchronization outage behavior. Rule text/contract tests are not authorization emulator evidence.
- Raw performance profiling at small/medium/large/stress project sizes; configured resource bounds are not measured aggregate usage.
- Native decoder failure diagnostics: several overlay/audio failures are caught without detailed logs, so a passed model test cannot explain actual device errors. Stack traces/progress/native stderr differ by workflow; this audit does not claim all errors are swallowed.

# FINAL VERDICT

## HIGH RISK

Major unresolved defects affect core editing, preview, audio, export and persistence, with one reproduced Critical lost-edit/history failure. Several outputs can remain structurally valid while disagreeing with authored state, and project recovery/export writes can regress saved content. These failures are sufficient to reject technical stability on the current evidence. The verdict does not imply that every workflow fails or that every suspicious native/security path is exploitable. Unverified hardware/platform areas remain explicit, and the repository has been preserved unchanged.
