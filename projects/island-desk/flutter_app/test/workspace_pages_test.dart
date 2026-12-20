import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:island_desk_flutter/clay_theme.dart';
import 'package:island_desk_flutter/main.dart';
import 'package:island_desk_flutter/workspace_store.dart';

/// Opens every workspace page with data in it. Set ISLAND_SHOTS to a folder to save pictures.
void main() {
  final shots = Platform.environment['ISLAND_SHOTS'];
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

  for (final width in [1000.0, 360.0]) {
    testWidgets('every page lays out cleanly at $width', (tester) async {
      tester.view.physicalSize = Size(width, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = WorkspaceStore(WorkspaceStore.empty());
      final at = DateTime.now().millisecondsSinceEpoch;
      store.setRows('notes', [
        {'id': 'a', 'title': 'Ideas for the store', 'body': 'Weekend offers\nNew shelf labels', 'pinned': true, 'checklist': false, 'updatedAt': at},
        {'id': 'b', 'title': 'Meeting notes', 'body': 'Call back on Monday', 'pinned': false, 'checklist': false, 'updatedAt': at},
      ]);
      store.setRows('tasks', [
        {'id': 't1', 'text': 'Send the report', 'priority': 'high', 'due': '2026-01-01', 'reminderAt': '', 'notified': false, 'done': false, 'createdAt': at},
        {'id': 't2', 'text': 'Book flights', 'priority': 'medium', 'due': '', 'reminderAt': '', 'notified': false, 'done': true, 'createdAt': at},
      ]);
      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(key: key, child: IslandRim(child: IslandDesk(store: store, desktop: false))));
      await tester.pumpAndSettle();
      for (final page in ['Notes', 'Tasks', 'Calculator', 'Focus', 'Tools', 'Shortcuts', 'Translate', 'Settings']) {
        await tester.ensureVisible(find.text(page).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text(page).first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: page);
        if (shots != null) {
          await tester.runAsync(() async {
            final image = await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
            final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
            await File('$shots/page-${width.toInt()}-$page.png').writeAsBytes(bytes!.buffer.asUint8List());
          });
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
      store.dispose();
    });
  }
}
