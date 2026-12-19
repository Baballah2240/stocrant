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
