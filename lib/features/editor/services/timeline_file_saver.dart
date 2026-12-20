import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/utils/platform_info.dart';

/// Saves a small text deliverable and returns where it went, or null when the
/// person cancelled the save dialog.
typedef TimelineFileSaver =
    Future<String?> Function({
      required String fileName,
      required String extension,
      required String contents,
    });

/// The app's save flow for text exports, the same one captions use: a save
/// dialog on desktop, CaptionCraft/exports in app storage on phones.
Future<String?> saveTimelineTextFile({
  required String fileName,
  required String extension,
  required String contents,
}) async {
  final name = '$fileName.$extension';
  String? destination;
  if (Platform.isAndroid || Platform.isIOS) {
    final base = Platform.isAndroid
        ? (await getExternalStorageDirectory() ?? await appDataDirectory())
        : await appDataDirectory();
    final directory = Directory(p.join(base.path, 'CaptionCraft', 'exports'));
    await directory.create(recursive: true);
    destination = p.join(directory.path, name);
  } else {
    destination = await FilePicker.platform.saveFile(
      dialogTitle: 'Save ${extension.toUpperCase()} file',
      fileName: name,
      type: FileType.custom,
      allowedExtensions: [extension],
    );
    if (destination == null) return null;
    if (p.extension(destination).toLowerCase() != '.$extension') {
      destination = '$destination.$extension';
    }
  }
  await writeTextFileAtomically(destination, contents);
  return destination;
}

/// Writes next to [path] first, so a failed write never leaves a truncated
/// file where an older export used to be.
Future<void> writeTextFileAtomically(String path, String contents) async {
  final target = File(path);
  await target.parent.create(recursive: true);
  final temporary = File(
    '${target.path}.${DateTime.now().microsecondsSinceEpoch}.part',
  );
  try {
    await temporary.writeAsString(contents, flush: true);
    if (await temporary.length() == 0 && contents.isNotEmpty) {
      throw const FileSystemException('The file could not be written.');
    }
    await temporary.rename(target.path);
  } finally {
    if (await temporary.exists()) {
      try {
        await temporary.delete();
      } catch (_) {
        // The temporary file is harmless if it cannot be removed.
      }
    }
  }
}
