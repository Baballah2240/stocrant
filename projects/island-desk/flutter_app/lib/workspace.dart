import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'clay_theme.dart';

import 'package:flutter/services.dart';

import 'calculator.dart';
import 'task_logic.dart';
import 'workspace_store.dart';
export 'translation_page.dart';

void notice(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
Widget heading(String title, String subtitle) => Padding(
  padding: const EdgeInsets.only(bottom: 20),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 8),
      Text(subtitle, style: const TextStyle(color: clayMuted, height: 1.5)),
    ],
  ),
);

class NotesPage extends StatelessWidget {
  final WorkspaceStore store;
  const NotesPage({super.key, required this.store});
  Future<void> edit(BuildContext context, [Map<String, dynamic>? note]) async {
    final title = TextEditingController(text: note?['title'] ?? ''),
        body = TextEditingController(text: note?['body'] ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(note == null ? 'New note' : 'Edit note'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: title,
                  maxLength: 200,
                  decoration: const InputDecoration(labelText: 'Title'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: body,
                  minLines: 5,
                  maxLines: 10,
                  maxLength: 20000,
                  decoration: const InputDecoration(labelText: 'Your note'),
                  textDirection: RegExp(r'[\u0600-\u06ff]').hasMatch(body.text)
                      ? TextDirection.rtl
                      : null,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved == true &&
        (title.text.trim().isNotEmpty || body.text.trim().isNotEmpty)) {
      final rows = store.rows('notes');
      final value = {
        ...?note,
        'id': note?['id'] ?? store.newId(),
        'title': title.text.trim(),
        'body': body.text,
        'pinned': note?['pinned'] ?? false,
        'checklist': note?['checklist'] ?? false,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      };
      rows.removeWhere((n) => n['id'] == value['id']);
      rows.insert(0, value);
      store.setRows('notes', rows);
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    title.dispose();
    body.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = store.rows('notes');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading(
          'A place for your thoughts.',
          'Notes are saved on this device.',
        ),
        FilledButton.icon(
          onPressed: () => edit(context),
          icon: const Icon(Icons.add),
          label: const Text('New note'),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('Your next idea can start here.'))
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final note = rows[i];
                    return ClayCard(
                      child: ListTile(
                        contentPadding: const EdgeInsets.all(16),
                        title: Text(
                          '${note['title']}'.isEmpty
                              ? 'Untitled note'
                              : '${note['title']}',
                        ),
                        subtitle: Text(
                          '${note['body']}',
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => edit(context, note),
                        trailing: IconButton(
                          tooltip: 'Delete note',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () {
                            final previous = store.rows('notes');
                            store.setRows(
                              'notes',
                              previous
                                  .where((n) => n['id'] != note['id'])
                                  .toList(),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: const Text('Note deleted.'),
                                action: SnackBarAction(
                                  label: 'Undo',
                                  onPressed: () =>
                                      store.setRows('notes', previous),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class TasksPage extends StatefulWidget {
  final WorkspaceStore store;
  const TasksPage({super.key, required this.store});
  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  final input = TextEditingController();
  String filter = 'today', priority = 'medium', due = localDate(), repeat = '';
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  WorkspaceStore get store => widget.store;

  void add() {
    if (input.text.trim().isEmpty) return;
    store.setRows('tasks', [
      {
        'id': store.newId(),
        'text': input.text.trim(),
        'done': false,
        'priority': priority,
        'due': due,
        'reminderAt': '',
        if (repeat.isNotEmpty) 'repeat': repeat,
        'notified': false,
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      },
      ...store.rows('tasks'),
    ]);
    input.clear();
    setState(() => repeat = '');
  }

  void replace(Map<String, dynamic> task) => store.setRows('tasks', [
    for (final t in store.rows('tasks')) t['id'] == task['id'] ? task : t,
  ]);

  void toggle(Map<String, dynamic> task) {
    if (task['done'] == true || task['repeat'] == null) {
      replace({...task, 'done': task['done'] != true});
      return;
    }
    final next = completeTask(task);
    replace(next);
    notice(context, 'Done. Next one is due ${dueLabel('${next['due']}')}.');
  }

  void delete(Map<String, dynamic> task) {
    store.setRows('tasks', [
      for (final t in store.rows('tasks'))
        if (t['id'] != task['id']) t,
    ]);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Task deleted.'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            final live = store.rows('tasks');
            if (live.any((t) => t['id'] == task['id'])) return;
            store.setRows('tasks', [task, ...live]);
          },
        ),
      ),
    );
  }

  String dueLabel(String value) {
    if (value.isEmpty) return '';
    final today = localDate();
    if (value == today) return 'today';
    final d = parseDate(value);
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[d.month - 1]} ${d.day}';
  }

  Future<String?> pickDate(String current) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: current.isEmpty ? DateTime.now() : parseDate(current),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    return picked == null ? null : localDate(picked);
  }

  Widget priorityMenu(String value, ValueChanged<String> onChanged) =>
      DropdownButton<String>(
        value: value,
        underline: const SizedBox.shrink(),
        items: [
          for (final p in priorities)
            DropdownMenuItem(value: p, child: Text('${p[0].toUpperCase()}${p.substring(1)} priority')),
        ],
        onChanged: (v) => v == null ? null : onChanged(v),
      );

  Widget repeatMenu(String value, ValueChanged<String> onChanged) =>
      DropdownButton<String>(
        value: value,
        underline: const SizedBox.shrink(),
        items: [
          const DropdownMenuItem(value: '', child: Text('No repeat')),
          for (final r in repeats)
            DropdownMenuItem(value: r, child: Text('Repeat ${repeatLabels[r]!.toLowerCase()}')),
        ],
        onChanged: (v) => v == null ? null : onChanged(v),
      );

  Future<void> edit(Map<String, dynamic> task) async {
    final text = TextEditingController(text: '${task['text']}');
    var p = '${task['priority'] ?? 'medium'}', d = '${task['due'] ?? ''}', r = '${task['repeat'] ?? ''}';
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: const Text('Edit task'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(controller: text, maxLength: 2000, decoration: const InputDecoration(labelText: 'Task')),
                Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  priorityMenu(p, (v) => setDialog(() => p = v)),
                  repeatMenu(r, (v) => setDialog(() => r = v)),
                  TextButton.icon(
                    icon: const Icon(Icons.event_outlined),
                    label: Text(d.isEmpty ? 'No due date' : 'Due ${dueLabel(d)}'),
                    onPressed: () async {
                      final v = await pickDate(d);
                      if (v != null) setDialog(() => d = v);
                    },
                  ),
                  if (d.isNotEmpty)
                    TextButton(onPressed: () => setDialog(() => d = ''), child: const Text('Clear date')),
                ]),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (saved == true && text.text.trim().isNotEmpty) {
      final next = {...task, 'text': text.text.trim(), 'priority': p, 'due': d};
      if (r.isEmpty) {
        next.remove('repeat');
      } else {
        next['repeat'] = r;
      }
      replace(next);
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    text.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = store.rows('tasks'), today = localDate();
    final tasks = visibleTasks(all, filter, today);
    final open = all.where((t) => t['done'] != true).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading('One thing at a time.', '${all.length - open} complete · $open to go'),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: input,
                maxLength: 2000,
                decoration: const InputDecoration(labelText: 'Add a task', counterText: ''),
                onSubmitted: (_) => add(),
              ),
            ),
            const SizedBox(width: 12),
            IconButton.filled(tooltip: 'Add task', onPressed: add, icon: const Icon(Icons.add)),
          ],
        ),
        Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
          priorityMenu(priority, (v) => setState(() => priority = v)),
          repeatMenu(repeat, (v) => setState(() => repeat = v)),
          TextButton.icon(
            icon: const Icon(Icons.event_outlined),
            label: Text(due.isEmpty ? 'No due date' : 'Due ${dueLabel(due)}'),
            onPressed: () async {
              final v = await pickDate(due);
              if (v != null) setState(() => due = v);
            },
          ),
        ]),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'today', label: Text('Today')),
            ButtonSegment(value: 'all', label: Text('All')),
            ButtonSegment(value: 'done', label: Text('Completed')),
          ],
          selected: {filter},
          onSelectionChanged: (v) => setState(() => filter = v.first),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: tasks.isEmpty
              ? Center(child: Text(filter == 'done' ? 'Your completed tasks will collect here.' : 'A clear list. A little breathing room.'))
              : ListView.builder(
                  itemCount: tasks.length,
                  itemBuilder: (context, i) {
                    final task = tasks[i], done = task['done'] == true, due = '${task['due'] ?? ''}';
                    final late = !done && due.isNotEmpty && due.compareTo(today) < 0;
                    final repeat = task['repeat'];
                    return ClayCard(
                      child: ListTile(
                        leading: Checkbox(value: done, onChanged: (_) => toggle(task)),
                        title: Text('${task['text']}', style: TextStyle(decoration: done ? TextDecoration.lineThrough : null)),
                        subtitle: Text(
                          [
                            '${task['priority'] ?? 'medium'}',
                            if (due.isNotEmpty) late ? 'Overdue · ${dueLabel(due)}' : 'Due ${dueLabel(due)}',
                            if (repeat is String && repeatLabels.containsKey(repeat)) '↻ ${repeatLabels[repeat]}',
                          ].join(' · '),
                          style: TextStyle(color: late ? Colors.red.shade400 : null),
                        ),
                        onTap: () => edit(task),
                        trailing: IconButton(
                          tooltip: 'Delete task',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => delete(task),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class CalculatorPage extends StatefulWidget {
  final WorkspaceStore store;
  const CalculatorPage({super.key, required this.store});
  @override
  State<CalculatorPage> createState() => _CalculatorPageState();
}

class _CalculatorPageState extends State<CalculatorPage> {
  final input = TextEditingController();
  String result = '', error = '';
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void solve() {
    try {
      final n = calculate(input.text);
      final text = n.abs() < 1e15 && n == n.truncateToDouble()
          ? n.toInt().toString()
          : n.toStringAsPrecision(12).replaceFirst(RegExp(r'\.?0+$'), '');
      setState(() {
        result = text;
        error = '';
      });
      widget.store.setRows(
        'calculations',
        [
          {
            'id': widget.store.newId(),
            'expression': input.text,
            'result': text,
            'at': DateTime.now().millisecondsSinceEpoch,
          },
          ...widget.store.rows('calculations'),
        ].take(30).toList(),
      );
    } catch (e) {
      setState(() => error = 'Check your calculation and try again.');
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading(
          'A little number crunching.',
          'Keyboard-ready, with a local history.',
        ),
        TextField(
          controller: input,
          maxLength: 500,
          decoration: const InputDecoration(
            labelText: 'Calculation',
            hintText: '(12 + 8) × 3',
          ),
          onSubmitted: (_) => solve(),
        ),
        SelectableText(result, style: const TextStyle(fontSize: 40)),
        if (error.isNotEmpty)
          Text(
            error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final key in [
              '7',
              '8',
              '9',
              '÷',
              '4',
              '5',
              '6',
              '×',
              '1',
              '2',
              '3',
              '−',
              '0',
              '.',
              '%',
              '+',
              '(',
              ')',
              '^',
              'AC',
            ])
              SizedBox(
                width: 64,
                height: 48,
                child: FilledButton.tonal(
                  onPressed: () {
                    if (key == 'AC') {
                      input.clear();
                    } else {
                      input.text += key;
                    }
                  },
                  child: Text(key),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        FilledButton(onPressed: solve, child: const Text('Calculate')),
        const SizedBox(height: 20),
        for (final row in widget.store.rows('calculations'))
          ListTile(
            title: Text('${row['expression']}'),
            trailing: SelectableText('${row['result']}'),
            onTap: () => setState(() => input.text = '${row['expression']}'),
          ),
      ],
    ),
  );
}

class FocusPage extends StatefulWidget {
  final WorkspaceStore store;
  const FocusPage({super.key, required this.store});
  @override
  State<FocusPage> createState() => _FocusPageState();
}

class _FocusPageState extends State<FocusPage> {
  Timer? ticker;
  Map<String, dynamic> get timer =>
      widget.store.data['timer'] as Map<String, dynamic>;
  int get remaining => timer['running'] == true && timer['endAt'] is num
      ? ((timer['endAt'] as num).toInt() -
                DateTime.now().millisecondsSinceEpoch)
            .clamp(0, 86400000)
      : (timer['remainingMs'] as num? ?? 1500000).toInt();
  @override
  void initState() {
    super.initState();
    ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (timer['running'] == true && remaining == 0) {
        timer['running'] = false;
        timer['remainingMs'] = timer['phase'] == 'work' ? 300000 : 1500000;
        timer['phase'] = timer['phase'] == 'work' ? 'break' : 'work';
        timer['endAt'] = null;
        widget.store.changed();
        notice(context, 'Session complete. Ready when you are.');
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final secs = (remaining / 1000).ceil();
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          heading(
            'Make a little room to focus.',
            'A quiet timer that keeps time across restarts.',
          ),
          const SizedBox(height: 30),
          Text(
            timer['phase'] == 'work' ? 'FOCUS' : 'TAKE A BREATHER',
            style: const TextStyle(letterSpacing: 2),
          ),
          const SizedBox(height: 24),
          Text(
            '${(secs ~/ 60).toString().padLeft(2, '0')}:${(secs % 60).toString().padLeft(2, '0')}',
            style: const TextStyle(fontSize: 76, fontWeight: FontWeight.w300),
          ),
          const SizedBox(height: 32),
          Wrap(
            spacing: 16,
            children: [
              FilledButton.icon(
                onPressed: () {
                  final ms = remaining;
                  timer['running'] = timer['running'] != true;
                  timer['remainingMs'] = ms;
                  timer['endAt'] = timer['running'] == true
                      ? DateTime.now().millisecondsSinceEpoch + ms
                      : null;
                  widget.store.changed();
                },
                icon: Icon(
                  timer['running'] == true ? Icons.pause : Icons.play_arrow,
                ),
                label: Text(timer['running'] == true ? 'Pause' : 'Start focus'),
              ),
              OutlinedButton(
                onPressed: () {
                  timer['running'] = false;
                  timer['endAt'] = null;
                  timer['remainingMs'] = timer['phase'] == 'work'
                      ? 1500000
                      : 300000;
                  widget.store.changed();
                },
                child: const Text('Reset'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class ToolsPage extends StatefulWidget {
  const ToolsPage({super.key});
  @override
  State<ToolsPage> createState() => _ToolsPageState();
}

class _ToolsPageState extends State<ToolsPage> {
  final text = TextEditingController();
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading(
          'The little things, handled.',
          'Quick text tools, entirely on this device.',
        ),
        TextField(
          controller: text,
          maxLines: 8,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Your text'),
        ),
        const SizedBox(height: 12),
        Text(
          '${text.text.length} characters · ${text.text.trim().isEmpty ? 0 : text.text.trim().split(RegExp(r'\s+')).length} words',
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final name in ['UPPERCASE', 'lowercase', 'Clean spaces'])
              OutlinedButton(
                onPressed: () => setState(
                  () => text.text = name == 'UPPERCASE'
                      ? text.text.toUpperCase()
                      : name == 'lowercase'
                      ? text.text.toLowerCase()
                      : text.text.trim().replaceAll(RegExp(r'[ \t]+'), ' '),
                ),
                child: Text(name),
              ),
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: text.text));
                if (context.mounted) notice(context, 'Text copied.');
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy'),
            ),
          ],
        ),
      ],
    ),
  );
}

class ShortcutsPage extends StatelessWidget {
  final WorkspaceStore store;
  const ShortcutsPage({super.key, required this.store});
  Future<void> add(BuildContext context) async {
    final name = TextEditingController(), url = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('New website shortcut'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: url,
              decoration: const InputDecoration(labelText: 'https://…'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved == true) {
      final uri = Uri.tryParse(url.text.trim());
      if (uri != null &&
          ['http', 'https'].contains(uri.scheme) &&
          uri.host.isNotEmpty) {
        store.setRows('shortcuts', [
          ...store.rows('shortcuts'),
          {
            'id': store.newId(),
            'name': name.text.trim().isEmpty ? uri.host : name.text.trim(),
            'target': uri.toString(),
            'kind': 'website',
          },
        ]);
      } else if (context.mounted) {
        notice(context, 'Enter a valid http or https website.');
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    name.dispose();
    url.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      heading('Your usual places.', 'Website shortcuts, one tap away.'),
      FilledButton.icon(
        onPressed: () => add(context),
        icon: const Icon(Icons.add),
        label: const Text('Add website'),
      ),
      const SizedBox(height: 16),
      Expanded(
        child: ListView(
          children: [
            for (final row in store.rows('shortcuts'))
              ClayCard(
                child: ListTile(
                  leading: const Icon(Icons.open_in_new),
                  title: Text('${row['name']}'),
                  subtitle: Text(
                    '${row['target']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () async {
                    final target = '${row['target']}';
                    final uri = Uri.tryParse(target);
                    try {
                      if (row['kind'] == 'website' &&
                          uri != null &&
                          ['http', 'https'].contains(uri.scheme)) {
                        if (Platform.isWindows) {
                          await Process.start('explorer.exe', [
                            target,
                          ], runInShell: false);
                        } else {
                          await const MethodChannel('islanddesk/platform')
                              .invokeMethod<void>('openUrl', {'url': target});
                        }
                      } else if (Platform.isWindows &&
                          (row['kind'] == 'app' || row['kind'] == 'folder')) {
                        await Process.start('explorer.exe', [
                          target,
                        ], runInShell: false);
                      } else {
                        if (context.mounted) {
                          notice(
                            context,
                            'This shortcut is available on the Windows desktop.',
                          );
                        }
                      }
                    } catch (_) {
                      if (context.mounted) {
                        notice(
                          context,
                          'Could not open this shortcut. Check its address.',
                        );
                      }
                    }
                  },
                ),
              ),
          ],
        ),
      ),
    ],
  );
}
