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
  padding: const EdgeInsets.only(bottom: 16),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500, letterSpacing: -.5)),
      const SizedBox(height: 4),
      Text(subtitle, style: const TextStyle(color: clayMuted, fontSize: 12, height: 1.5)),
    ],
  ),
);

class NotesPage extends StatefulWidget {
  final WorkspaceStore store;
  const NotesPage({super.key, required this.store});
  @override
  State<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<NotesPage> {
  final search = TextEditingController(), title = TextEditingController(), body = TextEditingController();
  String selectedId = '';
  bool editing = false; // narrow screens: list or editor
  Timer? saveSoon;

  WorkspaceStore get store => widget.store;

  @override
  void dispose() {
    saveSoon?.cancel();
    if (saveSoon != null) store.changed();
    search.dispose();
    title.dispose();
    body.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get shown {
    final query = search.text.toLowerCase();
    final rows = store.rows('notes').where((n) => '${n['title']} ${n['body']}'.toLowerCase().contains(query)).toList();
    rows.sort((a, b) {
      final pinned = (b['pinned'] == true ? 1 : 0) - (a['pinned'] == true ? 1 : 0);
      return pinned != 0 ? pinned : ((b['updatedAt'] as num?) ?? 0).compareTo((a['updatedAt'] as num?) ?? 0);
    });
    return rows;
  }

  void select(Map<String, dynamic> note) {
    flush();
    setState(() {
      selectedId = '${note['id']}';
      title.text = '${note['title'] ?? ''}';
      body.text = '${note['body'] ?? ''}';
      editing = true;
    });
  }

  void create() {
    flush();
    final note = {'id': store.newId(), 'title': '', 'body': '', 'pinned': false, 'checklist': false, 'updatedAt': DateTime.now().millisecondsSinceEpoch};
    store.setRows('notes', [note, ...store.rows('notes')]);
    search.clear();
    select(note);
  }

  /// Edits save a moment after typing stops, and immediately when leaving the note.
  void edited() {
    final notes = store.rows('notes');
    final i = notes.indexWhere((n) => n['id'] == selectedId);
    if (i < 0) return;
    notes[i] = {...notes[i], 'title': title.text, 'body': body.text, 'updatedAt': DateTime.now().millisecondsSinceEpoch};
    store.data['notes'] = notes;
    saveSoon?.cancel();
    saveSoon = Timer(const Duration(milliseconds: 400), () {
      saveSoon = null;
      store.changed();
    });
    setState(() {});
  }

  void flush() {
    if (saveSoon == null) return;
    saveSoon!.cancel();
    saveSoon = null;
    store.changed();
  }

  void patch(Map<String, dynamic> change) {
    flush();
    store.setRows('notes', [for (final n in store.rows('notes')) n['id'] == selectedId ? {...n, ...change} : n]);
  }

  void delete(Map<String, dynamic> note) {
    flush();
    final previous = store.rows('notes');
    store.setRows('notes', previous.where((n) => n['id'] != note['id']).toList());
    setState(() {
      selectedId = '';
      editing = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: const Text('Note deleted.'),
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () {
          final live = store.rows('notes');
          if (!live.any((n) => n['id'] == note['id'])) store.setRows('notes', [note, ...live]);
        },
      ),
    ));
  }

  static String ago(num? at) {
    if (at == null) return '';
    final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(at.toInt()));
    if (d.inMinutes < 1) return 'Just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    if (d.inDays < 7) return '${d.inDays} d ago';
    final t = DateTime.fromMillisecondsSinceEpoch(at.toInt());
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[t.month - 1]} ${t.day}${t.year == DateTime.now().year ? '' : ', ${t.year}'}';
  }

  Widget list(List<Map<String, dynamic>> notes, int total) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text.rich(TextSpan(children: [
        const TextSpan(text: 'All notes', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
        TextSpan(text: '  $total', style: const TextStyle(fontSize: 11, color: Color(0xff60606a))),
      ])),
      const SizedBox(height: 12),
      TextField(
        controller: search,
        style: const TextStyle(fontSize: 12),
        decoration: const InputDecoration(
          hintText: 'Search notes',
          prefixIcon: Icon(Icons.search_rounded, size: 16, color: Color(0xff6e6e77)),
          prefixIconConstraints: BoxConstraints(minWidth: 32),
          fillColor: Color(0xff161619),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(8)), borderSide: BorderSide.none),
          contentPadding: EdgeInsets.symmetric(vertical: 9),
        ),
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 10),
      Expanded(
        child: notes.isEmpty
            ? Padding(
                padding: const EdgeInsets.only(top: 18),
                child: Text(total == 0 ? 'Your next idea can start here.' : 'No notes match your search.', style: const TextStyle(color: Color(0xff73737d), fontSize: 12)),
              )
            : ListView(
                children: [
                  for (final note in notes)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Material(
                        color: note['id'] == selectedId ? const Color(0xff1c1d21) : Colors.transparent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                          side: BorderSide(color: note['id'] == selectedId ? const Color(0xff303137) : Colors.transparent),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(9),
                          hoverColor: const Color(0xff17171b),
                          onTap: () => select(note),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${note['title']}'.trim().isEmpty ? 'Untitled note' : '${note['title']}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                    if (note['sticky'] is Map) const Icon(Icons.sticky_note_2_outlined, size: 13, color: deskLavender),
                                    if (note['pinned'] == true) const Icon(Icons.push_pin_rounded, size: 13, color: deskLavender),
                                  ],
                                ),
                                if ('${note['body']}'.trim().isNotEmpty) ...[
                                  const SizedBox(height: 5),
                                  Text('${note['body']}'.trim().replaceAll('\n', ' '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Color(0xff85858f))),
                                ],
                                const SizedBox(height: 6),
                                Text(ago(note['updatedAt'] as num?), style: const TextStyle(fontSize: 10, color: Color(0xff666670))),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
      ),
      const SizedBox(height: 10),
      FilledButton.icon(onPressed: create, icon: const Icon(Icons.add, size: 16), label: const Text('New note')),
    ],
  );

  Widget editor(Map<String, dynamic>? note, bool narrow) {
    if (note == null) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.edit_note_rounded, size: 40, color: Color(0xffb7b2d5)),
            SizedBox(height: 12),
            Text('Pick a note or start a new one', style: TextStyle(fontSize: 17)),
            SizedBox(height: 6),
            Text('Notes save as you type and stay on this device.', style: TextStyle(color: Color(0xff777781), fontSize: 12)),
          ],
        ),
      );
    }
    final pinned = note['pinned'] == true, sticky = note['sticky'] is Map;
    final words = body.text.trim().isEmpty ? 0 : body.text.trim().split(RegExp(r'\s+')).length;
    final rtl = RegExp(r'^[^A-Za-z]*[\u0600-\u06ff]').hasMatch('${title.text} ${body.text}'.trim());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (narrow)
              IconButton(
                tooltip: 'All notes',
                onPressed: () {
                  flush();
                  setState(() => editing = false);
                },
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
              ),
            const Text('NOTE', style: TextStyle(fontSize: 9, letterSpacing: 1.3, fontWeight: FontWeight.w600, color: Color(0xff8a8a92))),
            const Spacer(),
            if (Platform.isWindows)
              IconButton(
                tooltip: sticky ? 'Bring back into the island' : 'Put on desktop',
                isSelected: sticky,
                iconSize: 17,
                icon: const Icon(Icons.sticky_note_2_outlined),
                selectedIcon: const Icon(Icons.sticky_note_2, color: deskLavender),
                onPressed: () {
                  final count = store.rows('notes').where((n) => n['sticky'] is Map).length;
                  patch({'sticky': sticky ? null : {'x': 160 + 32 * (count % 8), 'y': 140 + 32 * (count % 8), 'width': 260, 'height': 240}});
                },
              ),
            IconButton(
              tooltip: pinned ? 'Unpin note' : 'Pin note',
              isSelected: pinned,
              iconSize: 17,
              icon: const Icon(Icons.push_pin_outlined),
              selectedIcon: const Icon(Icons.push_pin_rounded, color: deskLavender),
              onPressed: () => patch({'pinned': !pinned}),
            ),
            IconButton(
              tooltip: 'Delete note',
              iconSize: 17,
              icon: const Icon(Icons.delete_outline_rounded, color: Color(0xffd58c8c)),
              onPressed: () => delete(note),
            ),
          ],
        ),
        const SizedBox(height: 6),
        TextField(
          controller: title,
          maxLength: 300,
          autofocus: '${note['title']}'.isEmpty && '${note['body']}'.isEmpty,
          textDirection: rtl ? TextDirection.rtl : null,
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w500, letterSpacing: -1, color: Color(0xfff0eff4)),
          decoration: const InputDecoration(
            counterText: '',
            hintText: 'Note title',
            hintStyle: TextStyle(color: Color(0xff696975)),
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: EdgeInsets.only(bottom: 10),
          ),
          onChanged: (_) => edited(),
        ),
        Expanded(
          child: TextField(
            controller: body,
            maxLength: 200000,
            maxLines: null,
            expands: true,
            textAlignVertical: TextAlignVertical.top,
            textDirection: rtl ? TextDirection.rtl : null,
            style: const TextStyle(fontSize: 13, height: 1.9, color: Color(0xffb2b2bd)),
            decoration: const InputDecoration(
              counterText: '',
              hintText: 'Write a note',
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.zero,
            ),
            onChanged: (_) => edited(),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Text('Edited ${RegExp(r'^[A-Z][a-z]{2} ').hasMatch(ago(note['updatedAt'] as num?)) ? ago(note['updatedAt'] as num?) : ago(note['updatedAt'] as num?).toLowerCase()}', style: const TextStyle(fontSize: 10, color: Color(0xff62626c))),
            const Spacer(),
            Text('$words words', style: const TextStyle(fontSize: 10, color: Color(0xff62626c))),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = store.rows('notes'), notes = shown;
    var note = all.where((n) => n['id'] == selectedId).firstOrNull;
    // Open the first note when nothing is chosen yet (like the desktop app).
    if (note == null && selectedId.isEmpty && all.isNotEmpty) {
      note = notes.isEmpty ? null : notes.first;
      if (note != null) {
        selectedId = '${note['id']}';
        title.text = '${note['title'] ?? ''}';
        body.text = '${note['body'] ?? ''}';
      }
    }
    // Changed elsewhere (a desktop sticky, or Undo) while nothing is waiting to save here: show it.
    if (note != null && saveSoon == null && (title.text != '${note['title'] ?? ''}' || body.text != '${note['body'] ?? ''}')) {
      final fresh = note;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || saveSoon != null || fresh['id'] != selectedId) return;
        if (title.text != '${fresh['title'] ?? ''}') title.text = '${fresh['title'] ?? ''}';
        if (body.text != '${fresh['body'] ?? ''}') body.text = '${fresh['body'] ?? ''}';
      });
    }
    return LayoutBuilder(
      builder: (context, size) {
        final narrow = size.maxWidth < 620;
        if (narrow) return editing && note != null ? editor(note, true) : list(notes, all.length);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 214,
              padding: const EdgeInsets.only(right: 18),
              decoration: const BoxDecoration(border: Border(right: BorderSide(color: Color(0xff222226)))),
              child: list(notes, all.length),
            ),
            const SizedBox(width: 24),
            Expanded(child: editor(note, false)),
          ],
        );
      },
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
        isDense: true,
        style: const TextStyle(fontSize: 11, color: Color(0xffb0b0b9)),
        dropdownColor: const Color(0xff1c1c20),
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
        isDense: true,
        style: const TextStyle(fontSize: 11, color: Color(0xffb0b0b9)),
        dropdownColor: const Color(0xff1c1c20),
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
    var remind = '${task['reminderAt'] ?? ''}';
    var days = <int>[...((task['reminderDays'] as List?) ?? const []).whereType<int>()];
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
                const SizedBox(height: 8),
                Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  TextButton.icon(
                    icon: const Icon(Icons.notifications_outlined),
                    label: Text(remind.isEmpty ? 'Remind me' : 'Reminder ${remind.replaceFirst('T', ' at ')}'),
                    onPressed: () async {
                      final start = DateTime.tryParse(remind) ?? DateTime.now().add(const Duration(hours: 1));
                      final date = await showDatePicker(context: context, initialDate: start, firstDate: DateTime(2000), lastDate: DateTime(2100));
                      if (date == null || !context.mounted) return;
                      final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(start));
                      if (time == null) return;
                      setDialog(() => remind = '${localDate(date)}T${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}');
                    },
                  ),
                  if (remind.isNotEmpty)
                    TextButton(onPressed: () => setDialog(() { remind = ''; days = []; }), child: const Text('No reminder')),
                ]),
                if (remind.isNotEmpty)
                  Wrap(spacing: 4, children: [
                    for (final (i, name) in const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'].indexed)
                      FilterChip(
                        label: Text(name),
                        selected: days.contains(i),
                        onSelected: (on) => setDialog(() => on ? (days = [...days, i]..sort()) : days.remove(i)),
                      ),
                  ]),
                if (remind.isNotEmpty)
                  const Text('Pick days to repeat the reminder weekly, or none for once.', style: TextStyle(color: clayMuted, fontSize: 12)),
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
      final oldDays = ((task['reminderDays'] as List?) ?? const []).join(',');
      if (remind != '${task['reminderAt'] ?? ''}' || days.join(',') != oldDays) {
        // A changed reminder starts fresh, like on desktop.
        next['reminderAt'] = remind;
        next['reminderDays'] = days;
        next['notified'] = false;
        next.remove('reminderLastAt');
      }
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
    const small = TextStyle(fontSize: 11, color: Color(0xffb0b0b9));
    Color priorityColor(Object? p) => p == 'high' ? const Color(0xffd59785) : p == 'low' ? const Color(0xff859a8d) : const Color(0xff8b8b96);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: Text('Task list', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500, letterSpacing: -.5))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(color: const Color(0xff19191d), border: Border.all(color: const Color(0xff2b2b2e)), borderRadius: BorderRadius.circular(20)),
              child: Text('${all.length - open} complete · $open to go', style: const TextStyle(fontSize: 11, color: Color(0xff9797a1))),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            for (final (value, label) in const [('today', 'Today'), ('all', 'All tasks'), ('done', 'Completed')])
              Padding(
                padding: const EdgeInsets.only(right: 5),
                child: TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: filter == value ? const Color(0xff23232a) : null,
                    foregroundColor: filter == value ? deskLavender : const Color(0xff7f7f89),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    minimumSize: Size.zero,
                  ),
                  onPressed: () => setState(() => filter = value),
                  child: Text(label, style: const TextStyle(fontSize: 11)),
                ),
              ),
          ],
        ),
        // Capture card.
        Container(
          margin: const EdgeInsets.symmetric(vertical: 12),
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
          decoration: BoxDecoration(color: const Color(0xff161619), border: Border.all(color: const Color(0xff2a2a30)), borderRadius: BorderRadius.circular(12)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.add_rounded, size: 18, color: Color(0xff6d6d78)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: input,
                      maxLength: 2000,
                      style: const TextStyle(fontSize: 13),
                      decoration: const InputDecoration(
                        counterText: '',
                        hintText: 'Enter a task',
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => add(),
                    ),
                  ),
                  FilledButton(
                    onPressed: input.text.trim().isEmpty ? null : add,
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 12)),
                    child: const Row(mainAxisSize: MainAxisSize.min, children: [Text('Add task'), SizedBox(width: 6), Icon(Icons.arrow_forward_rounded, size: 15)]),
                  ),
                ],
              ),
              const Divider(color: Color(0xff29292f)),
              DefaultTextStyle.merge(
                style: small,
                child: Wrap(
                  spacing: 14,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    priorityMenu(priority, (v) => setState(() => priority = v)),
                    repeatMenu(repeat, (v) => setState(() => repeat = v)),
                    TextButton.icon(
                      style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6), minimumSize: const Size(0, 30)),
                      icon: const Icon(Icons.event_outlined, size: 15),
                      label: Text(due.isEmpty ? 'No due date' : 'Due ${dueLabel(due)}', style: const TextStyle(fontSize: 11)),
                      onPressed: () async {
                        final v = await pickDate(due);
                        if (v != null) setState(() => due = v);
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: tasks.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.check_box_outlined, size: 36, color: Color(0xffb7b2d5)),
                      const SizedBox(height: 10),
                      Text(filter == 'done' ? 'No completed tasks' : 'No tasks in this view', style: const TextStyle(fontSize: 17)),
                      const SizedBox(height: 6),
                      Text(filter == 'done' ? 'Your completed tasks will collect here.' : 'Add a task or choose a different filter.', style: const TextStyle(color: Color(0xff777781), fontSize: 12)),
                    ],
                  ),
                )
              : ListView.builder(
                  itemCount: tasks.length,
                  itemBuilder: (context, i) {
                    final task = tasks[i], done = task['done'] == true, due = '${task['due'] ?? ''}';
                    final late = !done && due.isNotEmpty && due.compareTo(today) < 0;
                    final repeat = task['repeat'], remind = '${task['reminderAt'] ?? ''}';
                    return Container(
                      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xff212125)))),
                      child: InkWell(
                        onTap: () => edit(task),
                        hoverColor: const Color(0xff121215),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          child: Row(
                            children: [
                              // Square check, like the desktop list.
                              InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () => toggle(task),
                                child: Tooltip(
                                  message: done ? 'Reopen' : 'Complete',
                                  child: Container(
                                    width: 18,
                                    height: 18,
                                    decoration: BoxDecoration(
                                      color: done ? clayMint : null,
                                      border: Border.all(color: done ? const Color(0xff8bb69a) : const Color(0xff53535e)),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: done ? const Icon(Icons.check_rounded, size: 13, color: Color(0xff14241a)) : null,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  '${task['text']}',
                                  style: TextStyle(fontSize: 13, height: 1.5, color: done ? const Color(0xff6f6f77) : null, decoration: done ? TextDecoration.lineThrough : null),
                                ),
                              ),
                              if (remind.isNotEmpty) const Padding(padding: EdgeInsets.only(left: 8), child: Icon(Icons.notifications_none_rounded, size: 14, color: Color(0xff8b8b96))),
                              if (repeat is String && repeatLabels.containsKey(repeat))
                                Padding(
                                  padding: const EdgeInsets.only(left: 8),
                                  child: Tooltip(message: 'Repeats ${repeatLabels[repeat]!.toLowerCase()}', child: const Icon(Icons.repeat_rounded, size: 14, color: Color(0xff8b8b96))),
                                ),
                              SizedBox(
                                width: 72,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    Container(width: 5, height: 5, decoration: BoxDecoration(color: priorityColor(task['priority']), shape: BoxShape.circle)),
                                    const SizedBox(width: 5),
                                    Text('${task['priority'] ?? 'medium'}'.replaceRange(0, 1, '${task['priority'] ?? 'medium'}'[0].toUpperCase()), style: TextStyle(fontSize: 10, color: priorityColor(task['priority']))),
                                  ],
                                ),
                              ),
                              SizedBox(
                                width: 64,
                                child: Text(
                                  due.isEmpty ? '' : due == today ? 'Today' : dueLabel(due),
                                  textAlign: TextAlign.right,
                                  style: TextStyle(fontSize: 10, color: late ? const Color(0xffe9a68f) : const Color(0xff8a8a93)),
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: 'Delete task',
                                iconSize: 16,
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.delete_outline_rounded),
                                onPressed: () => delete(task),
                              ),
                            ],
                          ),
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
  final focus = FocusNode();
  String answer = '0', error = '';
  static const keys = ['AC', '(', ')', '÷', '7', '8', '9', '×', '4', '5', '6', '−', '1', '2', '3', '+', '%', '0', '.', '='];

  @override
  void dispose() {
    input.dispose();
    focus.dispose();
    super.dispose();
  }

  static String format(double n) {
    if (n.abs() < 1e15 && n == n.truncateToDouble()) return n.toInt().toString();
    final text = n.toStringAsPrecision(12);
    return text.contains('e') ? text : text.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  void solve() {
    final expression = input.text.trim();
    if (expression.isEmpty) return;
    try {
      final result = format(calculate(expression));
      setState(() {
        answer = result;
        error = '';
      });
      widget.store.setRows('calculations', [
        {'id': widget.store.newId(), 'expression': expression, 'result': result, 'at': DateTime.now().millisecondsSinceEpoch},
        ...widget.store.rows('calculations'),
      ].take(200).toList());
    } catch (_) {
      setState(() => error = 'Check your calculation and try again.');
    }
  }

  void press(String key) {
    switch (key) {
      case '=':
        solve();
      case 'AC':
        input.clear();
        setState(() {
          answer = '0';
          error = '';
        });
      default:
        final next = input.text + key;
        input.value = TextEditingValue(text: next.length > 500 ? next.substring(0, 500) : next, selection: TextSelection.collapsed(offset: next.length.clamp(0, 500)));
        setState(() => error = '');
    }
    focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final history = widget.store.rows('calculations');
    final calculator = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('EXPRESSION', style: TextStyle(fontSize: 9, letterSpacing: 1.7, fontWeight: FontWeight.w600, color: Color(0xff8a8a92))),
        const SizedBox(height: 10),
        TextField(
          controller: input,
          focusNode: focus,
          autofocus: true,
          maxLength: 500,
          textAlign: TextAlign.right,
          style: const TextStyle(fontSize: 15, color: Color(0xffa4a4b0)),
          decoration: const InputDecoration(
            counterText: '',
            hintText: 'Type a calculation…',
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: EdgeInsets.zero,
          ),
          onChanged: (_) => error.isEmpty ? null : setState(() => error = ''),
          onSubmitted: (_) {
            solve();
            focus.requestFocus();
          },
        ),
        SizedBox(
          height: 62,
          child: FittedBox(
            alignment: Alignment.centerRight,
            fit: BoxFit.scaleDown,
            child: SelectableText(
              answer,
              style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w300, letterSpacing: -1, fontFeatures: [FontFeature.tabularFigures()]),
            ),
          ),
        ),
        SizedBox(
          height: 16,
          child: Text(error, textAlign: TextAlign.right, style: const TextStyle(fontSize: 11, color: Color(0xffe8aa94))),
        ),
        const SizedBox(height: 6),
        GridView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          // Fixed-height keys (43 px), like the desktop keypad.
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 7, crossAxisSpacing: 7, mainAxisExtent: 46),
          children: [
            for (final (i, key) in keys.indexed)
              Material(
                color: key == '='
                    ? clayMint
                    : i < 3
                    ? const Color(0xff2d2d36)
                    : '÷×−+'.contains(key)
                    ? const Color(0xff262633)
                    : const Color(0xff1d1d23),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: key == '=' ? BorderSide.none : const BorderSide(color: Color(0xff282830)),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  hoverColor: const Color(0x22ffffff),
                  onTap: () => press(key),
                  child: Center(
                    child: Text(
                      key,
                      style: TextStyle(
                        fontSize: key == '=' ? 22 : i < 3 ? 13 : 18,
                        color: key == '='
                            ? const Color(0xff182a20)
                            : i < 3
                            ? const Color(0xffcccbd9)
                            : '÷×−+'.contains(key)
                            ? deskLavender
                            : deskText,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        const Text('Keyboard ready · Enter to calculate · % means ÷100', textAlign: TextAlign.center, style: TextStyle(fontSize: 10, color: clayMuted)),
      ],
    );
    final recent = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: Text('Recent calculations', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
            if (history.isNotEmpty)
              TextButton(
                onPressed: () {
                  final previous = widget.store.rows('calculations');
                  widget.store.setRows('calculations', []);
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: const Text('History cleared.'),
                    action: SnackBarAction(label: 'Undo', onPressed: () => widget.store.setRows('calculations', previous)),
                  ));
                },
                child: const Text('Clear'),
              ),
          ],
        ),
        Expanded(
          child: history.isEmpty
              ? const Padding(padding: EdgeInsets.only(top: 20), child: Text('No calculations yet.', style: TextStyle(color: Color(0xff73737d), fontSize: 12)))
              : ListView.separated(
                  itemCount: history.length,
                  separatorBuilder: (_, _) => const Divider(color: Color(0xff242429)),
                  itemBuilder: (context, i) {
                    final row = history[i];
                    return Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () {
                              input.text = '${row['expression']}';
                              setState(() {
                                answer = '${row['result']}';
                                error = '';
                              });
                              focus.requestFocus();
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('${row['expression']}', style: const TextStyle(fontSize: 11, color: Color(0xff7e7e8a))),
                                  const SizedBox(height: 4),
                                  Text('= ${row['result']}', style: const TextStyle(fontSize: 17, color: Color(0xffd2d2dd), letterSpacing: -.5)),
                                ],
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Copy result',
                          iconSize: 16,
                          icon: const Icon(Icons.copy_rounded),
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: '${row['result']}'));
                            if (context.mounted) notice(context, 'Result copied.');
                          },
                        ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, size) {
        // Wide: keypad and history side by side, like the desktop island. Narrow: stacked.
        if (size.maxWidth >= 620) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: SingleChildScrollView(child: Align(alignment: Alignment.topLeft, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: calculator)))),
              const SizedBox(width: 24),
              Container(
                width: 250,
                padding: const EdgeInsets.only(left: 22),
                decoration: const BoxDecoration(border: Border(left: BorderSide(color: Color(0xff232328)))),
                child: recent,
              ),
            ],
          );
        }
        return SingleChildScrollView(child: Column(children: [calculator, const SizedBox(height: 18), SizedBox(height: 260, child: recent)]));
      },
    );
  }
}

class FocusPage extends StatelessWidget {
  final WorkspaceStore store;
  const FocusPage({super.key, required this.store});

  /// The app's one-second ticker finishes phases and sends notifications; this page only shows and controls.
  void act(String action) {
    timerAction(store.data['timer'] as Map<String, dynamic>, store.settings, action, DateTime.now().millisecondsSinceEpoch);
    store.changed();
  }

  @override
  Widget build(BuildContext context) {
    final timer = store.data['timer'] as Map<String, dynamic>;
    final running = timer['running'] == true, phase = '${timer['phase']}';
    final left = timerRemaining(timer, DateTime.now().millisecondsSinceEpoch);
    final total = phaseMs(phase, store.settings);
    return SingleChildScrollView(
      child: Column(
        children: [
          heading('Make a little room to focus.', 'A quiet timer that keeps time across restarts.'),
          const SizedBox(height: 20),
          Text(phase == 'work' ? 'FOCUS' : phase == 'longBreak' ? 'LONG BREAK' : 'TAKE A BREATHER', style: const TextStyle(letterSpacing: 2)),
          const SizedBox(height: 18),
          Text(clockText(left), style: const TextStyle(fontSize: 76, fontWeight: FontWeight.w300, fontFeatures: [FontFeature.tabularFigures()])),
          SizedBox(width: 320, child: LinearProgressIndicator(value: total == 0 ? 0 : 1 - left / total)),
          const SizedBox(height: 12),
          Text('${timer['completed'] ?? 0} sessions completed', style: const TextStyle(color: clayMuted)),
          const SizedBox(height: 24),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: () => act('toggle'),
                icon: Icon(running ? Icons.pause : Icons.play_arrow),
                label: Text(running ? 'Pause' : phase == 'work' ? 'Start focus' : 'Start break'),
              ),
              OutlinedButton(onPressed: () => act('reset'), child: const Text('Reset')),
              OutlinedButton(onPressed: () => act('skip'), child: Text(phase == 'work' ? 'Skip to break' : 'Skip to focus')),
            ],
          ),
          const SizedBox(height: 16),
          Text('${store.settings['workMinutes']} min focus · ${store.settings['breakMinutes']} min break · change in Settings',
              style: const TextStyle(color: clayMuted, fontSize: 12)),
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
