import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import 'clay_theme.dart';
import 'desktop.dart';
import 'task_logic.dart';
import 'windows_system.dart';
import 'workspace_store.dart';

String timeLabel(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
}

String dateLabel(DateTime t) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${days[t.weekday - 1]}, ${months[t.month - 1]} ${t.day}';
}

/// Small moving bars shown while music plays.
class MusicBars extends StatefulWidget {
  final bool playing;
  const MusicBars({super.key, required this.playing});
  @override
  State<MusicBars> createState() => _MusicBarsState();
}

class _MusicBarsState extends State<MusicBars> with SingleTickerProviderStateMixin {
  late final AnimationController motion = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  @override
  void initState() {
    super.initState();
    if (widget.playing) motion.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(MusicBars old) {
    super.didUpdateWidget(old);
    if (widget.playing && !motion.isAnimating) motion.repeat(reverse: true);
    if (!widget.playing) motion.stop();
  }

  @override
  void dispose() {
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: motion,
    builder: (context, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final phase in [0.0, 0.45, 0.8, 0.25])
          Container(
            width: 3,
            height: 4 + 12 * ((motion.value + phase) % 1.0),
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(color: clayMint, borderRadius: BorderRadius.circular(2)),
          ),
      ],
    ),
  );
}

/// The pill at the top of the screen.
class CompactIsland extends StatelessWidget {
  final DateTime now;
  final Weather? weather;
  final Battery? battery;
  final MediaState media;
  final String focus;
  final VoidCallback onOpen;
  final ValueChanged<bool> onHover;
  const CompactIsland({
    super.key,
    required this.now,
    required this.weather,
    required this.battery,
    required this.media,
    required this.focus,
    required this.onOpen,
    required this.onHover,
  });

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => onHover(true),
    onExit: (_) => onHover(false),
    child: Material(
      color: const Color(0xff17151f),
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            children: [
              Text(timeLabel(now), style: const TextStyle(fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()])),
              if (weather != null) ...[
                const SizedBox(width: 10),
                Text('${weather!.icon} ${weather!.temp}°', style: const TextStyle(color: clayMuted)),
              ],
              const SizedBox(width: 12),
              Expanded(
                child: focus.isNotEmpty
                    ? Text(focus, textAlign: TextAlign.center, style: const TextStyle(color: clayMint, fontFeatures: [FontFeature.tabularFigures()]))
                    : media.active
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          MusicBars(playing: media.playing),
                          const SizedBox(width: 8),
                          Flexible(child: Text(media.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: clayMuted))),
                        ],
                      )
                    : const SizedBox.shrink(),
              ),
              if (battery != null)
                Text(
                  '${battery!.charging ? '⚡' : ''}${battery!.level}%',
                  style: TextStyle(color: battery!.level <= 15 && !battery!.charging ? Colors.red.shade300 : clayMuted),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The hover card: today, music, hardware and quick controls.
class PreviewIsland extends StatefulWidget {
  final DateTime now;
  final WorkspaceStore store;
  final WindowsSystem system;
  final Weather? weather;
  final Battery? battery;
  final ValueChanged<bool> onHover;
  final VoidCallback onOpen;
  final VoidCallback onFocusToggle;
  const PreviewIsland({
    super.key,
    required this.now,
    required this.store,
    required this.system,
    required this.weather,
    required this.battery,
    required this.onHover,
    required this.onOpen,
    required this.onFocusToggle,
  });
  @override
  State<PreviewIsland> createState() => _PreviewIslandState();
}

class _PreviewIslandState extends State<PreviewIsland> {
  String page = 'today';
  Stats? stats;
  int? brightness, volume;
  bool? night;
  String error = '';

  @override
  void initState() {
    super.initState();
    if (widget.system.media.active) page = 'music';
  }

  @override
  void dispose() {
    widget.system.watchStats(false, (_) {});
    super.dispose();
  }

  void open(String next) {
    setState(() {
      page = next;
      error = '';
    });
    widget.system.watchStats(next == 'hardware', (s) {
      if (mounted) setState(() => stats = s);
    });
    if (next == 'controls') {
      widget.system.brightness().then((v) => mounted ? setState(() => brightness = v) : null);
      widget.system.nightLight().then((v) => mounted ? setState(() => night = v) : null);
      widget.system.volume().then((v) => mounted ? setState(() => volume = v) : null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = widget.system.media;
    final pages = ['today', if (media.active) 'music', 'hardware', 'controls'];
    if (!pages.contains(page)) page = 'today';
    return MouseRegion(
      onEnter: (_) => widget.onHover(true),
      onExit: (_) => widget.onHover(false),
      child: Material(
        color: const Color(0xff17151f),
        child: Listener(
          // The mouse wheel switches pages, like the desktop island.
          onPointerSignal: (event) {
            if (event is PointerScrollEvent) {
              final i = pages.indexOf(page) + (event.scrollDelta.dy > 0 ? 1 : -1);
              if (i >= 0 && i < pages.length) open(pages[i]);
            }
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(timeLabel(widget.now), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
                    const SizedBox(width: 10),
                    Text(dateLabel(widget.now), style: const TextStyle(color: clayMuted)),
                    const Spacer(),
                    if (widget.weather != null) Text('${widget.weather!.icon} ${widget.weather!.temp}° ${widget.weather!.city}', style: const TextStyle(color: clayMuted)),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(child: switch (page) {
                  'music' => music(media),
                  'hardware' => hardware(),
                  'controls' => controls(),
                  _ => today(),
                }),
                if (error.isNotEmpty) Text(error, style: TextStyle(color: Colors.red.shade300, fontSize: 12)),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final p in pages)
                      Tooltip(
                        message: p[0].toUpperCase() + p.substring(1),
                        child: InkWell(
                          onTap: () => open(p),
                          child: Container(
                            width: page == p ? 18 : 8,
                            height: 8,
                            margin: const EdgeInsets.all(4),
                            decoration: BoxDecoration(color: page == p ? clayMint : clayMuted.withValues(alpha: .4), borderRadius: BorderRadius.circular(4)),
                          ),
                        ),
                      ),
                    const Spacer(),
                    TextButton(onPressed: widget.onOpen, child: const Text('Open workspace')),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget today() {
    final store = widget.store, today = localDate(widget.now);
    final pending = visibleTasks(store.rows('tasks'), 'all', today).take(3).toList();
    final timer = store.data['timer'] as Map<String, dynamic>;
    final running = timer['running'] == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (pending.isEmpty) const Text('Nothing pending. A clear day.', style: TextStyle(color: clayMuted)),
        for (final t in pending)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Icon(Icons.circle, size: 8, color: t['priority'] == 'high' ? Colors.red.shade300 : clayMint),
                const SizedBox(width: 8),
                Expanded(child: Text('${t['text']}', maxLines: 1, overflow: TextOverflow.ellipsis)),
                if ('${t['due']}'.isNotEmpty)
                  Text('${t['due']}' == today ? 'Today' : '${t['due']}'.substring(5),
                      style: TextStyle(color: '${t['due']}'.compareTo(today) < 0 ? Colors.red.shade300 : clayMuted, fontSize: 12)),
              ],
            ),
          ),
        const Spacer(),
        Row(
          children: [
            Text('${timer['phase'] == 'work' ? 'Focus' : 'Break'} ${clockText(timerRemaining(timer, widget.now.millisecondsSinceEpoch))}',
                style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
            const SizedBox(width: 8),
            IconButton(
              tooltip: running ? 'Pause focus' : 'Start focus',
              onPressed: widget.onFocusToggle,
              icon: Icon(running ? Icons.pause_rounded : Icons.play_arrow_rounded),
            ),
          ],
        ),
      ],
    );
  }

  Widget music(MediaState media) {
    final now = widget.now.millisecondsSinceEpoch;
    final position = media.position(now);
    String mmss(int ms) => '${ms ~/ 60000}:${(ms ~/ 1000 % 60).toString().padLeft(2, '0')}';
    return Column(
      children: [
        Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: media.art != null
                  ? Image.memory(media.art!, width: 64, height: 64, fit: BoxFit.cover, gaplessPlayback: true)
                  : Container(width: 64, height: 64, color: clayMuted.withValues(alpha: .2), child: const Icon(Icons.music_note_rounded)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(media.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(media.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: clayMuted)),
                  Text(media.app, style: const TextStyle(color: clayMuted, fontSize: 12)),
                ],
              ),
            ),
            MusicBars(playing: media.playing),
          ],
        ),
        if (media.durationMs > 0) ...[
          const SizedBox(height: 8),
          LinearProgressIndicator(value: position / media.durationMs),
          Row(children: [Text(mmss(position), style: const TextStyle(fontSize: 11)), const Spacer(), Text('-${mmss(media.durationMs - position)}', style: const TextStyle(fontSize: 11))]),
        ],
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(tooltip: 'Previous', onPressed: () => widget.system.mediaCommand('previous'), icon: const Icon(Icons.skip_previous_rounded)),
            IconButton.filled(tooltip: media.playing ? 'Pause' : 'Play', onPressed: () => widget.system.mediaCommand('toggle'), icon: Icon(media.playing ? Icons.pause_rounded : Icons.play_arrow_rounded)),
            IconButton(tooltip: 'Next', onPressed: () => widget.system.mediaCommand('next'), icon: const Icon(Icons.skip_next_rounded)),
          ],
        ),
      ],
    );
  }

  Widget hardware() {
    final s = stats;
    if (s == null) return const Center(child: Text('Measuring…', style: TextStyle(color: clayMuted)));
    String speed(int? b) => b == null ? '–' : b > 1 << 20 ? '${(b / (1 << 20)).toStringAsFixed(1)} MB/s' : '${(b / 1024).round()} KB/s';
    Widget meter(String label, int? value, [String? detail]) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(width: 44, child: Text(label, style: const TextStyle(color: clayMuted))),
          Expanded(child: LinearProgressIndicator(value: value == null ? 0 : value / 100)),
          SizedBox(width: 110, child: Text('  ${value == null ? '–' : '$value%'}${detail == null ? '' : ' · $detail'}', style: const TextStyle(fontSize: 12))),
        ],
      ),
    );
    return Column(
      children: [
        meter('CPU', s.cpu),
        meter('RAM', s.ramTotal == 0 ? null : s.ramUsed * 100 ~/ s.ramTotal, '${(s.ramUsed / (1 << 30)).toStringAsFixed(1)} GB'),
        meter('GPU', s.gpu),
        meter('Disk', s.disk),
        Row(children: [const Text('Network  ', style: TextStyle(color: clayMuted)), Text('↑ ${speed(s.up)}   ↓ ${speed(s.down)}', style: const TextStyle(fontSize: 12))]),
      ],
    );
  }

  Widget controls() => Column(
    children: [
      Row(
        children: [
          const Icon(Icons.brightness_6_rounded, size: 18),
          Expanded(
            child: Slider(
              value: (brightness ?? 0).toDouble(),
              max: 100,
              onChanged: brightness == null ? null : (v) => setState(() => brightness = v.round()),
              onChangeEnd: (v) => widget.system.setBrightness(v.round()).catchError((Object e) {
                if (mounted) setState(() => error = '$e'.replaceFirst('Exception: ', ''));
              }),
            ),
          ),
          if (brightness == null) const Text('Not supported', style: TextStyle(color: clayMuted, fontSize: 12)),
        ],
      ),
      Row(
        children: [
          const Icon(Icons.volume_up_rounded, size: 18),
          Expanded(
            child: Slider(
              value: (volume ?? 0).toDouble(),
              max: 100,
              onChanged: volume == null ? null : (v) => setState(() => volume = v.round()),
              onChangeEnd: (v) => widget.system.volume(v.round()),
            ),
          ),
        ],
      ),
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: const Text('Night Light'),
        value: night ?? false,
        onChanged: night == null
            ? null
            : (v) async {
                try {
                  await widget.system.setNightLight(v);
                  setState(() => night = v);
                } catch (e) {
                  setState(() => error = '$e'.replaceFirst('Exception: ', ''));
                }
              },
      ),
      if (widget.battery != null)
        Text('Battery ${widget.battery!.level}%${widget.battery!.charging ? ' · charging' : widget.battery!.onAC ? ' · plugged in' : ''}', style: const TextStyle(color: clayMuted)),
    ],
  );
}

/// Ctrl+Alt+Space / N / T from any app.
class QuickCapture extends StatefulWidget {
  final String kind;
  final void Function(String text) onSave;
  final VoidCallback onCancel;
  const QuickCapture({super.key, required this.kind, required this.onSave, required this.onCancel});
  @override
  State<QuickCapture> createState() => _QuickCaptureState();
}

class _QuickCaptureState extends State<QuickCapture> {
  final input = TextEditingController();
  final focus = FocusNode();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => focus.requestFocus());
  }

  @override
  void dispose() {
    input.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xff17151f),
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.kind == 'note' ? 'New note' : widget.kind == 'task' ? 'New task' : 'Quick capture',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          CallbackShortcuts(
            bindings: {const SingleActivator(LogicalKeyboardKey.escape): widget.onCancel},
            child: TextField(
              controller: input,
              focusNode: focus,
              maxLength: 2000,
              decoration: InputDecoration(
                counterText: '',
                hintText: widget.kind == 'auto' ? 'A note title, or "task Call Ahmad tomorrow"' : widget.kind == 'task' ? 'Task (add "today" or "tomorrow")' : 'Note title',
              ),
              onSubmitted: (text) => text.trim().isEmpty ? null : widget.onSave(text),
            ),
          ),
          const SizedBox(height: 6),
          const Text('Enter to save · Esc to cancel', style: TextStyle(color: clayMuted, fontSize: 12)),
        ],
      ),
    ),
  );
}

/// Island settings (Windows).
class SettingsPage extends StatefulWidget {
  final WorkspaceStore store;
  final Future<String?> Function(String accelerator) applyShortcut;
  final VoidCallback onPlacementChanged;
  final VoidCallback onWeatherChanged;
  const SettingsPage({super.key, required this.store, required this.applyShortcut, required this.onPlacementChanged, required this.onWeatherChanged});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final shortcut = TextEditingController(text: '${widget.store.settings['globalShortcut']}');
  late final city = TextEditingController(text: '${widget.store.settings['weatherCity']}');
  String shortcutMessage = '';

  @override
  void dispose() {
    shortcut.dispose();
    city.dispose();
    super.dispose();
  }

  Map<String, dynamic> get s => widget.store.settings;

  Widget minutes(String key, String label, int max) => Row(
    children: [
      Expanded(child: Text(label)),
      IconButton(onPressed: (s[key] as num) <= 1 ? null : () => widget.store.setSetting(key, (s[key] as num).toInt() - 1), icon: const Icon(Icons.remove)),
      SizedBox(width: 56, child: Text('${s[key]} min', textAlign: TextAlign.center)),
      IconButton(onPressed: (s[key] as num) >= max ? null : () => widget.store.setSetting(key, (s[key] as num).toInt() + 1), icon: const Icon(Icons.add)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final desktop = Platform.isWindows;
    return ListView(
      children: [
        const Text('Settings', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600)),
        const SizedBox(height: 16),
        if (desktop) ...[
          SwitchListTile(
            title: const Text('Always on top'),
            subtitle: const Text('Keep the island above other windows.'),
            value: s['alwaysOnTop'] == true,
            onChanged: (v) {
              widget.store.setSetting('alwaysOnTop', v);
              widget.onPlacementChanged();
            },
          ),
          SwitchListTile(
            title: const Text('Launch at startup'),
            subtitle: const Text('Open Island Desk when you sign in to Windows.'),
            value: s['launchAtStartup'] == true,
            onChanged: (v) async {
              try {
                await Desktop.startup(v);
                widget.store.setSetting('launchAtStartup', v);
              } on PlatformException catch (e) {
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message ?? 'Could not change startup apps.')));
              }
            },
          ),
          ListTile(
            title: const Text('Distance from the top edge'),
            subtitle: Slider(
              value: ((s['offsetY'] as num?) ?? 5).toDouble().clamp(0, 200),
              max: 200,
              divisions: 40,
              label: '${s['offsetY']} px',
              onChanged: (v) => widget.store.setSetting('offsetY', v.round()),
              onChangeEnd: (_) => widget.onPlacementChanged(),
            ),
          ),
          ListTile(
            title: const Text('Open or close the island from any app'),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: TextField(controller: shortcut, maxLength: 100, decoration: const InputDecoration(counterText: '', hintText: 'Ctrl+Shift+Space'))),
                    TextButton(
                      onPressed: () async {
                        final problem = await widget.applyShortcut(shortcut.text.trim());
                        setState(() => shortcutMessage = problem ?? 'Your new shortcut is ready.');
                      },
                      child: const Text('Apply'),
                    ),
                  ],
                ),
                if (shortcutMessage.isNotEmpty) Text(shortcutMessage),
                const Text('Quick capture: Ctrl+Alt+Space · new note: Ctrl+Alt+N · new task: Ctrl+Alt+T', style: TextStyle(color: clayMuted, fontSize: 12)),
              ],
            ),
          ),
        ],
        SwitchListTile(
          title: const Text('Reminder and timer notifications'),
          subtitle: const Text('Focus Assist / Do Not Disturb can still silence them.'),
          value: s['notifications'] == true,
          onChanged: (v) => widget.store.setSetting('notifications', v),
        ),
        SwitchListTile(
          title: const Text('Sound when a focus session ends'),
          value: s['sound'] == true,
          onChanged: (v) => widget.store.setSetting('sound', v),
        ),
        const Divider(),
        minutes('workMinutes', 'Focus session', 180),
        minutes('breakMinutes', 'Short break', 60),
        minutes('longBreakMinutes', 'Long break', 120),
        const Divider(),
        if (desktop)
          ListTile(
            title: const Text('Weather city'),
            subtitle: Row(
              children: [
                Expanded(child: TextField(controller: city, maxLength: 80, decoration: const InputDecoration(counterText: '', hintText: 'Leave empty to guess from your time zone'))),
                TextButton(
                  onPressed: () {
                    widget.store.setSetting('weatherCity', city.text.trim());
                    widget.onWeatherChanged();
                  },
                  child: const Text('Save'),
                ),
              ],
            ),
          ),
        if (desktop && widget.store.file != null)
          ListTile(
            title: const Text('Your data'),
            subtitle: Text('${widget.store.file!.path}\nA copy of the previous save is kept next to it (.previous).'),
            trailing: TextButton(
              onPressed: () => Process.start('explorer.exe', [widget.store.file!.parent.path]),
              child: const Text('Open folder'),
            ),
          ),
      ],
    );
  }
}
