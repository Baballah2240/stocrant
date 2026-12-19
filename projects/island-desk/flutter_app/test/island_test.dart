import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:island_desk_flutter/desktop.dart';
import 'package:island_desk_flutter/task_logic.dart';
import 'package:island_desk_flutter/workspace_store.dart';

void main() {
  test('one-off reminders fire once; weekday reminders once per matching day', () {
    final now = DateTime(2026, 12, 19, 9, 30).millisecondsSinceEpoch; // a Saturday
    final once = {'done': false, 'reminderAt': '2026-12-19T09:00', 'notified': false};
    expect(reminderOccurrence(once, now), DateTime(2026, 12, 19, 9).millisecondsSinceEpoch);
    expect(reminderOccurrence({...once, 'notified': true}, now), isNull);
    expect(reminderOccurrence({...once, 'reminderAt': '2026-12-19T10:00'}, now), isNull);
    final weekly = {'done': false, 'reminderAt': '2026-12-01T09:00', 'reminderDays': [6], 'notified': false};
    final at = reminderOccurrence(weekly, now);
    expect(at, DateTime(2026, 12, 19, 9).millisecondsSinceEpoch);
    expect(reminderOccurrence({...weekly, 'reminderLastAt': at}, now), isNull);
    expect(reminderOccurrence({...weekly, 'reminderDays': [1]}, now), DateTime(2026, 12, 14, 9).millisecondsSinceEpoch);
  });

  test('focus timer follows the desktop rules, including the long break', () {
    final settings = WorkspaceStore.defaultSettings(), timer = WorkspaceStore.defaultTimer();
    timerAction(timer, settings, 'toggle', 0);
    expect(timer['running'], true);
    expect(advanceTimer(timer, settings, 1000), isNull);
    expect(advanceTimer(timer, settings, 25 * 60000), 'work');
    expect(timer['phase'], 'break');
    expect(timer['remainingMs'], 5 * 60000);
    timer['sessions'] = 3;
    timer['phase'] = 'work';
    timerAction(timer, settings, 'toggle', 0);
    advanceTimer(timer, settings, 25 * 60000);
    expect(timer['phase'], 'longBreak');
    expect(timer['remainingMs'], 15 * 60000);
  });

  test('quick capture understands task prefixes and today/tomorrow', () {
    final day = DateTime(2026, 12, 19);
    final task = parseCapture('task Call Ahmad tomorrow', 'auto', day);
    expect((task.kind, task.text, task.due), ('task', 'Call Ahmad', '2026-12-20'));
    final note = parseCapture('Ideas for the weekend', 'auto', day);
    expect((note.kind, note.text), ('note', 'Ideas for the weekend'));
    expect(parseCapture('Pay rent today', 'task', day).due, '2026-12-19');
  });

  test('shortcuts in the desktop format become Windows hotkeys', () {
    expect(parseAccelerator('CommandOrControl+Shift+Space'), (modifiers: 0x2 | 0x4, key: 0x20));
    expect(parseAccelerator('Ctrl+Alt+N'), (modifiers: 0x2 | 0x1, key: 0x4E));
    expect(parseAccelerator('Alt+F4'), (modifiers: 0x1, key: 0x73));
    expect(parseAccelerator('Space'), isNull);
    expect(parseAccelerator('Ctrl+A+B'), isNull);
  });

  test('a preview-era file gains every option the desktop app requires', () {
    final data = WorkspaceStore.decode(jsonEncode({
      'version': 1, 'notes': [], 'tasks': [], 'calculations': [], 'shortcuts': [],
      'settings': {'weatherCity': 'Doha'}, 'timer': {'phase': 'work', 'running': false, 'endAt': null, 'remainingMs': 1, 'completed': 2},
    }));
    expect(data['settings']['weatherCity'], 'Doha');
    expect(data['settings']['globalShortcut'], 'CommandOrControl+Shift+Space');
    expect(data['timer']['sessions'], 0);
    expect(data['timer']['completed'], 2);
  });

  test('the workspace lock refuses a running holder and takes over a stale one', () async {
    final dir = await Directory.systemTemp.createTemp('island-lock-');
    final lock = File('${dir.path}/island-desk.lock');
    // A running helper process stands in for "the other app".
    final parent = (await Process.start('ping', ['-n', '30', '127.0.0.1'])).pid;
    await lock.writeAsString(jsonEncode({'app': 'electron', 'pid': parent}));
    await expectLater(WorkspaceStore.claimLock(lock), throwsA(isA<WorkspaceLocked>()));
    Process.killPid(parent);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await WorkspaceStore.claimLock(lock);
    expect(jsonDecode(await lock.readAsString())['app'], 'flutter');
    await dir.delete(recursive: true);
  }, testOn: 'windows');
}
