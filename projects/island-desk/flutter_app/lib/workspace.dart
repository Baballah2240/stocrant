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
        TextSpan(text: '  $total', style: const TextStyle(fontSize: 11, color: clayFaint)),
      ])),
      const SizedBox(height: 12),
      TextField(
        controller: search,
        style: const TextStyle(fontSize: 12),
        decoration: const InputDecoration(
          hintText: 'Search notes',
          prefixIcon: Icon(Icons.search_rounded, size: 16, color: clayFaint),
          prefixIconConstraints: BoxConstraints(minWidth: 32),
          fillColor: clayWell,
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
                child: Text(total == 0 ? 'Your next idea can start here.' : 'No notes match your search.', style: const TextStyle(color: clayFaint, fontSize: 12)),
              )
            : ListView(
                children: [
                  for (final (i, note) in notes.indexed)
                    Appear(key: ValueKey(note['id']), index: i, child: Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Material(
                        color: note['id'] == selectedId ? clayWell : Colors.transparent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                          side: BorderSide(color: note['id'] == selectedId ? selectedEdge : Colors.transparent),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(9),
                          hoverColor: clayWell,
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
                                  Text('${note['body']}'.trim().replaceAll('\n', ' '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: clayFaint)),
                                ],
                                const SizedBox(height: 6),
                                Text(ago(note['updatedAt'] as num?), style: const TextStyle(fontSize: 10, color: clayFaint)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    )),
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
            Icon(Icons.edit_note_rounded, size: 40, color: clayLilac),
            SizedBox(height: 12),
            Text('Pick a note or start a new one', style: TextStyle(fontSize: 17)),
            SizedBox(height: 6),
            Text('Notes save as you type and stay on this device.', style: TextStyle(color: clayFaint, fontSize: 12)),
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
            const Text('NOTE', style: TextStyle(fontSize: 9, letterSpacing: 1.3, fontWeight: FontWeight.w600, color: clayFaint)),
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
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w500, letterSpacing: -1, color: clayText),
          decoration: const InputDecoration(
            counterText: '',
            hintText: 'Note title',
            hintStyle: TextStyle(color: clayFaint),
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
            style: const TextStyle(fontSize: 13, height: 1.9, color: clayMuted),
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
            Text('Edited ${RegExp(r'^[A-Z][a-z]{2} ').hasMatch(ago(note['updatedAt'] as num?)) ? ago(note['updatedAt'] as num?) : ago(note['updatedAt'] as num?).toLowerCase()}', style: const TextStyle(fontSize: 10, color: clayFaint)),
            const Spacer(),
            Text('$words words', style: const TextStyle(fontSize: 10, color: clayFaint)),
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
            SizedBox(width: 240, child: Clay(radius: 22, padding: const EdgeInsets.all(14), child: list(notes, all.length))),
            const SizedBox(width: 18),
            Expanded(
              child: Clay(
                radius: 22,
                deep: true,
                padding: const EdgeInsets.fromLTRB(22, 12, 18, 14),
                child: AnimatedSwitcher(
                  duration: Motion.of(Motion.base),
                  switchInCurve: Motion.easeOut,
                  transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, .02), end: Offset.zero).animate(a), child: c)),
                  child: KeyedSubtree(key: ValueKey(note?['id']), child: editor(note, false)),
                ),
              ),
            ),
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
        style: const TextStyle(fontFamily: appFont, fontSize: 11, color: clayMuted),
        dropdownColor: clayWell,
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
        style: const TextStyle(fontFamily: appFont, fontSize: 11, color: clayMuted),
        dropdownColor: clayWell,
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
    const small = TextStyle(fontSize: 11, color: clayMuted);
    Color priorityColor(Object? p) => p == 'high' ? const Color(0xffd59785) : clayFaint;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: Text('Task list', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500, letterSpacing: -.5))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(color: clayWell, border: Border.all(color: deskLine), borderRadius: BorderRadius.circular(20)),
              child: Text('${all.length - open} complete · $open to go', style: const TextStyle(fontSize: 11, color: clayMuted)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          runSpacing: 5,
          children: [
            for (final (value, label) in const [('today', 'Today'), ('all', 'All tasks'), ('done', 'Completed')])
              Padding(
                padding: const EdgeInsets.only(right: 5),
                child: TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: filter == value ? selectedFill : null,
                    foregroundColor: filter == value ? islandGreen : clayFaint,
                    side: BorderSide(color: filter == value ? selectedEdge : Colors.transparent),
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
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Clay(
          radius: 20,
          deep: true,
          padding: const EdgeInsets.fromLTRB(14, 6, 10, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.add_rounded, size: 18, color: clayFaint),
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
              const Divider(color: deskRaised),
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
        )),
        Expanded(
          child: tasks.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.check_box_outlined, size: 36, color: clayLilac),
                      const SizedBox(height: 10),
                      Text(filter == 'done' ? 'No completed tasks' : 'No tasks in this view', style: const TextStyle(fontSize: 17)),
                      const SizedBox(height: 6),
                      Text(filter == 'done' ? 'Your completed tasks will collect here.' : 'Add a task or choose a different filter.', style: const TextStyle(color: clayFaint, fontSize: 12)),
                    ],
                  ),
                )
              : ListView.builder(
                  itemCount: tasks.length,
                  itemBuilder: (context, i) {
                    final task = tasks[i], done = task['done'] == true, due = '${task['due'] ?? ''}';
                    final late = !done && due.isNotEmpty && due.compareTo(today) < 0;
                    final repeat = task['repeat'], remind = '${task['reminderAt'] ?? ''}';
                    return Appear(key: ValueKey(task['id']), index: i, child: Container(
                      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: deskLine))),
                      child: InkWell(
                        onTap: () => edit(task),
                        hoverColor: clayWell,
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
                                      border: Border.all(color: done ? clayMint : clayFaint),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: done ? const Icon(Icons.check_rounded, size: 13, color: clayWell) : null,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  '${task['text']}',
                                  style: TextStyle(fontSize: 13, height: 1.5, color: done ? clayFaint : null, decoration: done ? TextDecoration.lineThrough : null),
                                ),
                              ),
                              if (remind.isNotEmpty) const Padding(padding: EdgeInsets.only(left: 8), child: Icon(Icons.notifications_none_rounded, size: 14, color: clayFaint)),
                              if (repeat is String && repeatLabels.containsKey(repeat))
                                Padding(
                                  padding: const EdgeInsets.only(left: 8),
                                  child: Tooltip(message: 'Repeats ${repeatLabels[repeat]!.toLowerCase()}', child: const Icon(Icons.repeat_rounded, size: 14, color: clayFaint)),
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
                                  style: TextStyle(fontSize: 10, color: late ? const Color(0xffe9a68f) : clayFaint),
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
                    ));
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
        const Text('EXPRESSION', style: TextStyle(fontSize: 9, letterSpacing: 1.7, fontWeight: FontWeight.w600, color: clayFaint)),
        const SizedBox(height: 10),
        TextField(
          controller: input,
          focusNode: focus,
          autofocus: true,
          maxLength: 500,
          textAlign: TextAlign.right,
          style: const TextStyle(fontSize: 15, color: clayMuted),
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
            child: AnimatedSwitcher(
              duration: Motion.of(Motion.base),
              switchInCurve: Motion.spring,
              transitionBuilder: (c, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: .9, end: 1.0).animate(a), alignment: Alignment.centerRight, child: c)),
              child: SelectableText(
                answer,
                key: ValueKey(answer),
                style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w300, letterSpacing: -1, color: clayMint, fontFeatures: [FontFeature.tabularFigures()]),
              ),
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
              ClayButton(
                tone: key == '='
                    ? ClayTone.action
                    : '÷×−+'.contains(key)
                    ? ClayTone.selected
                    : i < 3
                    ? ClayTone.control
                    : ClayTone.card,
                radius: 14,
                padding: EdgeInsets.zero,
                onTap: () => press(key),
                child: Text(key, style: TextStyle(fontSize: key == '=' ? 22 : i < 3 ? 13 : 19, fontWeight: key == '=' || '÷×−+'.contains(key) ? FontWeight.w700 : FontWeight.w500)),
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
              ? const Padding(padding: EdgeInsets.only(top: 20), child: Text('No calculations yet.', style: TextStyle(color: clayFaint, fontSize: 12)))
              : ListView.separated(
                  itemCount: history.length,
                  separatorBuilder: (_, _) => const Divider(color: deskRaised),
                  itemBuilder: (context, i) {
                    final row = history[i];
                    return Appear(key: ValueKey(row['id']), index: i, child: Row(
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
                                  Text('${row['expression']}', style: const TextStyle(fontSize: 11, color: clayFaint)),
                                  const SizedBox(height: 4),
                                  Text('= ${row['result']}', style: const TextStyle(fontSize: 17, color: clayText, letterSpacing: -.5)),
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
                    ));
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
              Expanded(child: SingleChildScrollView(child: Align(alignment: Alignment.topLeft, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460), child: Clay(radius: 24, deep: true, padding: const EdgeInsets.all(20), child: calculator))))),
              const SizedBox(width: 24),
              SizedBox(width: 270, child: Clay(radius: 22, padding: const EdgeInsets.fromLTRB(18, 12, 8, 12), child: recent)),
            ],
          );
        }
        return SingleChildScrollView(child: Column(children: [calculator, const SizedBox(height: 18), SizedBox(height: 260, child: recent)]));
      },
    );
  }
}

class FocusPage extends StatefulWidget {
  final WorkspaceStore store;
  const FocusPage({super.key, required this.store});
  @override
  State<FocusPage> createState() => _FocusPageState();
}

class _FocusPageState extends State<FocusPage> with SingleTickerProviderStateMixin {
  // A slow "breathing" glow around the ring while a session runs.
  late final AnimationController breath = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  WorkspaceStore get store => widget.store;
  Map<String, dynamic> get timer => store.data['timer'] as Map<String, dynamic>;

  @override
  void dispose() {
    breath.dispose();
    super.dispose();
  }

  /// The app's one-second ticker finishes phases and notifies; this page shows and controls.
  void act(String action) {
    timerAction(timer, store.settings, action, DateTime.now().millisecondsSinceEpoch);
    store.changed();
  }

  void setLength(String key, int value) {
    store.settings[key] = value;
    // Like the desktop app: a stopped timer picks up its new length straight away.
    if (timer['running'] != true) timer['remainingMs'] = phaseMs('${timer['phase']}', store.settings);
    store.changed();
  }

  @override
  Widget build(BuildContext context) {
    final running = timer['running'] == true, phase = '${timer['phase']}';
    if (running && !breath.isAnimating && !Motion.reduced) breath.repeat(reverse: true);
    if (!running && breath.isAnimating) breath.stop();
    final left = timerRemaining(timer, DateTime.now().millisecondsSinceEpoch);
    final total = phaseMs(phase, store.settings);
    final percent = total == 0 ? 0.0 : (left / total).clamp(0.0, 1.0);
    final main = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ClaySegmented<String>(
          options: const [('work', 'Focus'), ('break', 'Break')],
          value: phase == 'work' ? 'work' : 'break',
          onChanged: (v) => act(v),
        ),
        const SizedBox(height: 14),
        AnimatedBuilder(
          animation: breath,
          builder: (context, child) => Container(
            width: 260,
            height: 260,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(color: const Color(0x4d000010), blurRadius: 30, offset: const Offset(0, 14)),
                if (running) BoxShadow(color: clayMint.withValues(alpha: .10 + .16 * breath.value), blurRadius: 30 + 18 * breath.value, spreadRadius: 2),
              ],
            ),
            child: child,
          ),
          child: Clay(
            radius: 130,
            deep: true,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: percent),
                duration: Motion.of(const Duration(milliseconds: 700)),
                curve: Motion.easeOut,
                builder: (context, value, _) => CustomPaint(
                  painter: _RingPainter(value),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          phase == 'work' ? 'FOCUS SESSION' : phase == 'longBreak' ? 'LONG BREAK' : 'SHORT BREAK',
                          style: const TextStyle(fontSize: 9, letterSpacing: 1.4, fontWeight: FontWeight.w700, color: clayMint),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(width: 180, child: FittedBox(fit: BoxFit.scaleDown, child: RollingText(clockText(left), style: const TextStyle(fontSize: 54, fontWeight: FontWeight.w300, letterSpacing: -2, height: 1.15, fontFeatures: [FontFeature.tabularFigures()])))),
                        const SizedBox(height: 6),
                        AnimatedSwitcher(
                          duration: Motion.of(Motion.fast),
                          child: Text(running ? 'Timer running' : 'Timer stopped', key: ValueKey(running), style: const TextStyle(fontSize: 11, color: clayFaint)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 22),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClayButton(tooltip: 'Reset timer', radius: 22, width: 44, height: 44, padding: EdgeInsets.zero, onTap: () => act('reset'), child: const Icon(Icons.replay_rounded)),
            const SizedBox(width: 16),
            ClayButton(
              tone: running ? ClayTone.peach : ClayTone.action,
              radius: 18,
              width: 176,
              padding: const EdgeInsets.symmetric(vertical: 13),
              onTap: () => act('toggle'),
              child: AnimatedSwitcher(
                duration: Motion.of(Motion.fast),
                child: FittedBox(
                  key: ValueKey(running),
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [Icon(running ? Icons.pause_rounded : Icons.play_arrow_rounded), const SizedBox(width: 8), Text(running ? 'Pause session' : 'Start session')],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            ClayButton(tooltip: 'Skip session', radius: 22, width: 44, height: 44, padding: EdgeInsets.zero, onTap: () => act('skip'), child: const Icon(Icons.skip_next_rounded)),
          ],
        ),
      ],
    );
    final every = ((store.settings['longBreakEvery'] as num?) ?? 4).toInt();
    final inCycle = ((timer['sessions'] as num?) ?? 0).toInt() % every;
    Widget stepper(String key, String label, int min, int max, String unit) {
      final value = ((store.settings[key] as num?) ?? min).toInt();
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 12, color: clayMuted))),
            ClayButton(tooltip: 'Less', radius: 10, width: 28, height: 28, padding: EdgeInsets.zero, onTap: value <= min ? null : () => setLength(key, value - 1), child: const Icon(Icons.remove_rounded, size: 15)),
            SizedBox(
              width: 58,
              child: Center(
                child: AnimatedSwitcher(
                  duration: Motion.of(Motion.fast),
                  transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)),
                  child: FittedBox(key: ValueKey(value), fit: BoxFit.scaleDown, child: Text('$value $unit', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                ),
              ),
            ),
            ClayButton(tooltip: 'More', radius: 10, width: 28, height: 28, padding: EdgeInsets.zero, onTap: value >= max ? null : () => setLength(key, value + 1), child: const Icon(Icons.add_rounded, size: 15)),
          ],
        ),
      );
    }

    final side = Clay(
      radius: 22,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Session lengths', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, letterSpacing: -.4)),
          const SizedBox(height: 6),
          const Text('Shape your rhythm. Changes apply to the next session.', style: TextStyle(fontSize: 11, color: clayFaint, height: 1.6)),
          const SizedBox(height: 12),
          stepper('workMinutes', 'Focus', 1, 180, 'min'),
          stepper('breakMinutes', 'Short break', 1, 60, 'min'),
          stepper('longBreakMinutes', 'Long break', 1, 120, 'min'),
          stepper('longBreakEvery', 'Long break every', 2, 12, 'sessions'),
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < every; i++)
                AnimatedContainer(
                  duration: Motion.of(Motion.base),
                  curve: Motion.spring,
                  width: i < inCycle ? 14 : 9,
                  height: 9,
                  decoration: BoxDecoration(color: i < inCycle ? clayMint : clayWell, borderRadius: BorderRadius.circular(5), border: Border.all(color: clayEdge)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text('${timer['completed'] ?? 0} sessions completed', style: const TextStyle(fontSize: 11, color: clayFaint)),
          const SizedBox(height: 10),
          const Text('Start each break yourself. The timer keeps time while the island is folded away.', style: TextStyle(fontSize: 10, color: clayFaint, height: 1.6)),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, size) => size.maxWidth >= 700
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: SingleChildScrollView(child: main)),
                const SizedBox(width: 26),
                SizedBox(width: 270, child: SingleChildScrollView(child: side)),
              ],
            )
          : SingleChildScrollView(child: Column(children: [main, const SizedBox(height: 22), side])),
    );
  }
}

/// The timer ring: a recessed track and a mint-to-lilac progress arc with a rounded end.
class _RingPainter extends CustomPainter {
  final double value;
  _RingPainter(this.value);
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final ring = rect.deflate(6);
    canvas.drawArc(ring, 0, 6.283, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..color = const Color(0x66060914));
    if (value <= 0) return;
    canvas.drawArc(ring, -1.5708, 6.283 * value, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round
      ..shader = const SweepGradient(colors: [clayMint, clayLilac, clayMint], transform: GradientRotation(-1.5708)).createShader(ring));
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value;
}

const unitGroups = <String, Map<String, double>>{
  'Length': {'Meters': 1, 'Kilometers': 1000, 'Centimeters': 0.01, 'Miles': 1609.344, 'Feet': 0.3048, 'Inches': 0.0254},
  'Weight': {'Kilograms': 1, 'Grams': 0.001, 'Pounds': 0.45359237, 'Ounces': 0.028349523125},
  'Volume': {'Liters': 1, 'Milliliters': 0.001, 'US gallons': 3.785411784, 'US cups': 0.2365882365},
  'Temperature': {'Celsius': 1, 'Fahrenheit': 1, 'Kelvin': 1},
};

/// Unit conversion with the desktop app's fixed definitions. Returns null for invalid input.
double? convertUnits(String group, String from, String to, double value) {
  if (!value.isFinite) return null;
  if (group == 'Temperature') {
    final celsius = from == 'Celsius' ? value : from == 'Fahrenheit' ? (value - 32) * 5 / 9 : value - 273.15;
    return to == 'Celsius' ? celsius : to == 'Fahrenheit' ? celsius * 9 / 5 + 32 : celsius + 273.15;
  }
  final units = unitGroups[group]!;
  return value * units[from]! / units[to]!;
}

class ToolsPage extends StatefulWidget {
  const ToolsPage({super.key});
  @override
  State<ToolsPage> createState() => _ToolsPageState();
}

class _ToolsPageState extends State<ToolsPage> {
  final text = TextEditingController(), value = TextEditingController(text: '1'), days = TextEditingController(text: '7');
  String tool = 'convert', group = 'Length', from = 'Meters', to = 'Feet';
  DateTime start = DateTime.now(), end = DateTime.now();
  double swapTurns = 0;

  @override
  void dispose() {
    text.dispose();
    value.dispose();
    days.dispose();
    super.dispose();
  }

  static const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  static String longDate(DateTime d) => '${months[d.month - 1]} ${d.day}, ${d.year}';
  static String number(double n) {
    final fixed = double.parse(n.toStringAsPrecision(10));
    if (fixed == fixed.truncateToDouble() && fixed.abs() < 1e15) {
      return fixed.toInt().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
    }
    final parts = fixed.toString().split('.');
    return '${parts[0].replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},')}.${parts.length > 1 ? parts[1] : ''}';
  }

  Widget dropdown(String current, List<String> items, ValueChanged<String> onChanged) => Clay(
    tone: ClayTone.control,
    radius: 12,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: LayoutBuilder(builder: (context, size) => DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: current,
        isDense: true,
        isExpanded: size.maxWidth < 180, // narrow columns: fit the space and shorten the label
        borderRadius: BorderRadius.circular(14),
        dropdownColor: deskRaised,
        style: const TextStyle(fontFamily: appFont, fontSize: 12, color: clayText, fontWeight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(vertical: 8),
        items: [for (final i in items) DropdownMenuItem(value: i, child: Text(i, maxLines: 1, overflow: TextOverflow.ellipsis))],
        onChanged: (v) => v == null ? null : onChanged(v),
      ),
    )),
  );

  Widget convert() {
    final input = double.tryParse(value.text.trim());
    final result = input == null ? null : convertUnits(group, from, to, input);
    final units = unitGroups[group]!.keys.toList();
    final big = const TextStyle(fontSize: 28, fontWeight: FontWeight.w300, letterSpacing: -.8);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 14,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('What are we converting?', style: TextStyle(fontSize: 12, color: clayMuted)),
            dropdown(group, unitGroups.keys.toList(), (v) => setState(() {
              group = v;
              final u = unitGroups[v]!.keys.toList();
              from = u[0];
              to = u[1];
            })),
          ],
        ),
        const SizedBox(height: 22),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('From', style: TextStyle(fontSize: 11, color: clayFaint)),
                  TextField(
                    controller: value,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                    style: big,
                    decoration: const InputDecoration(filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 6)),
                    onChanged: (_) => setState(() {}),
                  ),
                  dropdown(from, units, (v) => setState(() => from = v)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
              child: AnimatedRotation(
                turns: swapTurns,
                duration: Motion.of(Motion.open),
                curve: Motion.spring,
                child: ClayButton(
                  tooltip: 'Swap units',
                  tone: ClayTone.alt,
                  radius: 22,
                  width: 44,
                  height: 44,
                  padding: EdgeInsets.zero,
                  onTap: () => setState(() {
                    final f = from;
                    from = to;
                    to = f;
                    swapTurns += .5;
                  }),
                  child: const Icon(Icons.swap_horiz_rounded, color: clayMint),
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('To', style: TextStyle(fontSize: 11, color: clayFaint)),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: AnimatedSwitcher(
                      duration: Motion.of(Motion.fast),
                      transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, .25), end: Offset.zero).animate(a), child: c)),
                      child: SelectableText(result == null || !result.isFinite ? '—' : number(result), key: ValueKey('$result$to'), style: big.copyWith(color: clayMint), maxLines: 1),
                    ),
                  ),
                  dropdown(to, units, (v) => setState(() => to = v)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        const Text('Offline, fixed unit definitions. Temperature uses absolute scales; volume uses US measures.', style: TextStyle(fontSize: 10, color: clayFaint)),
      ],
    );
  }

  Widget dates() {
    final a = DateTime.utc(start.year, start.month, start.day), b = DateTime.utc(end.year, end.month, end.day);
    final difference = b.difference(a).inDays;
    final shift = int.tryParse(days.text.trim());
    final shifted = shift == null || shift.abs() >= 365000 ? null : a.add(Duration(days: shift));
    Widget pick(String label, DateTime current, ValueChanged<DateTime> set) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, color: clayFaint)),
          const SizedBox(height: 6),
          ClayButton(
            tone: ClayTone.control,
            onTap: () async {
              final v = await showDatePicker(context: context, initialDate: current, firstDate: DateTime(1900), lastDate: DateTime(2200));
              if (v != null) setState(() => set(v));
            },
            child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.event_rounded, size: 16), const SizedBox(width: 8), Text(longDate(current), style: const TextStyle(fontSize: 12))]),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [pick('From', start, (v) => start = v), const SizedBox(width: 18), pick('To', end, (v) => end = v)]),
        const SizedBox(height: 18),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(end: difference.abs().toDouble()),
              duration: Motion.of(Motion.open),
              curve: Motion.easeOut,
              builder: (context, v, _) => Text('${v.round()}', style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w300, color: clayMint)),
            ),
            const SizedBox(width: 12),
            Text('calendar days ${difference < 0 ? 'before' : 'between'}', style: const TextStyle(fontSize: 13, color: clayMuted)),
          ],
        ),
        const Divider(height: 28),
        Row(
          children: [
            const Text('Add or subtract days', style: TextStyle(fontSize: 11, color: clayFaint)),
            const SizedBox(width: 12),
            SizedBox(
              width: 110,
              child: TextField(controller: days, keyboardType: const TextInputType.numberWithOptions(signed: true), onChanged: (_) => setState(() {})),
            ),
            const SizedBox(width: 14),
            const Icon(Icons.arrow_forward_rounded, size: 16, color: clayFaint),
            const SizedBox(width: 14),
            Expanded(
              child: AnimatedSwitcher(
                duration: Motion.of(Motion.fast),
                child: Text(shifted == null ? 'Choose a date and number of days' : longDate(shifted), key: ValueKey(shifted), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const Text('Calendar-day arithmetic, without daylight-saving surprises. The start day is excluded.', style: TextStyle(fontSize: 10, color: clayFaint)),
      ],
    );
  }

  Widget textTool() {
    final words = text.text.trim().isEmpty ? 0 : text.text.trim().split(RegExp(r'\s+')).length;
    final lines = text.text.isEmpty ? 0 : text.text.split('\n').length;
    void apply(String Function(String) change) => setState(() => text.text = change(text.text));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(controller: text, maxLines: 8, minLines: 8, maxLength: 200000, decoration: const InputDecoration(hintText: 'Enter or paste text', counterText: ''), onChanged: (_) => setState(() {})),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: Text('$words words · ${text.text.length} characters · $lines lines', style: const TextStyle(fontSize: 11, color: clayFaint))),
            ClayButton(
              tone: ClayTone.action,
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: text.text));
                if (mounted) notice(context, 'Text copied.');
              },
              child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.copy_rounded, size: 15), SizedBox(width: 6), Text('Copy', style: TextStyle(fontSize: 12))]),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final (label, change) in <(String, String Function(String))>[
              ('UPPERCASE', (t) => t.toUpperCase()),
              ('lowercase', (t) => t.toLowerCase()),
              ('Title Case', (t) => t.toLowerCase().replaceAllMapped(RegExp(r'(^|\s)(\S)'), (m) => '${m[1]}${m[2]!.toUpperCase()}')),
              ('Clean spaces', (t) => t.trim().replaceAll(RegExp(r'[ \t]+'), ' ')),
            ])
              ClayButton(onTap: () => apply(change), child: Text(label, style: const TextStyle(fontSize: 12))),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: Text('Utilities', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, letterSpacing: -.4))),
            ClaySegmented<String>(
              options: const [('convert', 'Convert'), ('dates', 'Dates'), ('text', 'Text')],
              value: tool,
              onChanged: (v) => setState(() => tool = v),
            ),
          ],
        ),
        const SizedBox(height: 20),
        AnimatedSwitcher(
          duration: Motion.of(Motion.base),
          switchInCurve: Motion.easeOut,
          transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, .04), end: Offset.zero).animate(a), child: c)),
          child: Clay(
            key: ValueKey(tool),
            radius: 22,
            padding: const EdgeInsets.all(22),
            child: switch (tool) {
              'dates' => dates(),
              'text' => textTool(),
              _ => convert(),
            },
          ),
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

  Future<void> open(BuildContext context, Map<String, dynamic> row) async {
    final target = '${row['target']}';
    final uri = Uri.tryParse(target);
    try {
      if (row['kind'] == 'website' && uri != null && ['http', 'https'].contains(uri.scheme)) {
        if (Platform.isWindows) {
          await Process.start('explorer.exe', [target], runInShell: false);
        } else {
          await const MethodChannel('islanddesk/platform').invokeMethod<void>('openUrl', {'url': target});
        }
      } else if (Platform.isWindows && (row['kind'] == 'app' || row['kind'] == 'folder')) {
        await Process.start('explorer.exe', [target], runInShell: false);
      } else if (context.mounted) {
        notice(context, 'This shortcut is available on the Windows desktop.');
      }
    } catch (_) {
      if (context.mounted) notice(context, 'Could not open this shortcut. Check its address.');
    }
  }

  void remove(BuildContext context, Map<String, dynamic> row) {
    final previous = store.rows('shortcuts');
    store.setRows('shortcuts', [for (final r in previous) if (r['id'] != row['id']) r]);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Removed ${row['name']}.'), action: SnackBarAction(label: 'Undo', onPressed: () => store.setRows('shortcuts', previous))));
  }

  static const _tints = [ClayTone.selected, ClayTone.action, ClayTone.peach, ClayTone.control];

  @override
  Widget build(BuildContext context) {
    final rows = store.rows('shortcuts');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(child: heading('Your usual places.', 'Website shortcuts, one tap away.')),
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: ClayButton(
                tone: ClayTone.action,
                radius: 16,
                onTap: () => add(context),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.add_rounded), SizedBox(width: 6), Text('Add website')]),
              ),
            ),
          ],
        ),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Appear(
                    child: Clay(
                      radius: 24,
                      padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 28),
                      child: const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.travel_explore_rounded, size: 34, color: clayLilac),
                          SizedBox(height: 10),
                          Text('No shortcuts yet', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                          SizedBox(height: 6),
                          Text('Add the sites you open every day.', style: TextStyle(color: clayFaint, fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.only(bottom: 8, top: 4),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 260, mainAxisExtent: 92, crossAxisSpacing: 14, mainAxisSpacing: 14),
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final row = rows[i];
                    final name = '${row['name']}';
                    final host = Uri.tryParse('${row['target']}')?.host ?? '${row['target']}';
                    final tone = _tints[i % _tints.length];
                    return Appear(
                      key: ValueKey(row['id']),
                      index: i,
                      child: ClayButton(
                        tone: ClayTone.card,
                        radius: 20,
                        tooltip: 'Open $name',
                        padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
                        onTap: () => open(context, row),
                        child: Row(
                          children: [
                            Clay(
                              tone: tone,
                              radius: 14,
                              width: 44,
                              height: 44,
                              child: Center(child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: tone.ink))),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: clayText, fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 3),
                                  Text(host, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: clayFaint, fontSize: 11, fontWeight: FontWeight.w400)),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Remove $name',
                              iconSize: 16,
                              visualDensity: VisualDensity.compact,
                              color: clayFaint,
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () => remove(context, row),
                            ),
                          ],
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
