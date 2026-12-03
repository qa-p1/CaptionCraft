import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

/// Small, non-sensitive app preferences persisted as JSON in the application
/// support directory. Secrets never belong here; API keys stay in the vault.
class AppPreferencesStore {
  AppPreferencesStore({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directory;
  Future<void> _writeChain = Future.value();

  Future<File> _file() async =>
      File(path.join((await _directory()).path, 'app_preferences.json'));

  Future<Map<String, Object?>> read() async {
    try {
      final file = await _file();
      if (!await file.exists()) return {};
      final decoded = jsonDecode(await file.readAsString());
      return decoded is Map<String, Object?> ? decoded : {};
    } catch (_) {
      // A corrupt or unreadable preference file must never block startup.
      return {};
    }
  }

  Future<void> write(String key, Object? value) {
    // Serialize writes so two quick toggles cannot interleave and lose data.
    final next = _writeChain.then((_) async {
      final values = await read();
      if (value == null) {
        values.remove(key);
      } else {
        values[key] = value;
      }
      final file = await _file();
      await file.parent.create(recursive: true);
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(jsonEncode(values), flush: true);
      await temp.rename(file.path);
    });
    _writeChain = next.catchError((_) {});
    return next;
  }
}

final appPreferencesStoreProvider = Provider<AppPreferencesStore>(
  (ref) => AppPreferencesStore(),
);

/// Whether the person chose to use CaptionCraft on this device without an
/// account. `null` while the stored choice is loading.
class GuestModeNotifier extends StateNotifier<bool?> {
  GuestModeNotifier(this._store) : super(null) {
    unawaited(_load());
  }

  static const _key = 'guestMode';
  final AppPreferencesStore _store;

  Future<void> _load() async {
    final values = await _store.read();
    if (!mounted || state != null) return;
    state = values[_key] == true;
  }

  Future<void> set(bool enabled) async {
    state = enabled;
    try {
      await _store.write(_key, enabled);
    } catch (_) {
      // The in-memory choice still applies for this session.
    }
  }
}

final guestModeProvider = StateNotifierProvider<GuestModeNotifier, bool?>(
  (ref) => GuestModeNotifier(ref.watch(appPreferencesStoreProvider)),
);
