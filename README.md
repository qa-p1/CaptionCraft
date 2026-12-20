# CaptionCraft

A local-first video editor for Android, iOS, macOS, Windows and Linux. Cut a
multi-track timeline, create word-timed captions, narrate, score and export.
Connect your own AI and media services only when you need them.

[Release notes](docs/releases/v1.0.0.md) · [API setup](docs/connected-services.md) ·
[Report a bug](https://github.com/qa-p1/CaptionCraft/issues) · [GPL-3.0-or-later](LICENSE)

## Release status

**v1.0.0 "Studio" / build 2010** is a pre-release for testing. See the
[release notes](docs/releases/v1.0.0.md)
for the exact runs, what was verified and what still needs real-device QA.
Build success does not establish store approval.

| Platform | Artifact | Installation / limitations |
| --- | --- | --- |
| Android 7.0+ | Signed APKs: arm64-v8a, armeabi-v7a, x86_64 | ARM64 suits most current phones. The AAB is for Play Console, not direct installation. |
| Windows x64 | Portable ZIP | Extract completely; run caption_craft.exe beside its DLLs and data folder. Local projects/keys only; no cloud login. |
| Linux x64 | Portable tar.gz | Needs GTK 3, libsecret, json-glib and **libmpv** from your distribution; file dialogs use the XDG desktop portal. Local projects/keys only. |
| macOS 11+ (Apple silicon and Intel) | **Unsigned** universal ZIP | Not notarized: see [Opening the macOS app](#opening-the-macos-app). Local projects/keys only; projects live in Documents/CaptionCraft. |
| iOS 15+ | **Unsigned** IPA | Requires Apple signing/provisioning. Not directly installable or an App Store/TestFlight release. |

Desktop builds are unsigned portable applications, not installers. Back up
important projects/media before upgrading; do not uninstall merely to bypass an
Android signing-certificate mismatch.

### Opening the macOS app

The macOS build is ad-hoc signed, not signed with an Apple Developer ID or
notarized, so Gatekeeper blocks the first launch of a downloaded copy.

1. Unzip `CaptionCraft-vX.Y.Z-macOS-universal.zip` and move **CaptionCraft.app**
   to Applications.
2. Open it once. When macOS says it cannot verify the app:
   - macOS 14 and earlier: Control-click (right-click) the app, choose **Open**,
     then **Open** again.
   - macOS 15 and later: open **System Settings → Privacy & Security**, scroll to
     the CaptionCraft message and choose **Open Anyway**.
3. Or clear the download quarantine in Terminal, then open it normally:

   ```sh
   xattr -dr com.apple.quarantine /Applications/CaptionCraft.app
   ```

macOS asks once for access to Documents (where projects live) and to the
microphone the first time you record a voiceover. API keys go to your login
keychain; after an update macOS may ask whether CaptionCraft can use them,
choose **Always Allow**.

## Features

- **Studio tools** in one searchable hub: **edit by transcript** (delete words
  to cut, filler words in one tap), **detect beats** and cut to the music,
  **split scenes**, **sync clips by audio**, split-screen and
  picture-in-picture **layouts**, **framing guides** and **colour labels**.
- **Blend modes** for overlays and **smooth (motion-interpolated) slow motion**.
- Export **audio only** (AAC, MP3, WAV, FLAC), a **PNG frame**, **FCPXML 1.10**
  and **CMX3600 EDL** timelines, and **YouTube chapters**.
- Multi-track timelines with video, audio, overlays, text, effects, transitions and keyframes.
- Ripple, roll and slide trims with per-track sync lock, and **auto reframe** that
  follows a subject into 9:16, 4:5, 1:1 or 16:9.
- Speed changes, **speed ramps** (Montage, Hero, Bullet, Flash in/out, Glide), reverse, freeze and slip.
- **Remove pauses**: find silences and jump-cut every track at once, captions included.
- Automatic or manual captions, per-cue styling, karaoke timing, SRT/VTT import/export
  and **caption translation** into any language.
- **Voiceover** recording, **text-to-speech narration**, a searchable **music** library
  and sound effects, with audio meters.
- Export presets (Social, Best quality, Small file, GIF) in H.264, HEVC or animated GIF.
- Undo/redo, autosave, account-scoped local projects and supported cloud sync.
- Desktop keyboard controls on macOS, Windows and Linux (⌘ replaces Ctrl on macOS), and
  save-before-close handling on Windows and Linux.

## Get started

1. Open CaptionCraft. Sign in on Android/iOS; macOS, Windows and Linux open in local desktop mode.
2. Choose **Set up services** or **Skip for now**.
3. Import local media, edit your timeline, add captions, and export.

Local import, editing, manual captions, and export require no API keys.
Return to **Settings → Connected services** from Home or Profile at any time.

| Optional service | Enables | Get a key |
| --- | --- | --- |
| Groq | Automatic captions, caption translation, text to speech | [Groq console](https://console.groq.com/keys) |
| GIPHY | GIFs and stickers | [Developer dashboard](https://developers.giphy.com/dashboard/) |
| Pexels | Stock photos and videos | [Pexels API](https://www.pexels.com/api/) |
| Pixabay | Stock images and videos | [Pixabay API](https://pixabay.com/api/docs/) |

Provider links open the native browser. Provider signup/approval may take longer
than the two-minute in-app setup; your provider's quotas and charges apply.
There is no .env file, embedded developer key, or transcription proxy to configure.

Keys are encrypted before cloud backup and remembered in device secure storage.
**Keep your recovery code:** another device may need it once to unlock the backup.
macOS, Windows and Linux keys stay on that computer only. See [setup, privacy and recovery](docs/connected-services.md).

## Desktop shortcuts

Press **Shift+/** (`?`) for in-app shortcut help. Editor shortcuts do not replace
normal typing in text fields.

| Action | Shortcut |
| --- | --- |
| Play / pause | Space |
| Step backward / pause / play forward | J / K / L |
| Step backward / forward | Left / Right |
| Previous / next edit point | Up / Down |
| Undo / redo | Ctrl+Z / Ctrl+Shift+Z or Ctrl+Y |
| Save / export / import | Ctrl+S / Ctrl+E / Ctrl+I |
| Split at playhead | Ctrl+B |
| Work-area in / out / clear | I / O / Alt+X |
| Toggle snapping / add marker / fullscreen | N / M / F |

J steps backward; it is not reverse shuttle playback. CaptionCraft does not
claim feature parity with professional desktop editors.

## Media and service limitations

- Instagram can deny anonymous access even to public posts/Reels. Private,
  removed, login-required, and rate-limited content is not guaranteed downloadable.
- Automatic captions send selected audio to Groq; translation sends caption
  text and text to speech sends your script. Stock searches send the query and
  corresponding key to their provider.
- Background-video, overlay, LUT, and local SFX packs are separate optional downloads.
  Opening Elements fetches only the small public descriptor; media downloads
  start when requested. Packs may not yet be published.
- Selected stock items and LUTs are copied into durable project media. Sound
  effects and music retain source/license attribution; check licenses for your own use.
- Openverse sound and music search requires no API key. The inspected Fairlight
  sound library is not redistributed.

## Build from source

Use **Flutter 3.41.2**, the committed lockfile, and your platform's native toolchain:
Android SDK/JDK, macOS with Xcode and CocoaPods for iOS and macOS, Visual Studio
C++ desktop tools for Windows, or on Linux `clang cmake ninja-build pkg-config libgtk-3-dev libsecret-1-dev
libjson-glib-dev libmpv-dev`.

```sh
git clone https://github.com/qa-p1/CaptionCraft.git
cd CaptionCraft
flutter pub get --enforce-lockfile
flutter run
```

```sh
flutter analyze
flutter test
flutter build apk --release --split-per-abi
flutter build windows --release
flutter build linux --release
# On macOS:
flutter build ios --release --no-codesign
flutter build macos --release   # universal CaptionCraft.app, ad-hoc signed
```

The macOS app lands in `build/macos/Build/Products/Release/CaptionCraft.app`.
Zip it with `ditto -c -k --keepParent` (plain `zip` breaks the bundle's
signature). The build needs network access the first time: the FFmpegKit and
embedded-Python plugins download their macOS frameworks during `pod install`.

### Release builds

Every platform is built by GitHub Actions. Push a `release/**` branch, or run
the [Release workflow](.github/workflows/release.yml) by hand, to validate the
commit, build Android, iOS, Windows, Linux and macOS from it, and create one
draft pre-release **CaptionCraft vX.Y.Z** (version from `pubspec.yaml`, notes
from `docs/releases/vX.Y.Z.md`, plus `SHA256SUMS`). The `vX.Y.Z` tag is created
on that commit when the draft is published. Rerunning replaces the draft;
platforms whose build failed are listed at the top of the notes.

Android release signing requires your own `android/key.properties` and keystore;
missing signing configuration fails rather than using a debug key.
Windows native archive versions/hashes are pinned in the
[Windows workflow](.github/workflows/build-windows-release.yml); the
[Linux workflow](.github/workflows/build-linux-release.yml) shows the extra codec
libraries the Linux bundle ships.
For your own distribution, provision your Firebase project/client options and
deploy its owner-scoped Firestore rules. Never commit signing material or API keys.

## Documentation and contributing

- [v0.12.0 release notes](docs/releases/v0.12.0.md) · [v0.11.0](docs/releases/v0.11.0.md) · [v0.10.0](docs/releases/v0.10.0.md)
- [Connected services and encrypted backups](docs/connected-services.md)
- [Editor architecture](docs/editor_architecture.md) and [roadmap](docs/editor_core_roadmap.md)
- [Effects, color and audio](docs/editor_effects_audio_status.md) · [Media runtime](docs/media-runtime.md)
- [Asset-pack publishing](docs/asset-pack-deployment.md), [LUTs](docs/lut-pack.md), [sound effects](docs/sfx-library.md)
- [Archive](docs/archive/): dated audits, plans and hand-off notes kept for history
- [Audit findings and remediation](<Audit report/REMEDIATION.md>)

For bug reports, include app version, OS/device, reproduction steps and sanitized
logs. Never post API keys, recovery codes, signing files, or private media.
Keep changes focused and include regression tests. Contributions to
CaptionCraft-owned code are accepted under GPL-3.0-or-later.

## License

CaptionCraft-owned code is licensed under **GNU GPL version 3 or later**; see
[LICENSE](LICENSE). You may use, study, modify and redistribute it under those
terms.

Third-party components, fonts and imported media retain their original licenses;
see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Licensing the application
does not replace the corresponding-source obligations of its native libraries.
