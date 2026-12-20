# Embedded media downloader

Instagram extraction uses the maintained [yt-dlp package](https://github.com/yt-dlp/yt-dlp). YouTube uses yt-dlp first; youtube_explode_dart remains a fallback for inspection and previously saved legacy formats. Website parsing belongs to those packages.

`assets/media_runtime.zip` contains `tools/media_runtime/main.py`, yt-dlp 2026.8.19 and certifi 2026.7.22, including their wheel license metadata. [Serious Python](https://github.com/flet-dev/serious-python) embeds CPython in the application. End users do not install Python or configure a server.

Rebuild the pinned asset from the repository root:

```sh
python tools/build_media_runtime.py
```

Only pure Python wheels enter the asset. Native CPython libraries are supplied by the platform plugin during the normal Flutter build. Android's Gradle wrappers and the iOS Podfile provide the plugin's site-packages location; the small per-platform marker packages keep the plugin archives valid while application dependencies load from the shared Flutter asset. Android extracts native libraries and builds the Python bridge with NDK 28.2.13676358. In Android Studio builds that bypass the Gradle wrapper, set `SERIOUS_PYTHON_SITE_PACKAGES` to the absolute `tools/media_runtime/site-packages` directory.

The bridge starts lazily on loopback with an ephemeral port and a session token. Requests only support Instagram and YouTube HTTPS URLs. Transfers send byte progress, have inactivity deadlines, enforce size limits, use isolated operation IDs, and signal cancellation to the worker. YouTube split streams are combined with the existing FFmpeg service. Instagram prefers the progressive video supplied by yt-dlp so an adaptive video-only representation does not silently discard audio.

Startup fixes and verification are recorded in [Downloader startup repair](archive/downloader-startup-fix.md).

Run transport and service regressions:

```sh
python -m unittest tools/test_media_runtime.py
flutter test test/yt_dlp_bridge_test.dart test/instagram_download_service_test.dart test/youtube_download_service_test.dart
```

Live checks during this change successfully inspected Instagram Reel `Chunk8-jurw`, read media bytes with HTTP 200, and downloaded YouTube `jNQXAC9IVRw` audio with byte progress. These checks used the packaged Python dependencies on the development machine. They do not substitute for an on-device test of the native Flutter bridge. Site removals, private posts, login requirements and rate limits still produce explicit errors.

## Linux desktop media runtime

Linux launches the local project library when Firebase is unconfigured. The
`video_player_media_kit` backend is enabled only for Linux; other platforms keep
their existing video-player implementations. Linux playback requires the
system's `libmpv` shared library.

Rendering, waveform extraction, probing, tracking, downloads and transcription
use the same FFmpegKit API as the other platforms. The Linux plugin ships its
own `libffmpegkit.so`; the GTK runner re-executes once with the bundle's `lib/`
directory on `LD_LIBRARY_PATH` so the plugin and FFmpeg's codec libraries load
from the bundle rather than from the build machine. The
[Linux workflow](../.github/workflows/build-linux-release.yml) lists the extra
codec libraries the bundle ships.

Each media workflow owns its native sessions through `MediaJob`: cancelling an
export, transcription, preview, tracking job or download stops only that job's
sessions, and a job cancelled before it starts never launches FFmpeg. Filter
paths (LUTs, ASS subtitles, caption fonts, tracking templates) are escaped for
both FFmpeg parser layers, so apostrophes, colons and backslashes in file names
are safe.

When `SERIOUS_PYTHON_SITE_PACKAGES` is unset, the Linux CMake build points
Serious Python at an empty directory inside the build tree, scoped to that CMake
process. An explicitly provided directory still takes precedence.

Build and launch from the generated bundle:

```sh
flutter build linux --debug
build/linux/x64/debug/bundle/caption_craft
```

The Linux GTK runner asks the editor and export screens before closing the
window, so local saves and export cancellation can finish.
