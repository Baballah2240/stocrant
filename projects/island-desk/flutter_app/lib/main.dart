import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'clay_theme.dart';
import 'desktop.dart';
import 'island.dart';
import 'task_logic.dart';
import 'windows_system.dart';
import 'workspace_store.dart';
import 'workspace.dart';

const appVersion = '0.13.0';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows) Desktop.listen();
  await start();
}

Future<void> start() async {
  try {
    final store = await WorkspaceStore.load();
    runApp(IslandDesk(store: store, system: Platform.isWindows ? WindowsSystem() : null));
  } catch (error) {
    // Show the problem in a normal-sized window, with a retry for a lock held by the other app.
    await Desktop.place(IslandMode.expanded, topmost: false);
    runApp(
      MaterialApp(
        theme: clayTheme,
        home: Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(
                    error is WorkspaceLocked
                        ? '$error'
                        : 'Island Desk could not open its workspace. Your existing files have not been changed.\n\n$error',
                  ),
                  const SizedBox(height: 16),
                  Wrap(spacing: 12, children: [
                    FilledButton(onPressed: start, child: const Text('Try again')),
                    if (Platform.isWindows) OutlinedButton(onPressed: Desktop.quit, child: const Text('Quit')),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class IslandDesk extends StatefulWidget {
  final WorkspaceStore store;
  final WindowsSystem? system;
  final bool? desktop;
  const IslandDesk({super.key, required this.store, this.system, this.desktop});
  @override
  State<IslandDesk> createState() => _IslandDeskState();
}

class _IslandDeskState extends State<IslandDesk> with WidgetsBindingObserver {
  int selected = 0;
  IslandMode mode = IslandMode.expanded;
  String captureKind = 'auto';
  Timer? clock, hoverTimer, weatherTimer, batteryTimer;
  StreamSubscription<DesktopEvent>? events;
  StreamSubscription<MediaState>? mediaChanges;
  Weather? weather;
  Battery? battery;
  bool? lastFocusRunning;
  final openStickies = <String, String>{}; // note id -> what was last sent
  Timer? stickySave;
  final messenger = GlobalKey<ScaffoldMessengerState>();
  final labels = ['Translate', 'Notes', 'Tasks', 'Calculator', 'Focus', 'Tools', 'Shortcuts', 'Settings'];
  final icons = [
    Icons.translate_rounded,
    Icons.edit_note_rounded,
    Icons.checklist_rounded,
    Icons.calculate_outlined,
    Icons.timer_outlined,
    Icons.tune_rounded,
    Icons.open_in_new_rounded,
    Icons.settings_outlined,
  ];
  bool get desktop => widget.desktop ?? Platform.isWindows;
  WorkspaceStore get store => widget.store;
  Map<String, dynamic> get settings => store.settings;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    store.addListener(changed);
    clock = Timer.periodic(const Duration(seconds: 1), (_) => tick());
    if (desktop && widget.system != null) {
      final system = widget.system!;
      mode = IslandMode.compact;
      unawaited(place());
      events = Desktop.events.stream.listen(onDesktopEvent);
      system.startMedia();
      mediaChanges = system.mediaChanges.stream.listen((_) => changed());
      unawaited(registerShortcuts());
      syncStickies();
      refreshWeather();
      weatherTimer = Timer.periodic(const Duration(minutes: 5), (_) => refreshWeather());
      refreshBattery();
      batteryTimer = Timer.periodic(const Duration(seconds: 60), (_) => refreshBattery());
      if (settings['launchAtStartup'] == true) unawaited(Desktop.startup(true).catchError((_) {}));
    }
  }

  void changed() {
    if (mounted) setState(() {});
    if (desktop) syncStickies();
  }

  /// Notes with a `sticky` position live on the desktop as their own windows.
  void syncStickies() {
    final notes = {for (final n in store.rows('notes')) '${n['id']}': n};
    for (final id in openStickies.keys.toList()) {
      if (notes[id]?['sticky'] is! Map) {
        openStickies.remove(id);
        unawaited(Desktop.stickyClose(id));
      }
    }
    for (final note in notes.values) {
      if (note['sticky'] is! Map) continue;
      final signature = '${note['title']}\u0000${note['body']}';
      if (openStickies[note['id']] == signature) continue;
      openStickies['${note['id']}'] = signature;
      unawaited(Desktop.stickyOpen(note));
    }
  }

  void updateNote(String id, Map<String, dynamic> Function(Map<String, dynamic>) change, {bool soon = false}) {
    final notes = store.rows('notes');
    final i = notes.indexWhere((n) => n['id'] == id);
    if (i < 0) return;
    notes[i] = change(notes[i]);
    store.data['notes'] = notes;
    if (!soon) {
      store.changed();
      return;
    }
    // Typing in a sticky: save shortly after the last key, not on every key.
    stickySave?.cancel();
    stickySave = Timer(const Duration(milliseconds: 400), store.changed);
  }

  void onSticky(DesktopEvent event) {
    final id = '${event.data['note']}';
    switch (event.type) {
      case 'sticky-text':
        final text = '${event.data['text'] ?? ''}';
        final title = openStickies[id]?.split('\u0000').first ?? '';
        openStickies[id] = '$title\u0000$text'; // already on screen; don't send it back
        updateNote(id, (n) => {...n, 'body': text.length > 200000 ? text.substring(0, 200000) : text, 'updatedAt': DateTime.now().millisecondsSinceEpoch}, soon: true);
      case 'sticky-bounds':
        int n(String k, int min, int max) => ((event.data[k] as num?) ?? min).round().clamp(min, max);
        updateNote(id, (note) => {
          ...note,
          'sticky': {'x': n('x', -20000, 20000), 'y': n('y', -20000, 20000), 'width': n('width', 160, 2000), 'height': n('height', 120, 2000)},
        });
      case 'sticky-close':
        updateNote(id, (note) => {...note, 'sticky': null});
    }
  }

  void say(String text) => messenger.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  /// Every second: finish focus phases and deliver due reminders, even while folded away.
  void tick() {
    if (!mounted) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final timer = store.data['timer'] as Map<String, dynamic>;
    final finished = advanceTimer(timer, settings, now);
    var dirty = finished != null;
    if (finished != null) {
      final title = finished == 'work' ? 'Focus session done' : 'Break over';
      final text = finished == 'work' ? 'Take a breather.' : 'Ready when you are.';
      alert(title, text);
      if (settings['sound'] == true) SystemSound.play(SystemSoundType.alert);
    }
    final tasks = store.rows('tasks');
    var tasksChanged = false;
    for (final task in tasks) {
      final at = reminderOccurrence(task, now);
      if (at == null) continue;
      tasksChanged = true;
      if ((task['reminderDays'] as List?)?.isNotEmpty ?? false) {
        task['reminderLastAt'] = at;
      } else {
        task['notified'] = true;
      }
      // Skip reminders that were missed by more than a day while the app was closed.
      if (now - at < 86400000) alert('Reminder', '${task['text']}');
    }
    if (tasksChanged) {
      store.data['tasks'] = tasks;
      dirty = true;
    }
    if (dirty) store.changed();
    final running = timer['running'] == true;
    if (desktop && running != lastFocusRunning) {
      lastFocusRunning = running;
      unawaited(Desktop.focusState(running));
    }
    setState(() {});
  }

  void alert(String title, String text) {
    if (settings['notifications'] != false && desktop) unawaited(Desktop.notify(title, text));
    say('$title. $text');
  }

  Future<void> place() => Desktop.place(
    mode,
    topmost: settings['alwaysOnTop'] != false,
    offsetY: ((settings['offsetY'] as num?) ?? 5).toInt(),
  );

  Future<void> setMode(IslandMode next) async {
    hoverTimer?.cancel();
    if (!desktop || next == mode) return;
    setState(() => mode = next);
    await place();
  }

  Future<void> registerShortcuts() async {
    final problem = await applyShortcut('${settings['globalShortcut']}', save: false);
    if (problem != null) say('$problem Use the tray icon to open Island Desk.');
    await Desktop.hotkey(Hotkey.capture, 'Ctrl+Alt+Space');
    await Desktop.hotkey(Hotkey.note, 'Ctrl+Alt+N');
    await Desktop.hotkey(Hotkey.task, 'Ctrl+Alt+T');
  }

  /// Returns a problem to show, or null when Windows accepted the shortcut.
  Future<String?> applyShortcut(String accelerator, {bool save = true}) async {
    if (parseAccelerator(accelerator) == null) {
      return 'Use a combination like Ctrl+Shift+Space: at least one of Ctrl, Alt, Shift or Win, plus a letter, number, F-key or Space.';
    }
    if (!await Desktop.hotkey(Hotkey.toggle, accelerator)) {
      if (save) await Desktop.hotkey(Hotkey.toggle, '${settings['globalShortcut']}');
      return '$accelerator is already used by another app. Pick another combination.';
    }
    if (save) store.setSetting('globalShortcut', accelerator);
    return null;
  }

  void refreshWeather() => widget.system?.weather('${settings['weatherCity'] ?? ''}').then((w) {
    if (w != null && mounted) setState(() => weather = w); // offline: keep the last reading
  });
  void refreshBattery() => widget.system?.battery().then((b) {
    if (mounted) setState(() => battery = b);
  });

  void focusToggle() {
    timerAction(store.data['timer'] as Map<String, dynamic>, settings, 'toggle', DateTime.now().millisecondsSinceEpoch);
    store.changed();
  }

  void openCapture(String kind) {
    captureKind = kind;
    unawaited(setMode(IslandMode.capture));
  }

  void saveCapture(String input) {
    final parsed = parseCapture(input, captureKind);
    if (parsed.text.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (parsed.kind == 'note') {
      store.setRows('notes', [
        {'id': store.newId(), 'title': parsed.text.length > 300 ? parsed.text.substring(0, 300) : parsed.text, 'body': '', 'pinned': false, 'checklist': false, 'updatedAt': now},
        ...store.rows('notes'),
      ]);
    } else {
      store.setRows('tasks', [
        {'id': store.newId(), 'text': parsed.text, 'priority': 'medium', 'due': parsed.due, 'reminderAt': '', 'notified': false, 'done': false, 'createdAt': now},
        ...store.rows('tasks'),
      ]);
    }
    unawaited(setMode(IslandMode.compact));
    unawaited(Desktop.notify(parsed.kind == 'note' ? 'Note added' : 'Task added', parsed.text));
  }

  Future<void> quit() async {
    stickySave?.cancel();
    widget.system?.dispose();
    await store.close();
    await Desktop.quit();
  }

  void onDesktopEvent(DesktopEvent event) {
    if (event.type.startsWith('sticky-')) return onSticky(event);
    switch (event.type) {
      case 'hotkey':
        switch (event.id) {
          case Hotkey.toggle:
            unawaited(setMode(mode == IslandMode.expanded ? IslandMode.compact : IslandMode.expanded));
          case Hotkey.capture:
            openCapture('auto');
          case Hotkey.note:
            openCapture('note');
          case Hotkey.task:
            openCapture('task');
        }
      case 'tray':
        switch (event.id) {
          case TrayCommand.open:
            unawaited(setMode(mode == IslandMode.expanded ? IslandMode.compact : IslandMode.expanded));
          case TrayCommand.capture:
            openCapture('auto');
          case TrayCommand.focus:
            focusToggle();
          case TrayCommand.top:
            store.setSetting('alwaysOnTop', settings['alwaysOnTop'] == false);
            unawaited(place());
          case TrayCommand.quit:
            unawaited(quit());
        }
      case 'blur' || 'close':
        // Clicking another app, or Alt+F4, folds the island back into its pill.
        if (mode != IslandMode.compact) unawaited(setMode(IslandMode.compact));
      case 'display':
        unawaited(place());
    }
  }

  void hover(bool inside) {
    hoverTimer?.cancel();
    if (inside && mode == IslandMode.compact) {
      hoverTimer = Timer(const Duration(milliseconds: 250), () => setMode(IslandMode.preview));
    } else if (!inside && mode == IslandMode.preview) {
      hoverTimer = Timer(const Duration(milliseconds: 450), () => setMode(IslandMode.compact));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(store.flush());
  }

  @override
  void dispose() {
    clock?.cancel();
    hoverTimer?.cancel();
    weatherTimer?.cancel();
    batteryTimer?.cancel();
    events?.cancel();
    mediaChanges?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    store.removeListener(changed);
    super.dispose();
  }

  String get focusLabel {
    final timer = store.data['timer'] as Map<String, dynamic>;
    if (timer['running'] != true) return '';
    return '${clockText(timerRemaining(timer, DateTime.now().millisecondsSinceEpoch))} · ${timer['phase'] == 'work' ? 'focus' : 'break'}';
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Island Desk',
      theme: clayTheme,
      scaffoldMessengerKey: messenger,
      builder: (context, child) => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xff544271), clayBase, Color(0xff3b5852)],
          ),
        ),
        child: child,
      ),
      home: Builder(
        builder: (context) => switch (mode) {
          IslandMode.compact => CompactIsland(
            now: now,
            weather: weather,
            battery: battery,
            media: widget.system?.media ?? const MediaState(),
            focus: focusLabel,
            onOpen: () => setMode(IslandMode.expanded),
            onHover: hover,
          ),
          IslandMode.preview => PreviewIsland(
            now: now,
            store: store,
            system: widget.system!,
            weather: weather,
            battery: battery,
            onHover: hover,
            onOpen: () => setMode(IslandMode.expanded),
            onFocusToggle: focusToggle,
          ),
          IslandMode.capture => QuickCapture(
            key: ValueKey(captureKind),
            kind: captureKind,
            onSave: saveCapture,
            onCancel: () => setMode(IslandMode.compact),
          ),
          IslandMode.expanded => workspace(context),
        },
      ),
    );
  }

  Widget workspace(BuildContext context) {
    final pages = [
      const TranslationPage(),
      NotesPage(store: store),
      TasksPage(store: store),
      CalculatorPage(store: store),
      FocusPage(store: store),
      const ToolsPage(),
      ShortcutsPage(store: store),
      SettingsPage(
        store: store,
        applyShortcut: applyShortcut,
        onPlacementChanged: () => unawaited(place()),
        onWeatherChanged: refreshWeather,
      ),
    ];
    return CallbackShortcuts(
      bindings: {
        // Esc folds the island; Ctrl+1-8 switches sections.
        if (desktop) const SingleActivator(LogicalKeyboardKey.escape): () => setMode(IslandMode.compact),
        for (var i = 0; i < pages.length; i++)
          SingleActivator(LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i), control: true): () => setState(() => selected = i),
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 760;
            return Scaffold(
              appBar: AppBar(
                title: const Text('Island Desk', style: TextStyle(fontWeight: FontWeight.w600)),
                actions: [
                  if (desktop)
                    IconButton(
                      tooltip: 'Fold island (Esc)',
                      onPressed: () => setMode(IslandMode.compact),
                      icon: const Icon(Icons.unfold_less_rounded),
                    ),
                  IconButton(
                    tooltip: 'About this version',
                    icon: const Icon(Icons.info_outline_rounded),
                    onPressed: () => showAboutDialog(
                      context: context,
                      applicationName: 'Island Desk',
                      applicationVersion: appVersion,
                      children: const [
                        Text('Notes, tasks and focus stay on this device. Translation is the only online tool; weather uses Open-Meteo.'),
                      ],
                    ),
                  ),
                ],
              ),
              drawer: wide
                  ? null
                  : NavigationDrawer(
                      selectedIndex: selected,
                      onDestinationSelected: (i) {
                        setState(() => selected = i);
                        Navigator.pop(context);
                      },
                      children: [
                        const Padding(padding: EdgeInsets.all(24), child: Text('Workspace')),
                        for (var i = 0; i < labels.length; i++)
                          NavigationDrawerDestination(icon: Icon(icons[i]), label: Text(labels[i])),
                      ],
                    ),
              body: SafeArea(
                child: Column(
                  children: [
                    if (store.saveError != null)
                      MaterialBanner(
                        content: Text(store.saveError!),
                        actions: [TextButton(onPressed: store.changed, child: const Text('Retry save'))],
                      ),
                    Expanded(
                      child: Row(
                        children: [
                          if (wide)
                            NavigationRail(
                              selectedIndex: selected,
                              onDestinationSelected: (i) => setState(() => selected = i),
                              labelType: NavigationRailLabelType.all,
                              destinations: [
                                for (var i = 0; i < labels.length; i++)
                                  NavigationRailDestination(icon: Icon(icons[i]), label: Text(labels[i])),
                              ],
                            ),
                          Expanded(
                            child: Padding(
                              padding: EdgeInsets.all(wide ? 24 : 16),
                              child: IndexedStack(index: selected, children: pages),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
