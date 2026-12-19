import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Another Island Desk is using the workspace file right now.
class WorkspaceLocked implements Exception {
  final String holder;
  const WorkspaceLocked(this.holder);
  @override
  String toString() => holder == 'electron'
      ? 'The older Island Desk app is open and using your workspace. Quit it from its tray icon (right-click > Quit), then press Try again.'
      : 'Island Desk is already open. Look for it at the top of the screen or in the tray.';
}

class WorkspaceStore extends ChangeNotifier {
  final Map<String, dynamic> data;
  final File? file;
  final File? lock;
  String? saveError;
  Future<void> _pending = Future.value();
  WorkspaceStore(this.data, {this.file, this.lock});

  /// Same defaults as the desktop app (shared/model.ts), so either app can open the file.
  static Map<String, dynamic> defaultSettings() => {
    'alwaysOnTop': true,
    'launchAtStartup': false,
    'reducedMotion': false,
    'displayId': null,
    'offsetX': 0,
    'offsetY': 5,
    'scale': 1,
    'globalShortcut': 'CommandOrControl+Shift+Space',
    'workMinutes': 25,
    'breakMinutes': 5,
    'longBreakMinutes': 15,
    'longBreakEvery': 4,
    'sound': true,
    'notifications': true,
    'windowsNotifications': false,
    'dimOnHover': true,
    'companion': true,
    'weatherCity': '',
  };
  static Map<String, dynamic> defaultTimer() => {
    'phase': 'work',
    'running': false,
    'endAt': null,
    'remainingMs': 1500000,
    'sessions': 0,
    'completed': 0,
    'lastCompletedAt': null,
  };
  static Map<String, dynamic> empty() => {
    'version': 1,
    'notes': <dynamic>[],
    'tasks': <dynamic>[],
    'calculations': <dynamic>[],
    'shortcuts': <dynamic>[],
    'timer': defaultTimer(),
    'settings': defaultSettings(),
  };

  Map<String, dynamic> get settings => data['settings'] as Map<String, dynamic>;

  /// Windows: the one shared workspace, `%APPDATA%\Island Desk\island-desk.json`.
  /// Android: the app's private files directory.
  static Future<WorkspaceStore> load() async {
    if (!Platform.isWindows) {
      final support =
          await const MethodChannel('islanddesk/platform')
              .invokeMethod<String>('dataDirectory') ??
          (throw const FileSystemException('App data directory is unavailable.'));
      final file = File('$support${Platform.pathSeparator}workspace.json');
      return WorkspaceStore(
        await file.exists() ? decode(await file.readAsString()) : empty(),
        file: file,
      );
    }
    final base = Platform.environment['APPDATA'] ??
        (throw const FileSystemException('Windows app data directory is unavailable.'));
    final folder = Directory('$base\\Island Desk');
    await folder.create(recursive: true);
    final lock = await claimLock(File('${folder.path}\\island-desk.lock'));
    final file = File('${folder.path}\\island-desk.json');
    Map<String, dynamic> data;
    if (await file.exists()) {
      data = decode(await file.readAsString());
    } else {
      // First run on the shared file: bring over notes and tasks made in the 0.10/0.11 preview.
      final preview = File('$base\\Island Desk Flutter\\workspace.json');
      data = await preview.exists() ? decode(await preview.readAsString()) : empty();
    }
    final store = WorkspaceStore(data, file: file, lock: lock);
    if (!await file.exists()) store.changed();
    return store;
  }

  /// One app at a time writes the workspace. The lock names the app and its process; a lock
  /// left by a process that is no longer running is taken over.
  static Future<File> claimLock(File lock) async {
    if (await lock.exists()) {
      try {
        final held = jsonDecode(await lock.readAsString()) as Map;
        final owner = held['pid'];
        if (owner is int && owner != pid && await processAlive(owner)) {
          throw WorkspaceLocked('${held['app']}');
        }
      } on FormatException {
        // Unreadable lock: treat as stale.
      }
    }
    await lock.writeAsString(jsonEncode({'app': 'flutter', 'pid': pid}), flush: true);
    return lock;
  }

  static Future<bool> processAlive(int id) async {
    try {
      final result = await Process.run('tasklist', ['/FI', 'PID eq $id', '/NH', '/FO', 'CSV']);
      return '${result.stdout}'.contains('"$id"');
    } catch (_) {
      return false;
    }
  }

  static Map<String, dynamic> decode(String text) {
    final data = jsonDecode(text);
    if (data is! Map ||
        data['version'] != 1 ||
        !['notes', 'tasks', 'calculations', 'shortcuts'].every((k) => data[k] is List)) {
      throw const FormatException(
        'The workspace file is invalid. The original has not been changed.',
      );
    }
    final result = {...empty(), ...Map<String, dynamic>.from(data)};
    // Fill any missing option so the desktop app's strict validation still accepts the file.
    result['settings'] = {
      ...defaultSettings(),
      if (data['settings'] is Map) ...Map<String, dynamic>.from(data['settings']),
    };
    result['timer'] = {
      ...defaultTimer(),
      if (data['timer'] is Map) ...Map<String, dynamic>.from(data['timer']),
    };
    return result;
  }

  List<Map<String, dynamic>> rows(String key) => (data[key] as List)
      .whereType<Map>()
      .map((v) => Map<String, dynamic>.from(v))
      .toList();
  String newId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${identityHashCode(Object())}';
  void setRows(String key, List<Map<String, dynamic>> value) {
    data[key] = value;
    changed();
  }

  void setSetting(String key, Object? value) {
    settings[key] = value;
    changed();
  }

  void changed() {
    notifyListeners();
    if (file == null) return;
    final text = const JsonEncoder.withIndent('  ').convert(data);
    _pending = _pending.catchError((_) {}).then((_) async {
      try {
        await file!.parent.create(recursive: true);
        if (await file!.exists()) await file!.copy('${file!.path}.previous');
        final temp = File('${file!.path}.tmp');
        await temp.writeAsString(text, flush: true);
        await temp.rename(file!.path);
        saveError = null;
      } catch (_) {
        saveError = 'Changes could not be saved. Keep the app open and check available disk space.';
      }
      notifyListeners();
    });
  }

  Future<void> flush() => _pending;

  /// Save, then let the other app open the workspace.
  Future<void> close() async {
    await flush();
    try {
      if (lock != null && await lock!.exists()) await lock!.delete();
    } catch (_) {}
  }
}
