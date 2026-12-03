import 'dart:io';
import 'dart:typed_data';

import 'package:caption_craft/core/utils/linux_file_dialogs.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _RecordingPicker extends FilePicker {
  final calls = <String>[];

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    calls.add('pick');
    return FilePickerResult([PlatformFile(name: 'a.mp4', size: 1)]);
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
    calls.add('save:$fileName');
    return '/chosen/$fileName';
  }
}

void main() {
  late Directory home;
  setUp(() => home = Directory.systemTemp.createTempSync('cc-home-'));
  tearDown(() => home.deleteSync(recursive: true));

  test('with a portal every call goes to the real dialogs', () async {
    final inner = _RecordingPicker();
    final picker = PortalAwareFilePicker(
      inner,
      portalAvailable: () async => true,
      homeDirectory: home.path,
    );
    expect((await picker.pickFiles())!.files.single.name, 'a.mp4');
    expect(await picker.saveFile(fileName: 'Edit.mp4'), '/chosen/Edit.mp4');
    expect(PortalAwareFilePicker.lastFallbackSavePath, isNull);
    expect(inner.calls, ['pick', 'save:Edit.mp4']);
  });

  test('without a portal, opening fails fast with an install hint', () async {
    var probes = 0;
    final picker = PortalAwareFilePicker(
      _RecordingPicker(),
      portalAvailable: () async {
        probes++;
        return false;
      },
      homeDirectory: home.path,
    );
    await expectLater(
      picker.pickFiles(),
      throwsA(
        isA<LinuxFileDialogUnavailable>().having(
          (error) => error.toString(),
          'message',
          contains('xdg-desktop-portal'),
        ),
      ),
    );
    await expectLater(
      picker.getDirectoryPath(),
      throwsA(isA<LinuxFileDialogUnavailable>()),
    );
    expect(probes, 1, reason: 'The portal is probed once per session.');
  });

  test('without a portal, saving lands in ~/Videos/CaptionCraft', () async {
    Directory(p.join(home.path, 'Videos')).createSync();
    final inner = _RecordingPicker();
    final picker = PortalAwareFilePicker(
      inner,
      portalAvailable: () async => false,
      homeDirectory: home.path,
    );
    final first = await picker.saveFile(fileName: 'Trip.mp4');
    expect(first, p.join(home.path, 'Videos', 'CaptionCraft', 'Trip.mp4'));
    expect(PortalAwareFilePicker.lastFallbackSavePath, first);
    File(first!).writeAsStringSync('x');

    // Never overwrite an earlier export.
    final second = await picker.saveFile(fileName: 'Trip.mp4');
    expect(p.basename(second!), 'Trip (2).mp4');

    // Bytes are written for callers that hand them over.
    final srt = await picker.saveFile(
      fileName: 'captions.srt',
      bytes: Uint8List.fromList('1'.codeUnits),
    );
    expect(File(srt!).readAsStringSync(), '1');
    expect(inner.calls, isEmpty);
  });

  test('without ~/Videos the fallback is ~/CaptionCraft', () async {
    final picker = PortalAwareFilePicker(
      _RecordingPicker(),
      portalAvailable: () async => false,
      homeDirectory: home.path,
    );
    expect(
      await picker.saveFile(fileName: 'Edit.gif'),
      p.join(home.path, 'CaptionCraft', 'Edit.gif'),
    );
  });
}
