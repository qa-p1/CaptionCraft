import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Desktop builds (Windows, Linux, macOS) share the mouse-and-keyboard
/// workspace, a local-only library and native window-close handling.
bool get isDesktopPlatform =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS);

/// Root for projects, imported media and caches.
///
/// Linux keeps app data in XDG data home (`~/.local/share/<app id>`): the
/// Documents folder is user-facing and, on minimal desktops without
/// `xdg-user-dirs`, does not resolve at all. Every other platform keeps its
/// existing location so current libraries are found where they already are.
Future<Directory> appDataDirectory() async {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.linux) {
    final directory = await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    return directory;
  }
  return getApplicationDocumentsDirectory();
}
