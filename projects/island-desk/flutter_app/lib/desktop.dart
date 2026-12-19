import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Island modes on Windows: a pill at the top edge, a hover preview, the full workspace,
/// or a small quick-capture box.
enum IslandMode { compact, preview, expanded, capture }

/// Events from the native window (tray, global shortcuts, focus changes).
class DesktopEvent {
  final String type;
  final int id;
  final Map<String, Object?> data;
  const DesktopEvent(this.type, this.id, [this.data = const {}]);
}

/// Tray menu commands, matching windows/runner/flutter_window.cpp.
abstract final class TrayCommand {
  static const open = 1, capture = 2, focus = 3, top = 4, quit = 5;
}

/// Global shortcut ids, matching the native side.
abstract final class Hotkey {
  static const toggle = 1, capture = 2, note = 3, task = 4;
}

class Desktop {
  static const _channel = MethodChannel('islanddesk/platform');
  static final events = StreamController<DesktopEvent>.broadcast();
  static bool get available => Platform.isWindows;

  static void listen() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'event' && call.arguments is Map) {
        final args = call.arguments as Map;
        events.add(DesktopEvent('${args['type']}', (args['id'] as num?)?.toInt() ?? 0, args.map((k, v) => MapEntry('$k', v))));
      }
      return null;
    });
  }

  static Future<void> place(IslandMode mode, {required bool topmost, int offsetY = 5}) async {
    if (!available) return;
    await _channel.invokeMethod<void>('window', {'mode': mode.name, 'topmost': topmost, 'offsetY': offsetY});
  }

  /// Returns false when another app already owns the combination.
  static Future<bool> hotkey(int id, String accelerator) async {
    if (!available) return false;
    final parsed = parseAccelerator(accelerator);
    if (parsed == null) return false;
    return await _channel.invokeMethod<bool>('hotkey', {'id': id, 'modifiers': parsed.modifiers, 'key': parsed.key}) ?? false;
  }

  static Future<bool> notify(String title, String text) async {
    if (!available) return false;
    return await _channel.invokeMethod<bool>('notify', {'title': title, 'text': text}) ?? false;
  }

  static Future<void> focusState(bool running) async {
    if (available) await _channel.invokeMethod<void>('focusState', {'running': running});
  }

  static Future<void> startup(bool enabled) async {
    if (available) await _channel.invokeMethod<void>('startup', {'enabled': enabled});
  }

  /// Show a note as a sticky window on the desktop, or refresh one that is already open.
  static Future<void> stickyOpen(Map<String, dynamic> note) async {
    if (!available) return;
    final b = note['sticky'] as Map;
    await _channel.invokeMethod<void>('stickyOpen', {
      'id': '${note['id']}',
      'title': '${note['title'] ?? ''}',
      'body': '${note['body'] ?? ''}',
      'x': (b['x'] as num).round(),
      'y': (b['y'] as num).round(),
      'width': (b['width'] as num).round(),
      'height': (b['height'] as num).round(),
    });
  }

  static Future<void> stickyClose(String id) async {
    if (available) await _channel.invokeMethod<void>('stickyClose', {'id': id});
  }

  static Future<void> quit() async {
    if (available) await _channel.invokeMethod<void>('quit');
  }
}

/// "CommandOrControl+Shift+Space" (the desktop app's format) -> Win32 MOD_* flags and a virtual-key code.
({int modifiers, int key})? parseAccelerator(String accelerator) {
  const alt = 0x1, control = 0x2, shift = 0x4, win = 0x8;
  var modifiers = 0, key = 0;
  for (final raw in accelerator.split('+')) {
    final part = raw.trim().toLowerCase();
    if (part.isEmpty) return null;
    switch (part) {
      case 'ctrl' || 'control' || 'commandorcontrol' || 'cmdorctrl':
        modifiers |= control;
      case 'alt' || 'option':
        modifiers |= alt;
      case 'shift':
        modifiers |= shift;
      case 'super' || 'win' || 'meta':
        modifiers |= win;
      default:
        if (key != 0) return null;
        key = _virtualKey(part);
        if (key == 0) return null;
    }
  }
  return modifiers == 0 || key == 0 ? null : (modifiers: modifiers, key: key);
}

int _virtualKey(String name) {
  if (name.length == 1) {
    final code = name.toUpperCase().codeUnitAt(0);
    if ((code >= 0x30 && code <= 0x39) || (code >= 0x41 && code <= 0x5A)) return code;
  }
  final f = RegExp(r'^f([1-9]|1[0-9]|2[0-4])$').firstMatch(name);
  if (f != null) return 0x6F + int.parse(f.group(1)!);
  return const {
        'space': 0x20,
        'enter': 0x0D,
        'return': 0x0D,
        'tab': 0x09,
        'up': 0x26,
        'down': 0x28,
        'left': 0x25,
        'right': 0x27,
        'home': 0x24,
        'end': 0x23,
        'pageup': 0x21,
        'pagedown': 0x22,
        'insert': 0x2D,
        'delete': 0x2E,
        '`': 0xC0,
        '-': 0xBD,
        '=': 0xBB,
        ',': 0xBC,
        '.': 0xBE,
        '/': 0xBF,
        ';': 0xBA,
      }[name] ??
      0;
}
