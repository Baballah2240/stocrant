import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:island_desk_flutter/clay_theme.dart';
import 'package:island_desk_flutter/island.dart';
import 'package:island_desk_flutter/windows_system.dart';
import 'package:island_desk_flutter/workspace_store.dart';

class FakeSystem extends WindowsSystem {
  final commands = <String>[];
  int level = 60;
  bool muted = false;
  @override
  Future<int?> volume([int? level, bool? mute]) async {
    if (level != null) this.level = level;
    if (mute != null) muted = mute;
    return muted ? 0 : this.level;
  }

  @override
  Future<int?> brightness() async => 70;
  @override
  Future<bool?> nightLight() async => false;
  @override
  void watchStats(bool on, void Function(Stats) onStats) {
    if (on) onStats(const Stats(23, 8 << 30, 16 << 30, 61, 12, 20480, 3 << 20));
  }

  @override
  void mediaCommand(String command) => commands.add(command);
}

void main() {
  setUpAll(() async {
    for (final (env, families) in [
      ('ISLAND_FONT_FILE', ['Roboto', 'Segoe UI', 'Segoe UI Variable Display']),
      ('ISLAND_ICON_FILE', ['MaterialIcons']),
    ]) {
      final path = Platform.environment[env];
      if (path == null) continue;
      final bytes = ByteData.sublistView(await File(path).readAsBytes());
      for (final family in families) {
        await (FontLoader(family)..addFont(Future.value(bytes))).load();
      }
    }
  });

  final now = DateTime(2026, 12, 30, 22, 59); // the widest labels

  /// Set ISLAND_SHOTS to a folder to save what each state looks like.
  Future<void> shot(WidgetTester tester, String name) async {
    expect(tester.takeException(), isNull, reason: name);
    final dir = Platform.environment['ISLAND_SHOTS'];
    if (dir == null) return;
    await tester.runAsync(() async {
      final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
      final bytes = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
      await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  Widget frame(double width, double height, bool open, Widget child) => MaterialApp(
    theme: clayTheme,
    home: Center(
      child: RepaintBoundary(
        key: const Key('shot'),
        child: SizedBox(width: width, height: height, child: LiquidGlass(radius: 28, open: open ? 1 : 0, child: child)),
      ),
    ),
  );

  testWidgets('pill shows only time, day and battery', (tester) async {
    await tester.pumpWidget(frame(240, 36, false, CompactIsland(now: now, battery: const Battery(100, true, true), onOpen: () {})));
    await tester.pumpAndSettle();
    expect(tester.widgetList<Text>(find.byType(Text)).map((t) => t.data), ['10:59 PM', 'Wed, Dec 30', '⚡100%']);
    await shot(tester, 'pill');
  });

  testWidgets('the island grows on hover, can reverse midway without a jump, and reports when closed', (tester) async {
    var open = false, closed = 0;
    late StateSetter update;
    await tester.pumpWidget(MaterialApp(
      theme: clayTheme,
      home: StatefulBuilder(builder: (context, setState) {
        update = setState;
        return IslandShell(
          open: open,
          onHover: (inside) => setState(() => open = inside),
          onClosed: () => closed++,
          pill: const Text('pill'),
          card: (_) => const Text('card'),
        );
      }),
    ));
    double width() => tester.getSize(find.byType(LiquidGlass)).width;
    expect(width(), 240);
    expect(find.text('card'), findsNothing);
    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 400));
    await mouse.moveTo(const Offset(400, 18));
    await tester.pump();
    var last = width(), biggest = 0.0;
    void step() {
      biggest = biggest > (width() - last).abs() ? biggest : (width() - last).abs();
      last = width();
    }

    for (var i = 0; i < 9; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      step();
    }
    expect(last, inExclusiveRange(300, 530));
    await mouse.moveTo(const Offset(10, 400)); // leave halfway
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      step();
    }
    expect(biggest, lessThan(40)); // no jump in any frame
    await tester.pumpAndSettle();
    expect(width(), 240);
    expect(closed, 1);
    expect(find.text('card'), findsNothing);
    update(() => open = true);
    await tester.pumpAndSettle();
    expect(width(), 540);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hover card pages fit and their controls work', (tester) async {
    final system = FakeSystem()
      ..media = MediaState(active: true, title: 'A quiet moment with quite a long title that has to be cut', artist: 'Demo artist', app: 'Media Player', positionMs: 84000, durationMs: 200000, updatedAt: now.millisecondsSinceEpoch);
    final store = WorkspaceStore(WorkspaceStore.empty());
    store.setRows('tasks', [
      for (final text in ['Call the supplier', 'Send the report to the team', 'Book flights', 'Fourth'])
        {'id': text, 'text': text, 'priority': 'high', 'due': '2026-12-30', 'done': false, 'createdAt': 1},
    ]);
    var closed = false, focus = false;
    final opened = <String>[];
    await tester.pumpWidget(frame(540, 152, true, PreviewIsland(
      now: now,
      store: store,
      system: system,
      weather: const Weather(17, 0, false, 'Doha'),
      onHold: (_) {},
      onClose: () => closed = true,
      onOpen: () => opened.add('workspace'),
      onOpenTab: opened.add,
      onFocusToggle: () => focus = true,
      onFocusSkip: () {},
    )));
    await tester.pumpAndSettle();
    await shot(tester, 'music');
    await tester.tap(find.byIcon(Icons.skip_next_rounded));
    expect(system.commands, ['next']);

    for (final (icon, name) in [
      (Icons.checklist_rounded, 'today'),
      (Icons.timer_outlined, 'focus'),
      (Icons.tune_rounded, 'controls'),
      (Icons.memory_rounded, 'hardware'),
    ]) {
      await tester.tap(find.byIcon(icon));
      await tester.pumpAndSettle();
      await shot(tester, name);
      if (name == 'focus') {
        await tester.tap(find.byIcon(Icons.play_arrow_rounded));
        expect(focus, isTrue);
      }
      if (name == 'controls') {
        await tester.drag(find.byType(Slider).first, const Offset(80, 0));
        await tester.pumpAndSettle();
        expect(system.level, greaterThan(60));
        await tester.tap(find.byIcon(Icons.volume_up_rounded));
        await tester.pumpAndSettle();
        expect(system.muted, isTrue);
        await tester.tap(find.byIcon(Icons.volume_off_rounded));
        await tester.pumpAndSettle();
        expect(system.muted, isFalse);
      }
    }
    await tester.tap(find.byIcon(Icons.settings_rounded));
    await tester.tap(find.byIcon(Icons.close_rounded));
    expect(opened, ['Settings']);
    expect(closed, isTrue);

    system.media = const MediaState();
    await tester.tap(find.byIcon(Icons.graphic_eq_rounded));
    await tester.pumpAndSettle();
    await shot(tester, 'nothing');
  });
}
