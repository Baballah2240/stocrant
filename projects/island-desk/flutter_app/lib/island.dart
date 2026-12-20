import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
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
            decoration: BoxDecoration(color: islandGreen, borderRadius: BorderRadius.circular(2)),
          ),
      ],
    ),
  );
}

/// The pill at the top of the screen.
class CompactIsland extends StatelessWidget {
  final DateTime now;
  final Battery? battery;
  final VoidCallback onOpen;
  const CompactIsland({super.key, required this.now, required this.battery, required this.onOpen});

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          mainAxisAlignment: battery == null ? MainAxisAlignment.center : MainAxisAlignment.start,
          children: [
            Text(timeLabel(now), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()])),
            const SizedBox(width: 10),
            Flexible(flex: battery == null ? 0 : 1, fit: battery == null ? FlexFit.loose : FlexFit.tight, child: Text(dateLabel(now), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: islandMuted))),
            if (battery != null) ...[
              const SizedBox(width: 8),
              Text(
                '${battery!.charging ? '⚡' : ''}${battery!.level}%',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: battery!.level <= 15 && !battery!.charging ? Colors.red.shade300 : islandGreen),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// The floating island in all its sizes: pill, hover card, quick capture and workspace. Springs drive
/// its size, corners, colours and content on every screen refresh, and can change their mind midway
/// without a jump. The window around it is see-through and never resizes.
class IslandShell extends StatefulWidget {
  static const pillSize = Size(240, 36), cardSize = Size(540, 152), captureSize = Size(560, 152), workspaceSize = Size(1000, 720);
  final IslandMode mode;

  /// Distance from the window's top for everything but the workspace.
  final double inset;
  final Widget pill;
  final WidgetBuilder card, capture;

  /// Stays alive while hidden, so it opens at once and keeps its place.
  final Widget workspace;
  final ValueChanged<bool> onHover;

  /// Called when the island has reached the size for its mode.
  final VoidCallback onSettled;
  const IslandShell({
    super.key,
    required this.mode,
    this.inset = 0,
    required this.pill,
    required this.card,
    required this.capture,
    required this.workspace,
    required this.onHover,
    required this.onSettled,
  });
  @override
  State<IslandShell> createState() => _IslandShellState();
}

class _IslandShellState extends State<IslandShell> with SingleTickerProviderStateMixin {
  // Critically damped: they start and end gently, with no bounce. The workspace travels further, so slower.
  static final _quick = SpringDescription.withDampingRatio(mass: 1, stiffness: 260);
  static final _calm = SpringDescription.withDampingRatio(mass: 1, stiffness: 170);
  static const _pixels = Tolerance(distance: .1, velocity: 1), _parts = Tolerance(distance: .002, velocity: .02);

  // Width, height, top, corner radius, colour (0 black, 1 lit), then how present each mode's content is.
  static const _width = 0, _height = 1, _top = 2, _radius = 3, _colour = 4, _content = 5;
  late final Ticker ticker = createTicker(_tick);
  final frame = ValueNotifier(0);
  List<double> value = const [], target = const [];
  List<SpringSimulation> springs = const [];
  late IslandMode shown = mode;

  /// While moving, the workspace is a picture of itself: redrawing it all on every frame is too slow.
  final picture = SnapshotController();
  IslandMode get mode => widget.mode;

  @override
  void initState() {
    super.initState();
    // The workspace is built out of sight; its rows should not make their entrance when it opens.
    Appear.instant = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => Appear.instant = false);
  }

  double present(IslandMode mode) => value[_content + mode.index];

  List<double> _targetFor(IslandMode mode, Size window) {
    final size = switch (mode) {
      IslandMode.compact => IslandShell.pillSize,
      IslandMode.preview => IslandShell.cardSize,
      IslandMode.capture => IslandShell.captureSize,
      IslandMode.expanded => _workspaceIn(window),
    };
    return [
      size.width,
      size.height,
      mode == IslandMode.expanded ? 0 : widget.inset,
      mode == IslandMode.compact ? 18 : mode == IslandMode.expanded ? 22 : 28,
      mode == IslandMode.compact ? 0 : 1,
      for (final m in IslandMode.values) m == mode ? 1 : 0,
    ];
  }

  Size _workspaceIn(Size window) =>
      Size(window.width.clamp(0, IslandShell.workspaceSize.width), window.height.clamp(0, IslandShell.workspaceSize.height));

  /// Runs during layout, where the window's size is known.
  void _aim(Size window) {
    final next = _targetFor(mode, window);
    if (listEquals(next, target)) return;
    final changedMode = mode != shown;
    final from = shown;
    target = next;
    shown = mode;
    if (value.isEmpty || Motion.reduced || (!changedMode && !ticker.isActive)) {
      ticker.stop();
      springs = const [];
      value = next;
      if (changedMode) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _settled());
      }
      return;
    }
    final spring = from == IslandMode.expanded || shown == IslandMode.expanded ? _calm : _quick;
    final speed = [for (var i = 0; i < next.length; i++) springs.isEmpty ? 0.0 : springs[i].dx(_elapsed)];
    springs = [
      for (var i = 0; i < next.length; i++) SpringSimulation(spring, value[i], next[i], speed[i], tolerance: i < _colour ? _pixels : _parts),
    ];
    _elapsed = 0;
    ticker.stop();
    ticker.start();
    if (from == IslandMode.expanded || shown == IslandMode.expanded) picture.allowSnapshotting = true;
  }

  double _elapsed = 0;
  void _tick(Duration elapsed) {
    _elapsed = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    if (springs.every((s) => s.isDone(_elapsed))) {
      ticker.stop();
      springs = const [];
      value = target;
      _settled();
    } else {
      value = [for (final s in springs) s.x(_elapsed)];
    }
    frame.value++;
  }

  void _settled() {
    if (!mounted) return;
    picture.allowSnapshotting = false;
    setState(() {}); // drops hidden content
    widget.onSettled();
  }

  @override
  void dispose() {
    picture.dispose();
    ticker.dispose();
    frame.dispose();
    super.dispose();
  }

  /// Content is laid out once at its final size; the moving shape only reveals it.
  Widget content(IslandMode mode, Size size, Widget child) => IgnorePointer(
    ignoring: this.mode != mode,
    child: OverflowBox(
      alignment: Alignment.topCenter,
      minWidth: size.width,
      maxWidth: size.width,
      minHeight: size.height,
      maxHeight: size.height,
      child: RepaintBoundary(child: child),
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, window) {
      _aim(window.biggest);
      bool visible(IslandMode m) => mode == m || present(m) > 0;
      // Small content sits outside the workspace's Navigator, so it needs its own layer for tooltips.
      Widget? small(IslandMode mode, Size size, WidgetBuilder build) =>
          visible(mode) ? content(mode, size, Overlay.wrap(child: build(context))) : null;
      final pill = small(IslandMode.compact, IslandShell.pillSize, (_) => widget.pill);
      final card = small(IslandMode.preview, IslandShell.cardSize, widget.card);
      final capture = small(IslandMode.capture, IslandShell.captureSize, widget.capture);
      final open = mode == IslandMode.expanded;
      final workspace = content(
        IslandMode.expanded,
        _workspaceIn(window.biggest),
        SnapshotWidget(
          controller: picture,
          mode: SnapshotMode.permissive,
          child: ExcludeFocus(excluding: !open, child: TickerMode(enabled: visible(IslandMode.expanded), child: widget.workspace)),
        ),
      );
      return AnimatedBuilder(
        animation: frame,
        builder: (context, _) {
          // The old content is gone before the new one appears, so they never overlap.
          double fade(IslandMode mode) => Curves.easeInOut.transform(((present(mode) - .45) / .5).clamp(0, 1));
          Widget layer(IslandMode mode, Widget child) => Opacity(
            key: ValueKey(mode),
            opacity: fade(mode),
            child: Transform.scale(scale: .95 + .05 * present(mode), alignment: Alignment.topCenter, child: child),
          );
          return Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: EdgeInsets.only(top: value[_top].clamp(0, double.infinity)),
              child: SizedBox(
                width: value[_width],
                height: value[_height],
                child: MouseRegion(
                  onEnter: (_) => widget.onHover(true),
                  onExit: (_) => widget.onHover(false),
                  child: LiquidGlass(
                    radius: value[_radius],
                    open: value[_colour].clamp(0, 1),
                    lit: !open,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Offstage(
                          key: const ValueKey(IslandMode.expanded),
                          offstage: !open && present(IslandMode.expanded) <= 0,
                          child: Opacity(opacity: fade(IslandMode.expanded), child: workspace),
                        ),
                        if (pill != null) layer(IslandMode.compact, pill),
                        if (card != null) layer(IslandMode.preview, card),
                        if (capture != null) layer(IslandMode.capture, capture),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

/// A round dark button on the hover card; mint when it is the open page or switched on.
class IslandButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool active;
  final double size;
  const IslandButton({super.key, required this.icon, required this.tooltip, required this.onTap, this.active = false, this.size = 30});

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    waitDuration: const Duration(milliseconds: 600),
    child: AnimatedContainer(
      duration: Motion.of(Motion.fast),
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: active ? islandGreen.withValues(alpha: .2) : const Color(0xff20222c),
        border: Border.all(color: active ? islandGreen.withValues(alpha: .7) : Colors.white.withValues(alpha: .16)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: const CircleBorder(),
          hoverColor: Colors.white.withValues(alpha: .12),
          onTap: onTap,
          child: Icon(icon, size: size * .56, color: active ? islandGreen : Colors.white),
        ),
      ),
    ),
  );
}

/// The hover card: a wide, short panel. Round buttons along the top switch between music, today,
/// focus, quick controls and hardware; the mouse wheel does the same.
class PreviewIsland extends StatefulWidget {
  final DateTime now;
  final WorkspaceStore store;
  final WindowsSystem system;
  final Weather? weather;
  final ValueChanged<bool> onHold;
  final VoidCallback onClose;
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
    required this.onHold,
    required this.onClose,
    required this.onOpen,
    required this.onOpenTab,
    required this.onFocusToggle,
    required this.onFocusSkip,
  });
  @override
  State<PreviewIsland> createState() => _PreviewIslandState();
}

class _PreviewIslandState extends State<PreviewIsland> {
  static const pages = ['music', 'today', 'focus', 'controls', 'hardware'];
  late String page = widget.system.media.active
      ? 'music'
      : (widget.store.data['timer'] as Map)['running'] == true
      ? 'focus'
      : 'today';
  Stats? stats;
  static int? lastBrightness, lastVolume;
  static bool? lastNight;
  int? brightness = lastBrightness, volume = lastVolume;
  bool? night = lastNight;
  Timer? details;
  int? mutedFrom;
  ForegroundApp? app;
  String error = '';
  int? pendingVolume;
  bool sendingVolume = false;

  @override
  void initState() {
    super.initState();
    ForegroundApp.current().then((v) => mounted ? setState(() => app = v) : null);
    // These start helper processes; wait until the card has finished opening so it stays smooth.
    details = Timer(const Duration(milliseconds: 500), () {
      widget.system.brightness().then((v) => mounted ? setState(() => brightness = v) : null);
      widget.system.nightLight().then((v) => mounted ? setState(() => night = v) : null);
    });
    widget.system.volume().then((v) => mounted ? setState(() => volume = v) : null);
  }

  void fail(Object e) {
    if (mounted) setState(() => error = '$e'.replaceFirst('Exception: ', ''));
  }

  Future<void> toggleNight() async {
    final next = !night!;
    try {
      await widget.system.setNightLight(next);
      if (mounted) setState(() => night = next);
    } catch (e) {
      if (mounted) open('controls'); // where errors are shown
      fail(e);
    }
  }

  void toggleMute() {
    if (volume == null) return;
    final mute = volume! > 0;
    if (mute) mutedFrom = volume;
    setState(() => volume = mute ? 0 : (mutedFrom ?? 40));
    widget.system.volume(mute ? null : (mutedFrom ?? 40), mute).then((v) {
      if (mounted && v != null) setState(() => volume = v);
    });
  }

  @override
  void dispose() {
    details?.cancel();
    lastBrightness = brightness;
    lastVolume = volume;
    lastNight = night;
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
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: Listener(
      // Keep the card open while a slider or button is held, even if the pointer slips outside.
      onPointerDown: (_) => widget.onHold(true),
      onPointerUp: (_) => widget.onHold(false),
      onPointerCancel: (_) => widget.onHold(false),
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          final i = pages.indexOf(page) + (event.scrollDelta.dy > 0 ? 1 : -1);
          if (i >= 0 && i < pages.length) open(pages[i]);
        }
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 11, 18, 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header(),
            const SizedBox(height: 8),
            Expanded(
              child: AnimatedSwitcher(
                duration: Motion.of(Motion.base),
                switchInCurve: Motion.easeOut,
                transitionBuilder: (c, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(position: Tween(begin: const Offset(0, .08), end: Offset.zero).animate(a), child: c),
                ),
                child: KeyedSubtree(
                  key: ValueKey(page),
                  child: switch (page) {
                    'music' => music(widget.system.media),
                    'focus' => focus(),
                    'controls' => controls(),
                    'hardware' => hardware(),
                    _ => today(),
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget header() {
    Widget go(String p, IconData icon, String tip) => IslandButton(icon: icon, tooltip: tip, active: page == p, onTap: () => open(p));
    return Row(
      children: [
        Container(width: 7, height: 7, decoration: const BoxDecoration(color: islandGreen, shape: BoxShape.circle)),
        const SizedBox(width: 7),
        const Text('Island Desk', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        const SizedBox(width: 10),
        ...[
          go('music', Icons.graphic_eq_rounded, 'Music'),
          go('today', Icons.checklist_rounded, 'Today'),
          go('focus', Icons.timer_outlined, 'Focus'),
          go('controls', Icons.tune_rounded, 'Volume and brightness'),
          go('hardware', Icons.memory_rounded, 'Hardware'),
          if (night != null) IslandButton(icon: Icons.nightlight_round, tooltip: 'Night Light', active: night!, onTap: toggleNight),
          IslandButton(icon: Icons.grid_view_rounded, tooltip: 'Open workspace', onTap: widget.onOpen),
          IslandButton(icon: Icons.settings_rounded, tooltip: 'Settings', onTap: () => widget.onOpenTab('Settings')),
          IslandButton(icon: Icons.close_rounded, tooltip: 'Close', onTap: widget.onClose),
        ].expand((b) => [b, const SizedBox(width: 5)]),
        Expanded(
          child: Text(timeLabel(widget.now), maxLines: 1, textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()])),
        ),
      ],
    );
  }

  Widget music(MediaState media) {
    String mmss(int ms) => '${ms ~/ 60000}:${(ms ~/ 1000 % 60).toString().padLeft(2, '0')}';
    final position = media.position(widget.now.millisecondsSinceEpoch);
    Widget placeholder() => Container(
      width: 48,
      height: 48,
      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [islandPurple, islandGreen])),
      child: const Icon(Icons.music_note_rounded, color: Color(0xff151a2e)),
    );
    if (!media.active) {
      return Row(children: [
        ClipRRect(borderRadius: BorderRadius.circular(8), child: placeholder()),
        const SizedBox(width: 12),
        const Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Nothing playing', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              Text('Play something in any app and it shows here.', style: TextStyle(fontSize: 12, color: islandMuted)),
            ],
          ),
        ),
      ]);
    }
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: media.art != null ? Image.memory(media.art!, width: 48, height: 48, fit: BoxFit.cover, gaplessPlayback: true) : placeholder(),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(media.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, height: 1.3, fontWeight: FontWeight.w700)),
                  if (media.artist.isNotEmpty)
                    Text(media.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, height: 1.35, color: islandMuted)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            IslandButton(icon: Icons.skip_previous_rounded, tooltip: 'Previous', onTap: () => widget.system.mediaCommand('previous')),
            const SizedBox(width: 6),
            IslandButton(icon: media.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, tooltip: media.playing ? 'Pause' : 'Play', onTap: () => widget.system.mediaCommand('toggle')),
            const SizedBox(width: 6),
            IslandButton(icon: Icons.skip_next_rounded, tooltip: 'Next', onTap: () => widget.system.mediaCommand('next')),
          ],
        ),
        SizedBox(
          height: 24,
          child: Row(
            children: [
              Text(mmss(position), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()])),
              const SizedBox(width: 10),
              Expanded(
                child: media.durationMs > 0
                    ? bar(position / media.durationMs)
                    : Text(media.playing ? '•  LIVE' : '•  PAUSED', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
              ),
              if (media.durationMs > 0) ...[
                const SizedBox(width: 10),
                Text(mmss(media.durationMs), style: const TextStyle(fontSize: 11, color: islandMuted, fontFeatures: [FontFeature.tabularFigures()])),
              ],
              const SizedBox(width: 12),
              MusicBars(playing: media.playing),
              if (media.app.isNotEmpty) ...[
                const SizedBox(width: 8),
                Container(
                  constraints: const BoxConstraints(maxWidth: 130),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(color: const Color(0xff20222c), borderRadius: BorderRadius.circular(9), border: Border.all(color: Colors.white.withValues(alpha: .16))),
                  child: Text(media.app, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget bar(double value) => ClipRRect(
    borderRadius: BorderRadius.circular(4),
    child: LinearProgressIndicator(value: value.clamp(0, 1), minHeight: 4, color: islandGreen, backgroundColor: Colors.white.withValues(alpha: .12)),
  );

  Widget today() {
    final store = widget.store, today = localDate(widget.now), weather = widget.weather;
    final pending = visibleTasks(store.rows('tasks'), 'all', today).where((t) => t['done'] != true).take(3).toList();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 190,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Text(fullDate(widget.now), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
              ),
              if (weather != null)
                tap(
                  Text('${weather.icon} ${weather.temp}°  ${weather.city}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: islandMuted)),
                  () => widget.onOpenTab('Settings'),
                  tooltip: 'Change city in Settings',
                ),
              if (app != null)
                tap(
                  Text('Working in ${app!.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: islandGreen)),
                  ForegroundApp.activate,
                  tooltip: 'Switch back to ${app!.name}',
                ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (pending.isEmpty)
                tap(const Text('Nothing pending. A clear day.', style: TextStyle(color: islandMuted, fontSize: 12.5)), () => widget.onOpenTab('Tasks')),
              for (final t in pending)
                SizedBox(
                  height: 27,
                  child: Row(
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(99),
                        onTap: () => toggleTask(t),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Container(
                            width: 13,
                            height: 13,
                            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: t['priority'] == 'high' ? Colors.red.shade300 : islandGreen, width: 1.6)),
                          ),
                        ),
                      ),
                      Expanded(
                        child: tap(
                          Row(children: [
                            Expanded(child: Text('${t['text']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                            if ('${t['due'] ?? ''}'.isNotEmpty)
                              Text('${t['due']}' == today ? 'Today' : dueLabel('${t['due']}'),
                                  style: TextStyle(color: '${t['due']}'.compareTo(today) < 0 ? Colors.red.shade300 : islandMuted, fontSize: 11)),
                          ]),
                          () => widget.onOpenTab('Tasks'),
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget focus() {
    final timer = widget.store.data['timer'] as Map<String, dynamic>;
    final running = timer['running'] == true, work = timer['phase'] == 'work';
    final left = timerRemaining(timer, widget.now.millisecondsSinceEpoch), total = phaseMs('${timer['phase']}', widget.store.settings);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          children: [
            Text(clockText(left), style: TextStyle(fontSize: 30, height: 1.1, fontWeight: FontWeight.w700, color: running ? islandGreen : Colors.white, fontFeatures: const [FontFeature.tabularFigures()])),
            const SizedBox(width: 10),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: tap(
                  Text(running ? (work ? 'Focusing' : 'On a break') : (work ? 'Focus ready' : 'Break ready'), style: const TextStyle(fontSize: 13, color: islandMuted)),
                  () => widget.onOpenTab('Focus'),
                  tooltip: 'Open Focus',
                ),
              ),
            ),
            IslandButton(size: 34, icon: running ? Icons.pause_rounded : Icons.play_arrow_rounded, tooltip: running ? 'Pause' : 'Start', active: running, onTap: widget.onFocusToggle),
            const SizedBox(width: 6),
            IslandButton(size: 34, icon: Icons.skip_next_rounded, tooltip: 'Skip to ${work ? 'break' : 'focus'}', onTap: widget.onFocusSkip),
          ],
        ),
        const SizedBox(height: 10),
        bar(total <= 0 ? 0 : 1 - left / total),
      ],
    );
  }

  Widget controls() => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      sliderRow(volume == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded, volume == 0 ? 'Unmute' : 'Mute', volume, toggleMute, setVolume, null),
      sliderRow(
        Icons.brightness_6_rounded,
        'Brightness',
        brightness,
        null,
        (v) => setState(() => brightness = v),
        (v) => widget.system.setBrightness(v).catchError(fail),
        unsupported: 'Use your monitor buttons',
      ),
      if (error.isNotEmpty) Text(error, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.red.shade300, fontSize: 11)),
    ],
  );

  Widget sliderRow(IconData icon, String tooltip, int? value, VoidCallback? onIcon, ValueChanged<int> onChanged, ValueChanged<int>? onEnd,
      {String unsupported = 'Not available'}) => SizedBox(
    height: 32,
    child: Row(
      children: [
        Tooltip(
          message: tooltip,
          child: InkWell(
            borderRadius: BorderRadius.circular(99),
            onTap: onIcon,
            child: Padding(padding: const EdgeInsets.all(5), child: Icon(icon, size: 17, color: Colors.white)),
          ),
        ),
        Expanded(
          child: value == null
              ? Padding(padding: const EdgeInsets.only(left: 12), child: Text(unsupported, style: const TextStyle(color: islandMuted, fontSize: 11)))
              : SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 5,
                    activeTrackColor: islandGreen,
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
        SizedBox(width: 34, child: Text(value == null ? '' : '$value', textAlign: TextAlign.right, style: const TextStyle(fontSize: 11, color: islandMuted, fontFeatures: [FontFeature.tabularFigures()]))),
      ],
    ),
  );


  Widget hardware() {
    final s = stats;
    if (s == null) return const Center(child: Text('Measuring…', style: TextStyle(color: islandMuted)));
    String speed(int? b) => b == null ? '–' : b > 1 << 20 ? '${(b / (1 << 20)).toStringAsFixed(1)} MB/s' : '${(b / 1024).round()} KB/s';
    Widget meter(String label, int? value) => Expanded(
      child: Row(children: [
        SizedBox(width: 36, child: Text(label, style: const TextStyle(fontSize: 12, color: islandMuted))),
        Expanded(child: bar((value ?? 0) / 100)),
        SizedBox(width: 42, child: Text(value == null ? '–' : '$value%', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontFeatures: [FontFeature.tabularFigures()]))),
      ]),
    );
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [meter('CPU', s.cpu), const SizedBox(width: 24), meter('RAM', s.ramTotal == 0 ? null : s.ramUsed * 100 ~/ s.ramTotal)]),
        Row(children: [meter('GPU', s.gpu), const SizedBox(width: 24), meter('Disk', s.disk)]),
        Text('Network   ↑ ${speed(s.up)}   ↓ ${speed(s.down)}', style: const TextStyle(fontSize: 12, color: islandMuted)),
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
                child: Icon(widget.kind == 'task' ? Icons.check_rounded : widget.kind == 'note' ? Icons.sticky_note_2_rounded : Icons.bolt_rounded, size: 15, color: widget.kind == 'task' ? clayMintInk : islandGreen),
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
                Clay(tone: ClayTone.selected, radius: 10, width: 30, height: 30, child: Icon(icon, size: 16, color: islandGreen)),
                const SizedBox(width: 10),
                Expanded(child: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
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
