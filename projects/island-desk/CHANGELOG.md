# Changelog

## 0.27.0

- Opening and closing the workspace and quick capture is now the same smooth motion as hover: the island grows around them inside one see-through window, instead of the window changing size.
- While it moves, the workspace is drawn as a picture of itself, which halves the work per frame.
- The workspace stays ready while folded, so it opens at once and keeps unsaved drafts such as a translation.
- New app icon in the island's style, with more sizes so it stays sharp in the tray and taskbar.

## 0.26.0

- The tray menu matches the island: navy-to-teal with the purple-green edge, icons, and a green highlight. Arrow keys, Enter and Esc work as before, and the standard Windows menu is still used when a screen reader is running.

## 0.25.0

- Much smoother hover: the island now grows and shrinks inside a fixed see-through window, drawn on every screen refresh by one spring, instead of resizing the window. It can reverse midway without a jump.
- The pill's edge is smooth instead of stepped, and slow Windows queries wait until the card has opened.

## 0.24.0

- Sticky notes match the island: navy notes with light text, a tinted title bar, round dark buttons and a coloured window edge. The five colours stay as accents, and saved notes keep their colour.

## 0.23.0

- The workspace and quick capture match the hover card: navy-to-teal background, purple-green window edge, dark round buttons, and green for actions and selections.
- Buttons and menus use the same font as the rest of the app.
- Tasks and Tools no longer overflow on narrow screens.

## 0.22.0

- The pill is smaller (240x36) and shows only the time, the day and the battery.
- The hover card is a wide, short navy-to-teal panel with a purple-green rim. Round buttons switch between music, today, focus, volume/brightness and hardware, plus Night Light, workspace, settings and close.
- The island grows and shrinks with a smooth ease in and out, and one hover area covers both sizes.

## 0.21.0

- Island pill is pure black.
- Volume slider and mute now use native Windows Core Audio instead of a PowerShell script: instant, reliable, and mute is a real mute.

## 0.20.0

- Island pill is smaller (300x38) with smaller text, and the glass is a deep near-black tint with a softer rim.

## Unreleased

- Flutter 0.19.0: sticky notes have a pin button. Filled pin = the note stays above other windows; click it to let the note sit with your other windows instead. Each note remembers its choice.
- Sticky notes come in five pastel clay papers (lilac, mint, peach, sky, lemon) with dark ink for easy reading. The dot in the title bar shows the next colour; click it to switch. Clearer title text, larger body text with more breathing room, and white hover highlights on the title-bar buttons.
- The desktop app keeps a note's colour and pin choice when it saves the shared file.
- Fixed the tray tooltip's "·" showing as garbled text.

- Flutter 0.18.0: the first hover page shows everything at once: time and full date, weather and battery, a focus strip with live progress (start/pause and skip), "Working in" the app you were using (click to switch back), what's playing (play/pause), your next three tasks (tick to complete, click to open Tasks), and quick controls: volume (with mute), brightness and Night Light. The separate Controls page is gone.
- Volume control fixed: it now changes while you drag (not only on release), loads with the card, and the card stays open while you hold a slider even if the pointer slips outside.
- Everything in the card is clickable: time and date open the workspace, weather opens Settings, battery opens Hardware, focus opens Focus.
- Desktop sticky notes stay on top, so they no longer disappear behind other windows when you click elsewhere.

- Flutter 0.17.0: the island is liquid glass, like iOS: a see-through pill with a bright rim, a lens sheen along the top and a soft light that follows the pointer. Corners are truly rounded; the desktop shows through.
- Hovering the island morphs it smoothly: the pill grows into the card with a slight springy overshoot and shrinks back the same way, while the content fades across. The card has animated page dots, sliding pages and glass buttons.
- Settings are clay: grouped cards (Island, Shortcuts, Your data, Alerts and motion, Focus lengths, Weather) in two columns, clay switches with a springy knob, round steppers, and a new Reduce motion switch.
- Quick capture is clay too.

- Flutter 0.16.0: Shortcuts are clay tiles with a coloured letter badge, the site's address, hover lift and a remove button (with Undo); empty state and an Add website button in mint.
- Translate is clay: language pills that slide when swapped, a spinning mint swap button, source and translation cards, and a mint Translate button.
- Desktop sticky notes match the app (plum body, lilac title bar) and move smoothly: they fade and rise in when placed, fade out when closed, turn slightly see-through while dragged, and the × lights up on hover. Painting is double-buffered, so resizing doesn't flicker.

- Flutter 0.15.0 goes claymorphic, like the old desktop app: soft purple clay surfaces with raised edges and shadows, lilac selected pills, mint action buttons, and a sliding tab highlight.
- Focus page matches the old version: Focus/Short break switch, a glowing progress ring with a rolling countdown, round reset/start/skip buttons, length steppers and session dots.
- Tools page matches the old version: Convert (units with an animated swap), Dates (days between, shift by days) and Text (case changes, counts, copy).
- Motion everywhere: pages slide and fade between tabs, list rows rise in, buttons lift on hover and squeeze on press, the calculator answer pops in. Reduced motion (Settings or Windows) turns it off.

- Flutter 0.14.0 looks like the desktop island again: near-black panels, the islanddesk top bar with battery and clock, date and page title, the rounded tab bar (Notes, Tasks, Calculator, Focus, Tools, Shortcuts, Translate, Settings; Ctrl+1–8) and the save-status footer.
- Calculator matches the desktop version: expression and large answer, a 4×5 keypad (AC, brackets, operators, %, mint =), typing and Enter, and a Recent calculations column with copy, reuse and Clear (with Undo). History keeps 200 entries.
- Notes are two panes again: list with search, pinned first, and an editor that saves as you type, with pin, desktop sticky and delete (Undo) buttons. Narrow windows show list, then editor.
- Tasks use the desktop list style: count pill, Today / All tasks / Completed, one capture card with priority, repeat and due date, and lined rows with priority dots, repeat/reminder icons and due dates.

- Flutter 0.13.0: sticky notes on the desktop. Use the note icon in Notes to put a note on the desktop; drag its bar to move it, drag an edge to resize, type in it directly, and press × to send it back. Position, size and text are saved, and a note on an unplugged monitor reopens on a visible screen.
- Windows installer for the Flutter app: `npm run flutter:installer` makes `release/Island-Desk-Setup-<version>.exe`. Per-user, no admin, Start menu and desktop shortcuts, clean uninstall that keeps your notes and tasks.

- Flutter 0.12.0 on Windows is the island: a pill at the top of the screen with time, weather, battery, focus countdown or now playing; a hover preview with today's tasks, music controls, hardware monitor, brightness, volume and Night Light; the full workspace on click; Esc or clicking away folds it.
- Flutter adds the tray icon and menu, global shortcuts (Ctrl+Shift+Space, Ctrl+Alt+Space/N/T quick capture), Windows notifications for reminders and focus sessions, launch at startup, a Settings section, and reminder editing with weekday repeats.
- Flutter and the Electron app now share one workspace file, `%APPDATA%\Island Desk\island-desk.json`. A lock lets only one of them open it at a time; notes and tasks from the earlier Flutter preview are brought over on first run.
- The Focus timer in Flutter follows the desktop rules: your session lengths, long breaks and a session count.

- **Flutter is now the main app.** Migration phases are listed in `flutter_app/MIGRATION.md`; Electron and Capacitor get fixes only until each phase reaches parity.
- Flutter 0.11.0: tasks gain priority, due dates, Today/All/Completed views, editing, repeating (daily, weekdays, weekly, monthly, same rules as desktop) and Undo on delete.

- Deleting a note, task or shortcut shows an **Undo** button in the message for a few seconds. Undo brings the item back without touching edits made since.
- Tasks can repeat daily, on weekdays, weekly or monthly. Completing one moves it to its next date (never into the past) and moves a one-off reminder with it. Works the same when ticked on the phone, and repeats are kept in backups.

## 0.9.4 (2026-12-19)

Collects the changes released as 0.9.1–0.9.4, which were not written up separately.

- Windows island and expanded header now show the actual battery percentage with charging, plugged-in/full and low-battery states. Battery reads are read-only, run without a console window and hide gracefully when Windows reports no battery.

- Refined Windows colors with blue-charcoal surfaces, softer mint/lavender accents, clearer secondary text and a quieter shadow. Light appearance keeps dark readable ink and stronger surface borders.
- Updated typography to locally installed Windows text/display fonts, clearer headings, Arabic-friendly text spacing and stable numeric timer alignment. No font download or additional dependency is required.

- Added a shared Flutter 3.50 Windows/Android workspace preview, opening on Translate. Includes local notes/tasks, calculator/history, focus, text tools, shortcuts and adaptive rail/drawer layouts.
- Added small native platform channels for the Windows topmost/foldable window and Android private storage/browser opening. Existing app data is imported as a copy on Windows, and the Android preview uses a separate application ID.
- Flutter analysis, five domain/widget tests, live sample translations in both directions, and Windows release/Android debug builds verified. Android outputs are saved with checksums/manifests by `mobile:save` and kept out of Git.
- Desktop packaging excludes Capacitor's Android build directories. The full Electron/Capacitor native integrations remain available during migration; see `flutter_app/MIGRATION.md`.

- Added a desktop Translate section (Ctrl+7) for Arabic ↔ English, English-to-Arabic by default, language swapping, right-to-left Arabic, copy and Ctrl+Enter submission. Choosing either language automatically sets the other side.
- Online translation uses MyMemory only after explicit submission, with a visible provider notice, a 3,000-character input limit, UTF-8-safe request splitting, cancellation, recoverable offline/quota errors and no saved translation history.
- Drafts and results remain available across workspace tabs. Existing Notes–Shortcuts keyboard shortcuts are preserved.

## 0.9.0 (2026-11-08)

**Motion**
- One shared set of motion settings (spring, ease, durations) used everywhere.
- Workspace tabs and island pages slide in the direction you move; going back reverses it.
- The workspace unfolds from the top edge; messages and confirmations spring in and leave quickly.
- Press feedback on buttons, a gentle lift on cards when hovered, smooth expand and collapse.
- Timer digits roll as they change, the waveform moves only while the timer runs, progress bars glide.
- A brief mint glow when a task, note or calculation is added, or the timer starts.
- Everything respects Gentler motion in Settings and the Windows reduced-motion setting.

## 0.8.0 (2026-11-08)

**New**
- The island hangs from the top edge of the screen like a notch, with curved corners that blend into the edge.
- Pages in the hover island, switched with the mouse wheel or the dots: Music, Today and Hardware monitor.
- Music player tinted with the album art colour: app badge, title, artist and album, wave bars, progress with time remaining, round accent buttons.
- Hardware monitor: CPU, RAM, GPU, disk and network up/down, measured only while the page is open.
- Compact pill shows time, weather and a status dot (green when your phone is connected). Weather from Open-Meteo; set the city in Settings.

## 0.7.0 (2026-11-08)

**New**
- Automatic Wi-Fi pairing: on the same Wi-Fi the phone finds Island Desk and asks to connect; the computer shows Allow / Don't allow. No QR code or typing.
- Phone notifications on the desktop: a paired phone forwards its notifications; they appear in the island's hover preview.
- Live island: the pill grows briefly to announce a new song, a phone notification, a finished focus session, a task reminder or a phone connecting.
- Phone companion is on by default for new installs.

**Fixed**
- Focus blur only appeared the first time; it now appears every time.
- Mail card disappeared after a launcher update; it now reconnects to notifications.
- Launcher calculator keypad order and missing display in landscape.
- Empty count badges on launcher cards.

## 0.6.0 (2026-11-08)

**New**
- Island Launcher home: a modern clock (blinking colon, seconds line, date and alarm chips) next to a scrolling feed.
- Mail on the home screen: new email notifications (Gmail, Huawei Email, Outlook and others) after allowing Notification access. Tap to open, x to dismiss, or switch to all notifications.
- Football news from BBC Sport, refreshed every 15 minutes; tap a story to read it in the browser.
- The system-apps rail is gone: phone apps and your apps share the swipe-right drawer, in separate sections.
- Automatic Wi-Fi discovery: the desktop announces itself while Phone companion is on, and a paired phone follows it if its address changes.

## 0.5.0 (2026-11-07)

**New (Island Launcher)**
- Always landscape: the launcher and its alarm screen stay in landscape (either way up), with a two-column home: clock, date and next alarm on the left, tasks and pinned notes on the right.
- Alarms: one-time or repeating, labels, vibration, snooze length, and a Test button. They ring at alarm volume with a full-screen Snooze/Stop screen over the lock screen, work with the app closed, and re-arm after a restart or a time change.
- Clock tab with Alarms and Focus; the next alarm shows on Home; optional Keep screen on for a bedside clock.
- Pairing with the computer moved into the island pill menu.

## 0.4.0 — 2026-11-07

**New**
- **Island Launcher for Android:** an app that replaces the phone's home screen. Portrait home with the island pill, a large clock, today's tasks and pinned notes, and the phone's system apps in a rail on the right. A separate **My apps** window lists the apps you installed, with search. Notes, tasks, focus timer and calculator work on the phone alone and sync with the desktop when paired; changes made offline wait on the phone and sync later.
- Pair the launcher by opening the desktop's QR code on the phone and tapping "Open in Island Launcher", or over a USB cable.

**Changed**
- The desktop companion keeps the IDs the phone gives new notes and tasks, so offline edits never duplicate.

## 0.3.0 — 2026-11-07

**New**
- **Phone companion:** turn it on in Settings and scan the QR code. Your phone becomes a full-screen clock (it keeps the screen on), with notes, checklists, tasks with a Today view, the focus timer, a calculator and now-playing controls, all synced live with the desktop over your Wi-Fi. No app store, no account, and nothing leaves your network. Add it to your home screen to open it like an app.

**Fixed**
- Changing any setting failed if another app already held the global shortcut.

## 0.2.0 — 2026-11-07

**New**
- **Now playing:** music from Spotify, browsers, Media Player and other apps appears in the island with album art, title and moving bars. Hover for a player card with progress and previous / play-pause / next controls.
- **Sticky notes on the desktop:** drag a note out of the island and drop it anywhere. Move, resize and edit it there; its position is remembered.
- **Focus blur:** while you use the island or a sticky note, the rest of the screen goes softly out of focus.
- **Richer hover preview:** large clock, pending tasks with due and overdue labels, a screen brightness slider and a Night Light toggle.

**Fixed**
- Clicking the island could hide it behind the background layer.
- Typing didn't reach the island until it was clicked twice; the calculator now takes keys as soon as its tab opens.
- The hover blur no longer flickers or lags.
- The brightness slider shows instantly instead of after a second.
- Installer file names and the app icon.

## 0.1.0

First version: notes, tasks, calculator, focus timer, quick tools, shortcuts, tray icon, global shortcut, backups.
