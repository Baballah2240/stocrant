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

const appVersion = '0.21.0';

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

class _IslandDeskState extends State<IslandDesk> with WidgetsBindingObserver, TickerProviderStateMixin {
  int selected = 0;
  // Pages slide in from the side you moved towards, like the desktop island.
  late final AnimationController pageMotion = AnimationController(vsync: this, duration: Motion.of(Motion.base), value: 1);
  int pageDirection = 1;

  void goTo(int i) {
    if (i == selected) return;
    setState(() {
      pageDirection = i > selected ? 1 : -1;
      selected = i;
    });
    pageMotion.duration = Motion.of(Motion.base);
    pageMotion.forward(from: 0);
  }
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
  final labels = ['Notes', 'Tasks', 'Calculator', 'Focus', 'Tools', 'Shortcuts', 'Translate', 'Settings'];
  final icons = [
    Icons.description_outlined,
    Icons.check_box_outlined,
    Icons.calculate_outlined,
    Icons.timer_outlined,
    Icons.handyman_outlined,
    Icons.open_in_new_rounded,
    Icons.translate_rounded,
    Icons.tune_rounded,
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
      final sticky = note['sticky'] as Map;
      final signature = '${note['title']}\u0000${note['body']}\u0000${sticky['color']}\u0000${sticky['onTop']}';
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
        final parts = [...(openStickies[id] ?? '').split('\u0000'), '', '', '', ''].take(4).toList();
        parts[1] = text;
        openStickies[id] = parts.join('\u0000'); // already on screen; don't send it back
        updateNote(id, (n) => {...n, 'body': text.length > 200000 ? text.substring(0, 200000) : text, 'updatedAt': DateTime.now().millisecondsSinceEpoch}, soon: true);
      case 'sticky-bounds':
        int n(String k, int min, int max) => ((event.data[k] as num?) ?? min).round().clamp(min, max);
        updateNote(id, (note) => {
          ...note,
          'sticky': {
            ...?(note['sticky'] as Map?)?.cast<String, dynamic>(),
            'x': n('x', -20000, 20000), 'y': n('y', -20000, 20000), 'width': n('width', 160, 2000), 'height': n('height', 120, 2000),
          },
        });
      case 'sticky-style':
        // Colour or pin changed on the note itself; it already shows it, so just remember it.
        const colors = ['lilac', 'mint', 'peach', 'sky', 'lemon'];
        final color = colors.contains(event.data['color']) ? '${event.data['color']}' : 'lilac';
        final onTop = event.data['onTop'] != false;
        updateNote(id, (note) => note['sticky'] is! Map ? note : {...note, 'sticky': {...(note['sticky'] as Map).cast<String, dynamic>(), 'color': color, 'onTop': onTop}});
        final parts = [...(openStickies[id] ?? '').split('\u0000'), '', '', '', ''].take(4).toList();
        parts[2] = color;
        parts[3] = '$onTop';
        openStickies[id] = parts.join('\u0000');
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

  bool holding = false, pointerInside = false;

  void hover(bool inside) {
    pointerInside = inside;
    hoverTimer?.cancel();
    if (!inside && holding) return;  // dragging a slider in the card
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
    pageMotion.dispose();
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
    Motion.reduced = settings['reducedMotion'] == true || (MediaQueryData.fromView(View.of(context)).disableAnimations);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Island Desk',
      theme: clayTheme,
      scaffoldMessengerKey: messenger,
      // The pill and hover card are liquid glass over the desktop; everything else is clay.
      builder: (context, child) => glass ? child! : DecoratedBox(decoration: const BoxDecoration(gradient: shellGradient), child: child),
      home: Builder(
        // Pill, preview, capture and workspace fade and settle into each other.
        builder: (context) => wrapGlass(AnimatedSwitcher(
          duration: Motion.of(Motion.base),
          switchInCurve: Motion.easeOut,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(scale: Tween(begin: .97, end: 1.0).animate(animation), alignment: Alignment.topCenter, child: child),
          ),
          child: KeyedSubtree(key: ValueKey(mode), child: switch (mode) {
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
            onHold: (v) {
              holding = v;
              if (!v && !pointerInside) hover(false);
            },
            onOpen: () => setMode(IslandMode.expanded),
            onOpenTab: (tab) {
              goTo(labels.indexOf(tab).clamp(0, labels.length - 1));
              unawaited(setMode(IslandMode.expanded));
            },
            onFocusToggle: focusToggle,
            onFocusSkip: () {
              timerAction(store.data['timer'] as Map<String, dynamic>, settings, 'skip', DateTime.now().millisecondsSinceEpoch);
              store.changed();
            },
          ),
          IslandMode.capture => QuickCapture(
            key: ValueKey(captureKind),
            kind: captureKind,
            onSave: saveCapture,
            onCancel: () => setMode(IslandMode.compact),
          ),
          IslandMode.expanded => workspace(context),
        }.let(fixedSize)),
        )),
      ),
    );
  }

  bool get glass => desktop && (mode == IslandMode.compact || mode == IslandMode.preview);

  /// The glass stays put while the window morphs between pill and card; only the content fades.
  Widget wrapGlass(Widget child) => glass ? LiquidGlass(radius: 28, child: child) : child;

  /// While the window grows or shrinks, lay the content out at its final size and clip it,
  /// so nothing squashes mid-animation.
  Widget fixedSize(Widget child) {
    if (!glass) return child;
    final compact = mode == IslandMode.compact;
    return ClipRect(
      child: OverflowBox(
        alignment: compact ? Alignment.center : Alignment.topCenter,
        minWidth: compact ? 300 : 420,
        maxWidth: compact ? 300 : 420,
        minHeight: compact ? 38 : 410,
        maxHeight: compact ? 38 : 410,
        child: child,
      ),
    );
  }

  Widget workspace(BuildContext context) {
    final pages = [
      NotesPage(store: store),
      TasksPage(store: store),
      CalculatorPage(store: store),
      FocusPage(store: store),
      const ToolsPage(),
      ShortcutsPage(store: store),
      const TranslationPage(),
      SettingsPage(
        store: store,
        applyShortcut: applyShortcut,
        onPlacementChanged: () => unawaited(place()),
        onWeatherChanged: refreshWeather,
      ),
    ];
    final now = DateTime.now();
    final open = store.rows('tasks').where((t) => t['done'] != true).length;
    final translating = labels[selected] == 'Translate';
    final narrow = MediaQuery.sizeOf(context).width < 560;
    return CallbackShortcuts(
      bindings: {
        // Esc folds the island; Ctrl+1-8 switches sections, in the same order as the desktop app.
        if (desktop) const SingleActivator(LogicalKeyboardKey.escape): () => setMode(IslandMode.compact),
        for (var i = 0; i < pages.length; i++)
          SingleActivator(LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i), control: true): () => goTo(i),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: SafeArea(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: narrow ? 14 : 26),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Top bar: brand, battery, clock, settings, fold.
                  Container(
                    height: 60,
                    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0x40a597bf)))),
                    child: Row(
                      children: [
                        const BrandMark(),
                        const SizedBox(width: 9),
                        const Text.rich(TextSpan(children: [
                          TextSpan(text: 'island', style: TextStyle(fontWeight: FontWeight.w600)),
                          TextSpan(text: 'desk', style: TextStyle(color: Color(0xffb3a5c6))),
                        ]), style: TextStyle(fontSize: 17, letterSpacing: -.7)),
                        if (!narrow) const SizedBox(width: 10),
                        if (!narrow) Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(border: Border.all(color: const Color(0x40a597bf)), borderRadius: BorderRadius.circular(4)),
                          child: const Text('V$appVersion', style: TextStyle(fontSize: 8, letterSpacing: 1, color: Color(0xffb3a5c6))),
                        ),
                        const Spacer(),
                        if (battery != null) ...[
                          Icon(battery!.charging ? Icons.battery_charging_full_rounded : Icons.battery_std_rounded, size: 16, color: battery!.level <= 15 && !battery!.charging ? const Color(0xffffb183) : deskSoft),
                          const SizedBox(width: 3),
                          Text('${battery!.level}%', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                          const SizedBox(width: 14),
                        ],
                        if (!narrow) Text(timeLabel(now), style: const TextStyle(fontSize: 11, color: deskSoft, fontFeatures: [FontFeature.tabularFigures()])),
                        const SizedBox(width: 10),
                        IconButton(
                          tooltip: 'Settings',
                          isSelected: selected == pages.length - 1,
                          onPressed: () => goTo(pages.length - 1),
                          icon: const Icon(Icons.tune_rounded, size: 18),
                        ),
                        if (desktop)
                          IconButton(
                            tooltip: 'Fold away · Esc',
                            onPressed: () => setMode(IslandMode.compact),
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                      ],
                    ),
                  ),
                  // Date and section title.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 20, 0, 18),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(dateLabel(now), style: const TextStyle(fontSize: 10, color: Color(0xffb3a5c6), letterSpacing: .5)),
                              const SizedBox(height: 6),
                              Text(labels[selected], style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600, letterSpacing: -1.1, height: 1.2)),
                            ],
                          ),
                        ),
                        Container(width: 4, height: 4, decoration: const BoxDecoration(color: clayMint, shape: BoxShape.circle)),
                        const SizedBox(width: 6),
                        Text(translating ? 'Internet required' : 'Local workspace', style: const TextStyle(fontSize: 10, color: Color(0xffb3a5c6))),
                      ],
                    ),
                  ),
                  // Tabs: a recessed clay tray; the lilac selection glides to the chosen tab.
                  Clay(
                    tone: ClayTone.well,
                    radius: 18,
                    padding: const EdgeInsets.all(5),
                    child: LayoutBuilder(
                      builder: (context, size) {
                        final fill = size.maxWidth >= 860;
                        Widget tab(int i) {
                          final on = selected == i;
                          final color = on ? clayInk : clayFaint;
                          return MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => goTo(i),
                              child: Tooltip(
                                message: '${labels[i]} · Ctrl+${i + 1}',
                                waitDuration: const Duration(milliseconds: 600),
                                child: AnimatedContainer(
                                  duration: Motion.of(Motion.base),
                                  curve: Motion.spring,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  // In the scrolling (narrow) bar each tab fills itself; in the wide bar the glider does.
                                  decoration: fill || !on ? null : BoxDecoration(borderRadius: BorderRadius.circular(13), gradient: LinearGradient(colors: ClayTone.selected.colors), boxShadow: clayShadow()),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      AnimatedScale(scale: on ? 1.12 : 1, duration: Motion.of(Motion.base), curve: Motion.spring, child: Icon(icons[i], size: 16, color: color)),
                                      const SizedBox(width: 7),
                                      AnimatedDefaultTextStyle(
                                        duration: Motion.of(Motion.fast),
                                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color, fontFamily: 'Segoe UI Variable Display'),
                                        child: Text(labels[i]),
                                      ),
                                      if (labels[i] == 'Tasks' && open > 0) ...[
                                        const SizedBox(width: 6),
                                        AnimatedSwitcher(
                                          duration: Motion.of(Motion.fast),
                                          transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                                          child: Container(
                                            key: ValueKey(open),
                                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                            constraints: const BoxConstraints(minWidth: 16),
                                            decoration: BoxDecoration(color: on ? clayInk.withValues(alpha: .18) : const Color(0xff534468), borderRadius: BorderRadius.circular(6)),
                                            child: Text('$open', textAlign: TextAlign.center, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: on ? clayInk : clayText)),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        }

                        if (!fill) {
                          return SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [for (var i = 0; i < labels.length; i++) tab(i)]));
                        }
                        final width = size.maxWidth / labels.length;
                        return SizedBox(
                          height: 40,
                          child: Stack(
                            children: [
                              AnimatedPositioned(
                                duration: Motion.of(Motion.open),
                                curve: Motion.spring,
                                left: selected * width,
                                width: width,
                                top: 0,
                                bottom: 0,
                                child: const Clay(tone: ClayTone.selected, radius: 13),
                              ),
                              Row(children: [for (var i = 0; i < labels.length; i++) Expanded(child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: tab(i))))]),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  if (store.saveError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: MaterialBanner(
                        backgroundColor: const Color(0xff534468),
                        content: Text(store.saveError!, style: const TextStyle(color: Color(0xffefb2b2))),
                        actions: [TextButton(onPressed: store.changed, child: const Text('Retry save'))],
                      ),
                    ),
                  const SizedBox(height: 20),
                  Expanded(
                    child: AnimatedBuilder(
                      animation: pageMotion,
                      builder: (context, child) {
                        final t = Motion.easeOut.transform(pageMotion.value);
                        return Opacity(opacity: .25 + .75 * t, child: Transform.translate(offset: Offset(pageDirection * 22 * (1 - t), 0), child: child));
                      },
                      child: IndexedStack(index: selected, children: pages),
                    ),
                  ),
                  // Footer.
                  Container(
                    height: 40,
                    decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0x40a597bf)))),
                    child: Row(
                      children: [
                        Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(color: store.saveError != null ? const Color(0xffd5b47f) : const Color(0xff66816b), shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 6),
                        Flexible(child: Text(
                          overflow: TextOverflow.ellipsis,
                          translating ? 'Translation drafts are not saved' : store.saveError != null ? 'Not saved yet' : 'Saved on this device',
                          style: const TextStyle(fontSize: 10, color: Color(0xffb3a5c6)),
                        )),
                        const Spacer(),
                        if (!narrow) const Text('Less switching. More doing.', style: TextStyle(fontSize: 10, color: Color(0xffb3a5c6))),
                        if (desktop) ...[
                          const SizedBox(width: 9),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(border: Border.all(color: const Color(0x40a597bf)), borderRadius: BorderRadius.circular(4)),
                            child: const Text('esc', style: TextStyle(fontSize: 9, color: Color(0xffd3c5e1))),
                          ),
                          const SizedBox(width: 5),
                          const Text('to fold away', style: TextStyle(fontSize: 10, color: Color(0xffb3a5c6))),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The two slanted bars from the desktop island's logo.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 23,
    height: 22,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Transform.rotate(angle: .38, child: Container(width: 7, height: 20, decoration: BoxDecoration(color: clayMint, borderRadius: BorderRadius.circular(6)))),
        const SizedBox(width: 3),
        Transform.rotate(angle: .38, child: Container(width: 7, height: 13, decoration: BoxDecoration(color: clayMint.withValues(alpha: .6), borderRadius: BorderRadius.circular(6)))),
      ],
    ),
  );
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
