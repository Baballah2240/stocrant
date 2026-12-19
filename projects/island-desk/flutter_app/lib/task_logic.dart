/// Task rules shared with the desktop app (shared/model.ts): same fields,
/// same repeat behaviour, so one workspace file means the same thing everywhere.
const repeats = ['daily', 'weekdays', 'weekly', 'monthly'];
const repeatLabels = {
  'daily': 'Daily',
  'weekdays': 'Weekdays',
  'weekly': 'Weekly',
  'monthly': 'Monthly',
};
const priorities = ['high', 'medium', 'low'];

String localDate([DateTime? date]) {
  final d = date ?? DateTime.now();
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

DateTime parseDate(String value) {
  final p = value.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2], 12);
}

/// The next due date after [from] for a repeating task. Months clamp to their last day.
String nextDue(String from, String repeat) {
  var date = parseDate(from);
  switch (repeat) {
    case 'daily':
      date = DateTime(date.year, date.month, date.day + 1, 12);
    case 'weekly':
      date = DateTime(date.year, date.month, date.day + 7, 12);
    case 'weekdays':
      do {
        date = DateTime(date.year, date.month, date.day + 1, 12);
      } while (date.weekday == DateTime.saturday ||
          date.weekday == DateTime.sunday);
    case 'monthly':
      final lastDay = DateTime(date.year, date.month + 2, 0).day;
      date = DateTime(
        date.year,
        date.month + 1,
        date.day > lastDay ? lastDay : date.day,
        12,
      );
    default:
      throw ArgumentError.value(repeat, 'repeat');
  }
  return localDate(date);
}

/// Completing a repeating task moves it to its next occurrence after today instead of closing it.
Map<String, dynamic> completeTask(Map<String, dynamic> task, [String? today]) {
  final day = today ?? localDate();
  final repeat = task['repeat'];
  if (repeat is! String || !repeats.contains(repeat)) {
    return {...task, 'done': true};
  }
  final oldDue = '${task['due'] ?? ''}';
  var due = oldDue.isEmpty ? day : oldDue;
  do {
    due = nextDue(due, repeat);
  } while (due.compareTo(day) <= 0);
  var reminderAt = '${task['reminderAt'] ?? ''}';
  final days = task['reminderDays'];
  if (reminderAt.length > 10 &&
      oldDue.isNotEmpty &&
      (days is! List || days.isEmpty)) {
    reminderAt = due + reminderAt.substring(10);
  }
  return {...task, 'done': false, 'due': due, 'reminderAt': reminderAt, 'notified': false}
    ..remove('reminderLastAt');
}

int priorityRank(Object? p) => switch (p) {
  'high' => 0,
  'low' => 2,
  _ => 1,
};

/// Today / All / Done, sorted like the desktop list: priority first, then due date.
List<Map<String, dynamic>> visibleTasks(
  List<Map<String, dynamic>> tasks,
  String filter, [
  String? today,
]) {
  final day = today ?? localDate();
  final shown = tasks.where((t) {
    final done = t['done'] == true, due = '${t['due'] ?? ''}';
    if (filter == 'done') return done;
    return !done && (filter == 'all' || due.isEmpty || due.compareTo(day) <= 0);
  }).toList();
  shown.sort((a, b) {
    final byPriority = priorityRank(a['priority']) - priorityRank(b['priority']);
    if (byPriority != 0) return byPriority;
    String due(Map t) => '${t['due'] ?? ''}'.isEmpty ? '9999' : '${t['due']}';
    return due(a).compareTo(due(b));
  });
  return shown;
}

/// When a reminder is due now (desktop: shared/reminders.ts). Returns the occurrence time in
/// milliseconds, or null. One-off reminders fire once; weekday reminders once per matching day.
int? reminderOccurrence(Map<String, dynamic> task, int now) {
  final at = '${task['reminderAt'] ?? ''}';
  if (task['done'] == true || at.isEmpty) return null;
  final start = DateTime.tryParse(at);
  if (start == null || start.millisecondsSinceEpoch > now) return null;
  final days = (task['reminderDays'] is List ? task['reminderDays'] as List : const [])
      .whereType<int>()
      .toList();
  if (days.isEmpty) return task['notified'] == true ? null : start.millisecondsSinceEpoch;
  final last = (task['reminderLastAt'] as num?)?.toInt() ?? 0;
  final today = DateTime.fromMillisecondsSinceEpoch(now);
  for (var back = 0; back <= 7; back++) {
    final day = DateTime(today.year, today.month, today.day - back, 12);
    if (!days.contains(day.weekday % 7)) continue; // JS: Sunday = 0
    final occurrence = DateTime(day.year, day.month, day.day, start.hour, start.minute)
        .millisecondsSinceEpoch;
    if (occurrence >= start.millisecondsSinceEpoch && occurrence <= now && occurrence > last) {
      return occurrence;
    }
  }
  return null;
}

/// Focus timer rules (desktop: shared/model.ts advanceTimer / timerAction).
int phaseMs(String phase, Map<String, dynamic> settings) =>
    ((phase == 'work'
                ? settings['workMinutes']
                : phase == 'break'
                ? settings['breakMinutes']
                : settings['longBreakMinutes']) as num? ??
            25)
        .toInt() *
    60000;

int timerRemaining(Map<String, dynamic> timer, int now) {
  final endAt = timer['endAt'];
  final value = timer['running'] == true && endAt is num
      ? endAt.toInt() - now
      : (timer['remainingMs'] as num? ?? 1500000).toInt();
  return value < 0 ? 0 : value;
}

/// Finishes a running phase whose time is up. Returns the phase that just finished, or null.
String? advanceTimer(Map<String, dynamic> timer, Map<String, dynamic> settings, int now) {
  final endAt = timer['endAt'];
  if (timer['running'] != true || endAt is! num || endAt > now) return null;
  final finished = '${timer['phase']}';
  if (finished == 'work') {
    timer['sessions'] = ((timer['sessions'] as num?) ?? 0).toInt() + 1;
    timer['completed'] = ((timer['completed'] as num?) ?? 0).toInt() + 1;
  }
  final every = ((settings['longBreakEvery'] as num?) ?? 4).toInt();
  timer['phase'] = finished == 'work'
      ? (timer['sessions'] as int) % every == 0
            ? 'longBreak'
            : 'break'
      : 'work';
  timer['running'] = false;
  timer['endAt'] = null;
  timer['remainingMs'] = phaseMs('${timer['phase']}', settings);
  timer['lastCompletedAt'] = now;
  return finished;
}

void timerAction(Map<String, dynamic> timer, Map<String, dynamic> settings, String action, int now) {
  if (action == 'toggle') {
    if (timer['running'] == true) {
      timer['remainingMs'] = timerRemaining(timer, now);
      timer['running'] = false;
      timer['endAt'] = null;
    } else {
      timer['running'] = true;
      timer['endAt'] = now + timerRemaining(timer, now);
    }
    return;
  }
  if (action == 'skip') timer['phase'] = timer['phase'] == 'work' ? 'break' : 'work';
  if (action == 'work' || action == 'break') timer['phase'] = action;
  timer['running'] = false;
  timer['endAt'] = null;
  timer['remainingMs'] = phaseMs('${timer['phase']}', settings);
}

String clockText(int ms) {
  final seconds = (ms / 1000).ceil();
  return '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
}

/// Quick capture, like the desktop app: "task Call Ahmad tomorrow" makes a task due tomorrow,
/// anything else in auto mode becomes a note title.
({String kind, String text, String due}) parseCapture(String input, String kind, [DateTime? now]) {
  var text = input.trim(), resolved = kind, due = '';
  final prefix = RegExp(r'^(task|todo|note)[:\s]+', caseSensitive: false).firstMatch(text);
  if (kind == 'auto' && prefix != null) {
    resolved = prefix.group(1)!.toLowerCase() == 'note' ? 'note' : 'task';
    text = text.substring(prefix.end).trim();
  } else if (kind == 'auto') {
    resolved = 'note';
  }
  if (resolved == 'task') {
    final word = RegExp(r'\s+(today|tomorrow)$', caseSensitive: false).firstMatch(text);
    if (word != null) {
      final d = now ?? DateTime.now();
      due = localDate(word.group(1)!.toLowerCase() == 'tomorrow' ? DateTime(d.year, d.month, d.day + 1) : d);
      text = text.substring(0, word.start).trim();
    }
  }
  return (kind: resolved, text: text, due: due);
}
