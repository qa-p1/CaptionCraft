import 'dart:io';

import 'package:caption_craft/features/editor/services/timeline_file_saver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test(
    'text exports replace an older file and leave no partial file',
    () async {
      final directory = await Directory.systemTemp.createTemp('cc-saver-');
      addTearDown(() => directory.delete(recursive: true));
      final target = p.join(directory.path, 'nested', 'edit.fcpxml');
      await writeTextFileAtomically(target, 'first');
      await writeTextFileAtomically(target, 'second version');
      expect(await File(target).readAsString(), 'second version');
      final leftovers = directory
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.part'));
      expect(leftovers, isEmpty);
    },
  );
}
