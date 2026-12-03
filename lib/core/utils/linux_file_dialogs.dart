import 'dart:io';
import 'dart:typed_data';

import 'package:dbus/dbus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;

/// Thrown instead of hanging when Linux has no file-dialog service.
class LinuxFileDialogUnavailable implements Exception {
  const LinuxFileDialogUnavailable();

  @override
  String toString() =>
      'File dialogs need the desktop portal. Install xdg-desktop-portal-gtk '
      '(or xdg-desktop-portal-kde) and restart CaptionCraft.';
}

/// file_picker opens Linux dialogs through the XDG desktop portal over
/// D-Bus. Desktops without the portal (minimal window managers, some
/// containers) never answer, so the call would hang with no feedback.
///
/// This wrapper checks for the portal once. When it is missing, opening
/// files fails fast with an install hint, and saving falls back to
/// `~/Videos/CaptionCraft` (or `~/CaptionCraft`) so exports still work.
class PortalAwareFilePicker extends FilePicker {
  PortalAwareFilePicker(
    this._inner, {
    Future<bool> Function()? portalAvailable,
    String? homeDirectory,
  }) : _probe = portalAvailable ?? probePortal,
       _home = homeDirectory ?? Platform.environment['HOME'] ?? '/tmp';

  static const portalName = 'org.freedesktop.portal.Desktop';

  final FilePicker _inner;
  final Future<bool> Function() _probe;
  final String _home;
  Future<bool>? _available;

  /// The last path [saveFile] chose without asking, so the caller can say
  /// where the file went. Cleared on every [saveFile] call.
  static String? lastFallbackSavePath;

  Future<bool> get _portal => _available ??= _probe();

  static Future<bool> probePortal() async {
    if ((Platform.environment['DBUS_SESSION_BUS_ADDRESS'] ?? '').isEmpty &&
        !File('/run/user/${_uid()}/bus').existsSync()) {
      return false;
    }
    DBusClient? client;
    try {
      client = DBusClient.session();
      final bus = client;
      Future<bool> check() async =>
          await bus.nameHasOwner(portalName) ||
          (await bus.listActivatableNames()).contains(portalName);
      return await check().timeout(const Duration(seconds: 3));
    } catch (_) {
      return false;
    } finally {
      try {
        await client?.close();
      } catch (_) {
        // Closing a half-open connection is best-effort.
      }
    }
  }

  static String _uid() {
    try {
      final result = Process.runSync('id', ['-u']);
      return (result.stdout as String).trim();
    } catch (_) {
      return '';
    }
  }

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    @Deprecated('Has no effect.') bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    if (!await _portal) throw const LinuxFileDialogUnavailable();
    return _inner.pickFiles(
      dialogTitle: dialogTitle,
      initialDirectory: initialDirectory,
      type: type,
      allowedExtensions: allowedExtensions,
      onFileLoading: onFileLoading,
      compressionQuality: compressionQuality,
      allowMultiple: allowMultiple,
      withData: withData,
      withReadStream: withReadStream,
      lockParentWindow: lockParentWindow,
      readSequential: readSequential,
    );
  }

  @override
  Future<List<String>?> pickFileAndDirectoryPaths({
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
  }) async {
    if (!await _portal) throw const LinuxFileDialogUnavailable();
    return _inner.pickFileAndDirectoryPaths(
      initialDirectory: initialDirectory,
      type: type,
      allowedExtensions: allowedExtensions,
    );
  }

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) async {
    if (!await _portal) throw const LinuxFileDialogUnavailable();
    return _inner.getDirectoryPath(
      dialogTitle: dialogTitle,
      lockParentWindow: lockParentWindow,
      initialDirectory: initialDirectory,
    );
  }

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    lastFallbackSavePath = null;
    if (await _portal) {
      return _inner.saveFile(
        dialogTitle: dialogTitle,
        fileName: fileName,
        initialDirectory: initialDirectory,
        type: type,
        allowedExtensions: allowedExtensions,
        bytes: bytes,
        lockParentWindow: lockParentWindow,
      );
    }
    final path = fallbackSavePath(fileName ?? 'CaptionCraft');
    if (bytes != null) await File(path).writeAsBytes(bytes, flush: true);
    lastFallbackSavePath = path;
    return path;
  }

  /// A new, non-clashing path for [fileName] in the default export folder.
  String fallbackSavePath(String fileName) {
    final videos = Directory(p.join(_home, 'Videos'));
    final directory = Directory(
      p.join(videos.existsSync() ? videos.path : _home, 'CaptionCraft'),
    )..createSync(recursive: true);
    final base = p.basenameWithoutExtension(fileName);
    final extension = p.extension(fileName);
    var candidate = p.join(directory.path, fileName);
    for (var n = 2; File(candidate).existsSync(); n++) {
      candidate = p.join(directory.path, '$base ($n)$extension');
    }
    return candidate;
  }
}
