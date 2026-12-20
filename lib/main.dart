import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app.dart';
import 'core/utils/desktop_window_close_service.dart';
import 'firebase_options.dart';
import 'core/utils/platform_info.dart';
import 'package:video_player_media_kit/video_player_media_kit.dart';
import 'package:file_picker/file_picker.dart';
import 'core/utils/linux_file_dialogs.dart';

/// Desktop builds without a provisioned Firebase app open the local library.
/// Mirrors [isDesktopPlatform] so the choice can be tested per platform.
bool shouldLaunchLocalDesktop({
  required TargetPlatform platform,
  required bool firebaseConfigured,
}) =>
    !firebaseConfigured &&
    (platform == TargetPlatform.windows ||
        platform == TargetPlatform.linux ||
        platform == TargetPlatform.macOS);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  DesktopWindowCloseService.initialize();

  // Browsing stock media can otherwise leave hundreds of full-size thumbnails
  // in Flutter's process-wide cache. Keep a bounded working set so returning
  // to the editor does not carry that memory (and heat) for the whole session.
  PaintingBinding.instance.imageCache
    ..maximumSize = 180
    ..maximumSizeBytes = 64 * 1024 * 1024;

  // Linux has no first-party video_player backend; media_kit (libmpv)
  // provides one. Other platforms keep their native players.
  VideoPlayerMediaKit.ensureInitialized(linux: true);
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.linux) {
    FilePicker.platform = PortalAwareFilePicker(FilePicker.platform);
  }

  var launchMode = CaptionCraftLaunchMode.cloud;
  if (isDesktopPlatform &&
      shouldLaunchLocalDesktop(
        platform: defaultTargetPlatform,
        firebaseConfigured:
            DefaultFirebaseOptions.isConfiguredForCurrentPlatform,
      )) {
    // This repository has no provisioned Firebase desktop application. Run a
    // truthful local-first editor on desktop instead of crashing at startup or
    // inventing credentials from another platform.
    launchMode = CaptionCraftLaunchMode.localDesktop;
  } else {
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      try {
        await FirebaseAppCheck.instance.activate(
          providerAndroid: kDebugMode
              ? const AndroidDebugProvider()
              : const AndroidPlayIntegrityProvider(),
          providerApple: kDebugMode
              ? const AppleDebugProvider()
              : const AppleAppAttestWithDeviceCheckFallbackProvider(),
        );
      } catch (error, stackTrace) {
        // Core auth and local editing remain available. Services that require
        // App Check (when enforced for Firebase cloud data) will reject
        // requests with their own actionable message.
        if (kDebugMode) {
          debugPrint('Firebase App Check activation failed: $error');
          debugPrintStack(stackTrace: stackTrace);
        }
      }
    } catch (error, stackTrace) {
      // Do not terminate before Flutter can render a useful recovery message.
      // The detailed exception remains in development logs without exposing
      // configuration values in the user-facing UI.
      if (kDebugMode) {
        debugPrint('Firebase initialization failed: $error');
        debugPrintStack(stackTrace: stackTrace);
      }
      launchMode = CaptionCraftLaunchMode.startupFailure;
    }
  }

  runApp(ProviderScope(child: CaptionCraftApp(launchMode: launchMode)));
}
