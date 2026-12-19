# Island Desk Flutter workspace

**Decision (2026-12-19): Flutter is the main Island Desk app going forward.** New features are built here first. The Electron (Windows) and Capacitor (Android launcher) apps stay in service, receiving fixes only, until each phase below reaches parity. Then the old app for that platform is retired.

## Migration phases

| Phase | Scope | Status |
|---|---|---|
| 1 | Workspace parity: tasks with priority, due date, Today/All/Completed, repeat, edit, delete with Undo; notes delete with Undo | Done in 0.11.0 |
| 2 | Shared data: open the live `island-desk.json` (not a copy) with a single-writer lock, so both apps can't overwrite each other during the switch-over | Done in 0.12.0 |
| 3 | Reminders and notifications: Windows notifications for task reminders (one-off and weekday) and focus sessions; Android alarms and the ringing screen | Windows done in 0.12.0 · Android on hold (mobile paused) |
| 4 | Phone sync: the pairing code/QR and the local-network sync protocol (`shared/sync.ts`, `shared/actions.ts`) ported to Dart | On hold (mobile paused); the Electron app still serves the phone |
| 5 | Windows island: pill at the top edge, hover preview, folding on blur/Esc, tray, global shortcuts, quick capture, launch at startup, single instance | Done in 0.12.0 |
| 6 | Windows extras: now playing, hardware monitor, brightness, volume, Night Light, battery, weather, sticky notes on the desktop; focus blur | Done in 0.13.0 except focus blur |
| 7 | Android home screen: launcher role, app drawer, Wi-Fi status | On hold (mobile paused) |
| 8 | Retire Electron and Capacitor; Flutter takes over the `studio.islanddesk` IDs and installer | Windows installer ready in 0.13.0 (`npm run flutter:installer`) · waiting on focus blur and phone sync |

Windows and Android share `lib/`. Start on **Translate** so Arabic/English translation is visible immediately. Wide windows use a navigation rail; narrow windows use a drawer. Text direction follows the selected language, and drafts survive navigation without being written to disk.

## Build and verify

Use Flutter 3.50 / Dart 3.14. From the repository's Island Desk directory:

```powershell
npm run flutter:check
npm run flutter:windows
npm run flutter:android
npm run mobile:save
```

The scripts use `FLUTTER_ROOT` when supplied, an ignored local `.qa/flutter-sdk` when present, or Flutter on PATH. Windows needs Visual Studio's Desktop development with C++ workload. Android needs the Android SDK and a compatible JDK. This project uses built-in Flutter platform channels rather than third-party native plugins.

Windows output: `flutter_app/build/windows/x64/runner/Release/`. Keep the executable, DLLs and `data/` folder together. Android debug-preview output is saved by `mobile:save` with its SHA-256 and manifest. Signing material, SDKs and generated outputs are never committed.

## How the Windows island works

- The native window (`windows/runner/flutter_window.cpp`) is borderless, has no taskbar button and is resized per mode: a 360×52 pill, a 420×330 hover preview, the 1000×720 workspace and a quick-capture box. Because the window is only as big as the island, clicks elsewhere go straight to other apps; no click-through polling is needed.
- The same file owns the tray icon and menu, global shortcuts (`RegisterHotKey`), notifications (tray balloons, shown as Windows notifications) and the per-user Run key for launch at startup. Dart talks to it over the `islanddesk/platform` channel (`lib/desktop.dart`).
- Music, GPU/network and volume reuse the desktop app's PowerShell helpers, bundled in `assets/windows/`. Brightness, Night Light and battery use the same commands as the desktop app.
- Sticky notes are plain native windows (class `IslandDeskSticky`) created by the same file: a drag bar with the note title and a × that sends the note back, an edit box for the text, and resizable edges. Position and size are saved in DIPs in the note's `sticky` field, the same as the Electron app, and a note whose monitor is gone reopens on a visible screen.
- Only one app writes the workspace. Both apps check `%APPDATA%\Island Desk\island-desk.lock`; a lock left by a process that has ended is taken over.

## Installer

`npm run flutter:installer` builds the Windows release and packs it with NSIS into `release/Island-Desk-Setup-<version>.exe` (plus a `.sha256`). It uses `MAKENSIS`, NSIS on PATH or in Program Files, or the copy electron-builder downloads. The installer is per-user (no admin), installs to `%LOCALAPPDATA%\Programs\Island Desk Flutter`, adds Start menu and desktop shortcuts and an Apps & features entry, and closes a running copy first. Uninstalling removes the program and its startup entry but keeps the workspace. Silent install: `Island-Desk-Setup-<version>.exe /S`. The installer is unsigned, so SmartScreen warns on first run.

## Data and scope

The Windows preview writes `%APPDATA%/Island Desk Flutter/workspace.json`. If it has no workspace, it reads a copy of `%APPDATA%/Island Desk/island-desk.json`; subsequent edits affect only the preview's file. Android uses its own private files directory and separate application ID. Notes, tasks, history, website shortcuts and timer state are local; translation is the only online tool in this preview and uses MyMemory on explicit submission. No shared profile or automatic Wi-Fi sync is claimed.

The Electron app remains the operational Windows island, and the existing Capacitor app remains the full Android launcher. Native integrations still to port include click-through/blur, floating sticky windows, tray/global shortcuts, system media and hardware, phone pairing/sync, Android alarms, notifications and launcher/app-drawer behavior. The Flutter preview offers a topmost foldable Windows window and the shared workspace, rather than claiming full feature parity.
