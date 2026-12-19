import 'package:flutter_test/flutter_test.dart';
import 'package:island_desk_flutter/task_logic.dart';

Map<String, dynamic> task([Map<String, dynamic> extra = const {}]) => {
  'id': 't1', 'text': 'Water plants', 'done': false, 'priority': 'medium',
  'due': '2026-12-18', 'reminderAt': '', 'notified': false, 'createdAt': 1, ...extra,
};

void main() {
  test('repeat dates match the desktop rules', () {
    expect(nextDue('2026-12-31', 'daily'), '2027-01-01');
    expect(nextDue('2026-12-18', 'weekdays'), '2026-12-21');
    expect(nextDue('2026-12-18', 'weekly'), '2026-12-25');
    expect(nextDue('2027-01-31', 'monthly'), '2027-02-28');
    expect(nextDue('2026-12-15', 'monthly'), '2027-01-15');
  });
  test('completing a repeating task reopens it after today and moves its reminder', () {
    final next = completeTask(task({'repeat': 'daily', 'due': '2026-12-10', 'reminderAt': '2026-12-10T09:00', 'notified': true, 'reminderLastAt': 5}), '2026-12-19');
    expect(next['done'], false);
    expect(next['due'], '2026-12-20');
    expect(next['reminderAt'], '2026-12-20T09:00');
    expect(next.containsKey('reminderLastAt'), false);
    expect(completeTask(task(), '2026-12-19')['done'], true);
  });
  test('Today view sorts by priority then due date and hides future and done tasks', () {
    final rows = [
      task({'id': 'a', 'priority': 'low', 'due': '2026-12-01'}),
      task({'id': 'b', 'priority': 'high', 'due': '2026-12-19'}),
      task({'id': 'c', 'due': '2026-12-25'}),
      task({'id': 'd', 'done': true}),
    ];
    expect(visibleTasks(rows, 'today', '2026-12-19').map((t) => t['id']), ['b', 'a']);
    expect(visibleTasks(rows, 'all', '2026-12-19').map((t) => t['id']), ['b', 'c', 'a']);
    expect(visibleTasks(rows, 'done', '2026-12-19').map((t) => t['id']), ['d']);
  });
}
