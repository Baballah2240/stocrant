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

String fullDate(DateTime t) {
  const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  return '${days[t.weekday - 1]}, ${months[t.month - 1]} ${t.day}';
}

String dueLabel(String value) {
  if (value.isEmpty) return '';
  final d = parseDate(value);
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${months[d.month - 1]} ${d.day}';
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
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Text(timeLabel(now), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()])),
              if (weather != null) ...[
                const SizedBox(width: 10),
                Text('${weather!.icon} ${weather!.temp}°', style: const TextStyle(fontSize: 12, color: Color(0xffa9a3b8))),
              ],
              const SizedBox(width: 12),
              Expanded(
                child: focus.isNotEmpty
                    ? Text(focus, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: clayMint, fontFeatures: [FontFeature.tabularFigures()]))
                    : media.active
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          MusicBars(playing: media.playing),
                          const SizedBox(width: 8),
                          Flexible(child: Text(media.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Color(0xffa9a3b8)))),
                        ],
                      )
                    : const SizedBox.shrink(),
              ),
              if (battery != null)
                Text(
                  '${battery!.charging ? '⚡' : ''}${battery!.level}%',
                  style: TextStyle(fontSize: 12, color: battery!.level <= 15 && !battery!.charging ? Colors.red.shade300 : const Color(0xffa9a3b8)),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The hover card: today, music, hardware and quick controls.
/// The hover card: everything at a glance on the first page — time and date, focus progress,
/// the app you're working in, what's playing, your next tasks and quick controls. Music and
/// hardware have their own pages (scroll or click the dots). Everything is clickable.
class PreviewIsland extends StatefulWidget {
  final DateTime now;
  final WorkspaceStore store;
  final WindowsSystem system;
  final Weather? weather;
  final Battery? battery;
  final ValueChanged<bool> onHover;
  final ValueChanged<bool> onHold;
  final VoidCallback onOpen;
  final ValueChanged<String> onOpenTab;
  final VoidCallback onFocusToggle;
  final VoidCallback onFocusSkip;
  const PreviewIsland({
    super.key,
    required this.now,
    required this.store,
    required this.system,
    required this.weather,
    required this.battery,
    required this.onHover,
    required this.onHold,
    required this.onOpen,
    required this.onOpenTab,
    required this.onFocusToggle,
    required this.onFocusSkip,
  });
  @override
  State<PreviewIsland> createState() => _PreviewIslandState();
}

class _PreviewIslandState extends State<PreviewIsland> {
  String page = 'today';
  Stats? stats;
  int? brightness, volume;
  bool? night;
  int? mutedFrom;
  ForegroundApp? app;
  String error = '';
  int? pendingVolume;
  bool sendingVolume = false;

  @override
  void initState() {
    super.initState();
    ForegroundApp.current().then((v) => mounted ? setState(() => app = v) : null);
    widget.system.brightness().then((v) => mounted ? setState(() => brightness = v) : null);
    widget.system.nightLight().then((v) => mounted ? setState(() => night = v) : null);
    widget.system.volume().then((v) => mounted ? setState(() => volume = v) : null);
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
  }

  /// Volume follows the slider while you drag: one change at a time, always the latest value.
  void setVolume(int level) {
    setState(() => volume = level);
    pendingVolume = level;
    if (sendingVolume) return;
    sendingVolume = true;
    () async {
      while (pendingVolume != null) {
        final next = pendingVolume!;
        pendingVolume = null;
        final actual = await widget.system.volume(next);
        if (actual == null && mounted) setState(() => error = 'Could not change the volume.');
      }
      sendingVolume = false;
    }();
  }

  void toggleTask(Map<String, dynamic> task) {
    final next = task['repeat'] == null ? {...task, 'done': true} : completeTask(task);
    widget.store.setRows('tasks', [for (final t in widget.store.rows('tasks')) t['id'] == task['id'] ? next : t]);
  }

  /// A row or label that highlights on hover and does something on click.
  Widget tap(Widget child, VoidCallback onTap, {String? tooltip, EdgeInsets padding = const EdgeInsets.symmetric(horizontal: 6, vertical: 4)}) {
    Widget w = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      hoverColor: Colors.white.withValues(alpha: .08),
      splashColor: Colors.white.withValues(alpha: .1),
      child: Padding(padding: padding, child: child),
    );
    if (tooltip != null) w = Tooltip(message: tooltip, child: w);
    return w;
  }

  @override
  Widget build(BuildContext context) {
    final media = widget.system.media;
    final pages = ['today', if (media.active) 'music', 'hardware'];
    if (!pages.contains(page)) page = 'today';
    return MouseRegion(
      onEnter: (_) => widget.onHover(true),
      onExit: (_) => widget.onHover(false),
      child: Material(
        type: MaterialType.transparency,
        child: Listener(
          // Keep the card open while a slider or button is held, even if the pointer slips outside.
          onPointerDown: (_) => widget.onHold(true),
          onPointerUp: (_) => widget.onHold(false),
          onPointerCancel: (_) => widget.onHold(false),
          // The mouse wheel switches pages, like the desktop island.
          onPointerSignal: (event) {
            if (event is PointerScrollEvent) {
              final i = pages.indexOf(page) + (event.scrollDelta.dy > 0 ? 1 : -1);
              if (i >= 0 && i < pages.length) open(pages[i]);
            }
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: tap(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(timeLabel(widget.now), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
                            const SizedBox(width: 10),
                            Flexible(child: Text(fullDate(widget.now), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: clayMuted, fontSize: 12))),
                          ],
                        ),
                        widget.onOpen,
                        tooltip: 'Open workspace',
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (widget.weather != null)
                      tap(
                        Text('${widget.weather!.icon} ${widget.weather!.temp}°', style: const TextStyle(color: clayText, fontSize: 13)),
                        () => widget.onOpenTab('Settings'),
                        tooltip: '${widget.weather!.city} · change city in Settings',
                      ),
                    if (widget.battery != null)
                      tap(
                        Text('${widget.battery!.charging ? '⚡' : ''}${widget.battery!.level}%',
                            style: TextStyle(fontSize: 13, color: widget.battery!.level <= 15 && !widget.battery!.charging ? Colors.red.shade300 : clayMuted)),
                        () => open('hardware'),
                        tooltip: widget.battery!.charging ? 'Charging' : widget.battery!.onAC ? 'Plugged in' : 'On battery',
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: Motion.of(Motion.base),
                    switchInCurve: Motion.easeOut,
                    transitionBuilder: (c, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(position: Tween(begin: const Offset(0, .06), end: Offset.zero).animate(a), child: c),
                    ),
                    child: KeyedSubtree(
                      key: ValueKey(page),
                      child: switch (page) {
                        'music' => music(media),
                        'hardware' => hardware(),
                        _ => today(media),
                      },
                    ),
                  ),
                ),
                if (error.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 6), child: Text(error, style: TextStyle(color: Colors.red.shade300, fontSize: 11))),
                Row(
                  children: [
                    const SizedBox(width: 4),
                    for (final p in pages)
                      Tooltip(
                        message: p[0].toUpperCase() + p.substring(1),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => open(p),
                          child: AnimatedContainer(
                            duration: Motion.of(Motion.open),
                            curve: Motion.spring,
                            width: page == p ? 18 : 8,
                            height: 8,
                            margin: const EdgeInsets.all(4),
                            decoration: BoxDecoration(color: page == p ? clayMint : clayMuted.withValues(alpha: .4), borderRadius: BorderRadius.circular(4)),
                          ),
                        ),
                      ),
                    const Spacer(),
                    GlassChip(onTap: widget.onOpen, child: const Text('Open workspace')),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget today(MediaState media) {
    final store = widget.store, today = localDate(widget.now);
    final pending = visibleTasks(store.rows('tasks'), 'all', today).where((t) => t['done'] != true).take(3).toList();
    final timer = store.data['timer'] as Map<String, dynamic>;
    final running = timer['running'] == true;
    final now = widget.now.millisecondsSinceEpoch;
    final left = timerRemaining(timer, now), total = phaseMs('${timer['phase']}', store.settings);
    final progress = total <= 0 ? 0.0 : (1 - left / total).clamp(0.0, 1.0);
    final work = timer['phase'] == 'work';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Focus: always visible; glows mint while running, with live progress.
        AnimatedContainer(
          duration: Motion.of(Motion.base),
          padding: const EdgeInsets.fromLTRB(8, 4, 4, 6),
          decoration: BoxDecoration(
            color: running ? clayMint.withValues(alpha: .12) : Colors.white.withValues(alpha: .05),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: running ? clayMint.withValues(alpha: .35) : Colors.white.withValues(alpha: .1)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: tap(
                      Row(children: [
                        Icon(work ? Icons.center_focus_strong_rounded : Icons.coffee_rounded, size: 16, color: running ? clayMint : clayMuted),
                        const SizedBox(width: 8),
                        Flexible(child: Text(running ? (work ? 'Focusing' : 'On a break') : (work ? 'Focus ready' : 'Break ready'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
                        const SizedBox(width: 8),
                        Text(clockText(left), style: TextStyle(fontSize: 13, color: running ? clayMint : clayMuted, fontFeatures: const [FontFeature.tabularFigures()])),
                      ]),
                      () => widget.onOpenTab('Focus'),
                      tooltip: 'Open Focus',
                    ),
                  ),
                  GlassChip.icon(tooltip: running ? 'Pause' : 'Start', onTap: widget.onFocusToggle, child: Icon(running ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 18)),
                  const SizedBox(width: 6),
                  GlassChip.icon(tooltip: 'Skip to ${work ? 'break' : 'focus'}', onTap: widget.onFocusSkip, child: const Icon(Icons.skip_next_rounded, size: 18)),
                ],
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: progress),
                    duration: Motion.of(Motion.base),
                    builder: (context, v, _) => LinearProgressIndicator(value: v, minHeight: 4, color: running ? clayMint : clayLilac, backgroundColor: Colors.white.withValues(alpha: .08)),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        // What's going on: the app you're working in and anything playing.
        if (app != null)
          tap(
            Row(children: [
              const Icon(Icons.window_rounded, size: 15, color: clayLilac),
              const SizedBox(width: 8),
              Flexible(child: Text('Working in ${app!.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
              if (app!.title.isNotEmpty && app!.title != app!.name) ...[
                const SizedBox(width: 6),
                Expanded(child: Text(app!.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: clayFaint))),
              ] else
                const Spacer(),
            ]),
            ForegroundApp.activate,
            tooltip: 'Switch back to ${app!.name}',
          ),
        if (media.active)
          tap(
            Row(children: [
              MusicBars(playing: media.playing),
              const SizedBox(width: 8),
              Expanded(child: Text('${media.title}${media.artist.isEmpty ? '' : ' · ${media.artist}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
              InkWell(
                borderRadius: BorderRadius.circular(99),
                onTap: () => widget.system.mediaCommand('toggle'),
                child: Padding(padding: const EdgeInsets.all(2), child: Icon(media.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 18)),
              ),
            ]),
            () => open('music'),
            tooltip: 'Now playing',
          ),
        const SizedBox(height: 2),
        // Next tasks: tick the circle to finish one, click the text to open Tasks.
        if (pending.isEmpty)
          tap(const Text('Nothing pending. A clear day.', style: TextStyle(color: clayMuted, fontSize: 12)), () => widget.onOpenTab('Tasks'))
        else
          for (final t in pending)
            Row(
              children: [
                Tooltip(
                  message: 'Complete',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(99),
                    onTap: () => toggleTask(t),
                    child: Padding(
                      padding: const EdgeInsets.all(5),
                      child: Container(
                        width: 13,
                        height: 13,
                        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: t['priority'] == 'high' ? Colors.red.shade300 : clayMint, width: 1.6)),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: tap(
                    Row(children: [
                      Expanded(child: Text('${t['text']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                      if ('${t['due'] ?? ''}'.isNotEmpty)
                        Text('${t['due']}' == today ? 'Today' : dueLabel('${t['due']}'),
                            style: TextStyle(color: '${t['due']}'.compareTo(today) < 0 ? Colors.red.shade300 : clayMuted, fontSize: 11)),
                    ]),
                    () => widget.onOpenTab('Tasks'),
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                  ),
                ),
              ],
            ),
        const Spacer(),
        // Quick controls, right here on the first page.
        sliderRow(
          volume == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
          volume == 0 ? 'Unmute' : 'Mute',
          volume,
          () {
            if (volume == null) return;
            final mute = volume! > 0;
            if (mute) mutedFrom = volume;
            setState(() => volume = mute ? 0 : (mutedFrom ?? 40));
            widget.system.volume(mute ? null : (mutedFrom ?? 40), mute).then((v) {
              if (mounted && v != null) setState(() => volume = v);
            });
          },
          setVolume,
          null,
        ),
        sliderRow(
          Icons.brightness_6_rounded,
          'Brightness',
          brightness,
          null,
          (v) => setState(() => brightness = v),
          (v) => widget.system.setBrightness(v).catchError((Object e) {
            if (mounted) setState(() => error = '$e'.replaceFirst('Exception: ', ''));
          }),
          unsupported: 'Use your monitor buttons',
          trailing: night == null
              ? null
              : Tooltip(
                  message: 'Night Light',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(99),
                    onTap: () async {
                      try {
                        await widget.system.setNightLight(!night!);
                        if (mounted) setState(() => night = !night!);
                      } catch (e) {
                        if (mounted) setState(() => error = '$e'.replaceFirst('Exception: ', ''));
                      }
                    },
                    child: AnimatedContainer(
                      duration: Motion.of(Motion.fast),
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: night! ? const Color(0xffffc98a).withValues(alpha: .3) : Colors.white.withValues(alpha: .06),
                        border: Border.all(color: night! ? const Color(0xffffc98a) : Colors.white.withValues(alpha: .2)),
                      ),
                      child: Icon(Icons.nightlight_round, size: 14, color: night! ? const Color(0xffffc98a) : clayMuted),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget sliderRow(IconData icon, String tooltip, int? value, VoidCallback? onIcon, ValueChanged<int> onChanged, ValueChanged<int>? onEnd,
      {String unsupported = 'Not available', Widget? trailing}) => SizedBox(
    height: 32,
    child: Row(
      children: [
        Tooltip(
          message: tooltip,
          child: InkWell(
            borderRadius: BorderRadius.circular(99),
            onTap: onIcon,
            child: Padding(padding: const EdgeInsets.all(5), child: Icon(icon, size: 17, color: clayText)),
          ),
        ),
        Expanded(
          child: value == null
              ? Padding(padding: const EdgeInsets.only(left: 12), child: Text(unsupported, style: const TextStyle(color: clayFaint, fontSize: 11)))
              : SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 5,
                    activeTrackColor: clayText,
                    inactiveTrackColor: Colors.white.withValues(alpha: .15),
                    thumbColor: Colors.white,
                    overlayColor: Colors.white.withValues(alpha: .12),
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                  ),
                  child: Slider(
                    value: value.toDouble().clamp(0, 100),
                    max: 100,
                    onChanged: (v) => onChanged(v.round()),
                    onChangeEnd: onEnd == null ? null : (v) => onEnd(v.round()),
                  ),
                ),
        ),
        SizedBox(width: 34, child: Text(value == null ? '' : '$value', textAlign: TextAlign.right, style: const TextStyle(fontSize: 11, color: clayMuted, fontFeatures: [FontFeature.tabularFigures()]))),
        if (trailing != null) ...[const SizedBox(width: 6), trailing],
      ],
    ),
  );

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
            GlassChip.icon(tooltip: media.playing ? 'Pause' : 'Play', onTap: () => widget.system.mediaCommand('toggle'), child: Icon(media.playing ? Icons.pause_rounded : Icons.play_arrow_rounded)),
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
    type: MaterialType.transparency,
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Clay(
                tone: widget.kind == 'task' ? ClayTone.action : ClayTone.selected,
                radius: 9,
                width: 26,
                height: 26,
                child: Icon(widget.kind == 'task' ? Icons.check_rounded : widget.kind == 'note' ? Icons.sticky_note_2_rounded : Icons.bolt_rounded, size: 15, color: widget.kind == 'task' ? clayMintInk : clayInk),
              ),
              const SizedBox(width: 10),
              Text(
                widget.kind == 'note' ? 'New note' : widget.kind == 'task' ? 'New task' : 'Quick capture',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 8),
          CallbackShortcuts(
            bindings: {const SingleActivator(LogicalKeyboardKey.escape): widget.onCancel},
            child: Clay(
              tone: ClayTone.well,
              radius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: TextField(
              controller: input,
              focusNode: focus,
              maxLength: 2000,
              decoration: InputDecoration(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                counterText: '',
                hintText: widget.kind == 'auto' ? 'A note title, or "task Call Ahmad tomorrow"' : widget.kind == 'task' ? 'Task (add "today" or "tomorrow")' : 'Note title',
              ),
              onSubmitted: (text) => text.trim().isEmpty ? null : widget.onSave(text),
            ),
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

  Widget minutes(String key, String label, int max) {
    final value = (s[key] as num).toInt();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w500))),
          ClayButton(
            tooltip: 'Shorter $label',
            radius: 99,
            width: 34,
            height: 34,
            padding: EdgeInsets.zero,
            onTap: value <= 1 ? null : () => widget.store.setSetting(key, value - 1),
            child: const Icon(Icons.remove_rounded, size: 16),
          ),
          SizedBox(
            width: 74,
            child: AnimatedSwitcher(
              duration: Motion.of(Motion.fast),
              transitionBuilder: (c, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: .8, end: 1.0).animate(a), child: c)),
              child: Text('$value min', key: ValueKey(value), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()])),
            ),
          ),
          ClayButton(
            tooltip: 'Longer $label',
            radius: 99,
            width: 34,
            height: 34,
            padding: EdgeInsets.zero,
            onTap: value >= max ? null : () => widget.store.setSetting(key, value + 1),
            child: const Icon(Icons.add_rounded, size: 16),
          ),
        ],
      ),
    );
  }

  Widget toggle(String title, String? subtitle, bool value, ValueChanged<bool> onChanged) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
              if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(subtitle, style: const TextStyle(color: clayFaint, fontSize: 12))),
            ],
          ),
        ),
        const SizedBox(width: 12),
        ClaySwitch(label: title, value: value, onChanged: onChanged),
      ],
    ),
  );

  Widget section(int index, IconData icon, String title, List<Widget> children) => Appear(
    index: index,
    child: Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Clay(
        radius: 22,
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Clay(tone: ClayTone.selected, radius: 10, width: 30, height: 30, child: Icon(icon, size: 16, color: clayInk)),
                const SizedBox(width: 10),
                Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    ),
  );

  Widget fieldRow(TextEditingController controller, String hint, int max, String action, VoidCallback onTap) => Row(
    children: [
      Expanded(
        child: Clay(
          tone: ClayTone.well,
          radius: 14,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: TextField(
            controller: controller,
            maxLength: max,
            decoration: InputDecoration(counterText: '', hintText: hint, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, filled: false),
          ),
        ),
      ),
      const SizedBox(width: 10),
      ClayButton(tone: ClayTone.action, onTap: onTap, child: Text(action)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final desktop = Platform.isWindows;
    var i = 0;
    return LayoutBuilder(
      builder: (context, size) {
        final wide = size.maxWidth >= 860;
        final island = desktop
            ? section(i++, Icons.space_dashboard_rounded, 'Island', [
                toggle('Always on top', 'Keep the island above other windows.', s['alwaysOnTop'] == true, (v) {
                  widget.store.setSetting('alwaysOnTop', v);
                  widget.onPlacementChanged();
                }),
                toggle('Launch at startup', 'Open Island Desk when you sign in to Windows.', s['launchAtStartup'] == true, (v) async {
                  try {
                    await Desktop.startup(v);
                    widget.store.setSetting('launchAtStartup', v);
                  } on PlatformException catch (e) {
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message ?? 'Could not change startup apps.')));
                  }
                }),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Expanded(child: Text('Distance from the top edge', style: TextStyle(fontWeight: FontWeight.w500))),
                    Text('${s['offsetY'] ?? 5} px', style: const TextStyle(color: clayFaint, fontSize: 12)),
                  ],
                ),
                Slider(
                  value: ((s['offsetY'] as num?) ?? 5).toDouble().clamp(0, 200),
                  max: 200,
                  divisions: 40,
                  label: '${s['offsetY']} px',
                  onChanged: (v) => widget.store.setSetting('offsetY', v.round()),
                  onChangeEnd: (_) => widget.onPlacementChanged(),
                ),
              ])
            : null;
        final keys = desktop
            ? section(i++, Icons.keyboard_rounded, 'Shortcuts', [
                const Text('Open or close the island from any app', style: TextStyle(fontWeight: FontWeight.w500)),
                const SizedBox(height: 10),
                fieldRow(shortcut, 'Ctrl+Shift+Space', 100, 'Apply', () async {
                  final problem = await widget.applyShortcut(shortcut.text.trim());
                  setState(() => shortcutMessage = problem ?? 'Your new shortcut is ready.');
                }),
                AnimatedSize(
                  duration: Motion.of(Motion.base),
                  curve: Motion.easeOut,
                  child: shortcutMessage.isEmpty ? const SizedBox(width: double.infinity) : Padding(padding: const EdgeInsets.only(top: 8), child: Text(shortcutMessage, style: const TextStyle(color: clayMint, fontSize: 12))),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (k, label) in [('Ctrl+Alt+Space', 'Quick capture'), ('Ctrl+Alt+N', 'New note'), ('Ctrl+Alt+T', 'New task')])
                      Clay(
                        tone: ClayTone.well,
                        radius: 99,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        child: Text.rich(TextSpan(children: [
                          TextSpan(text: '$k  ', style: const TextStyle(color: clayLilac, fontWeight: FontWeight.w600)),
                          TextSpan(text: label, style: const TextStyle(color: clayFaint)),
                        ]), style: const TextStyle(fontSize: 11)),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
              ])
            : null;
        final alerts = section(i++, Icons.notifications_rounded, 'Alerts and motion', [
          toggle('Reminder and timer notifications', 'Focus Assist / Do Not Disturb can still silence them.', s['notifications'] == true, (v) => widget.store.setSetting('notifications', v)),
          toggle('Sound when a focus session ends', null, s['sound'] == true, (v) => widget.store.setSetting('sound', v)),
          toggle('Reduce motion', 'Turn off slides, springs and fades.', s['reducedMotion'] == true, (v) => widget.store.setSetting('reducedMotion', v)),
        ]);
        final focus = section(i++, Icons.timer_rounded, 'Focus lengths', [
          minutes('workMinutes', 'Focus session', 180),
          minutes('breakMinutes', 'Short break', 60),
          minutes('longBreakMinutes', 'Long break', 120),
        ]);
        final weather = desktop
            ? section(i++, Icons.wb_sunny_rounded, 'Weather', [
                const Text('City', style: TextStyle(fontWeight: FontWeight.w500)),
                const SizedBox(height: 10),
                fieldRow(city, 'Leave empty to guess from your time zone', 80, 'Save', () {
                  widget.store.setSetting('weatherCity', city.text.trim());
                  widget.onWeatherChanged();
                }),
                const SizedBox(height: 6),
              ])
            : null;
        final data = desktop && widget.store.file != null
            ? section(i++, Icons.folder_rounded, 'Your data', [
                SelectableText(widget.store.file!.path, style: const TextStyle(fontSize: 12, color: clayMuted)),
                const SizedBox(height: 4),
                const Text('A copy of the previous save is kept next to it (.previous).', style: TextStyle(fontSize: 12, color: clayFaint)),
                const SizedBox(height: 10),
                ClayButton(onTap: () => Process.start('explorer.exe', [widget.store.file!.parent.path]), child: const Text('Open folder')),
                const SizedBox(height: 6),
              ])
            : null;
        final left = [?island, ?keys, ?data];
        final right = [alerts, focus, ?weather];
        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Settings', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              const Text('Make the island yours.', style: TextStyle(color: clayMuted)),
              const SizedBox(height: 18),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Column(children: left.isEmpty ? right : left)),
                    if (left.isNotEmpty) ...[const SizedBox(width: 16), Expanded(child: Column(children: right))],
                  ],
                )
              else
                ...[...left, ...right],
            ],
          ),
        );
      },
    );
  }
}
