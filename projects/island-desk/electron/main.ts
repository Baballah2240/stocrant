import { randomUUID } from "node:crypto";
import { translateText } from "../shared/translation.js";
import { app, BrowserWindow, desktopCapturer, Menu, Tray, nativeImage, ipcMain, screen, globalShortcut, dialog, Notification, shell, powerMonitor, clipboard, type IpcMainInvokeEvent } from "electron";
import { existsSync, readFileSync, writeFileSync, mkdirSync, renameSync, copyFileSync, statSync, unlinkSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { advanceTimer, defaults, duration, insideRoundedRect, timerAction, validateStore, type Store, type Settings, type Mode, type Shortcut, type Snapshot } from "../shared/model.js";
import { applyPhoneTimer } from "../shared/sync.js";
import { fitSticky } from "../shared/bounds.js";
import { startCompanion, stopCompanion, companionChanged, companionInfo, resetToken } from "./companion.js";
import { watchStats, stopStats } from "./stats.js";
import { fetchWeather } from "./weather.js";
import { startMedia, stopMedia, mediaCommand, media } from "./media.js";
import { spotlight, resetOverlays, prepareOverlays } from "./dim.js";
import { getBattery, getBrightness, setBrightness, getNightLight, setNightLight, getWifiStatus, chromeSearch, getVolume, setVolume } from "./system.js";
import { reminderOccurrence, sameReminder } from "../shared/reminders.js";
import { notificationStatus, watchWindowsNotifications } from "./notifications.js";
import type { CaptureKind, ContentPatch, DesktopEvent, PhoneFeed, PhoneItem, Weather } from "../shared/bridge.js";

const here = dirname(fileURLToPath(import.meta.url));
const testing = Boolean(process.env.ISLAND_DESK_TEST_DIR);
const floatingLevel = process.platform === "win32" ? "screen-saver" : "floating";
let translationController: AbortController | null = null;
if (testing) app.setPath("userData", resolve(process.env.ISLAND_DESK_TEST_DIR!));
app.setAppUserModelId("studio.islanddesk.desktop");
let window: BrowserWindow, tray: Tray, store: Store = defaults(), mode: Mode = "compact", quitting = false, saveTimer: ReturnType<typeof setTimeout> | undefined, hitTimer: ReturnType<typeof setInterval>;
let rect = { x: 0, y: 0, width: 0, height: 0, radius: 30 }, ignoring = true, modalDepth = 0, pendingCollapse = false;
let previewFocused = false;
let dimWanted = false, dimShown = false, dimChangedAt = 0;
let dataFile = "", currentShortcut = "", trayTimer: ReturnType<typeof setInterval>;
const stickies = new Map<string, BrowserWindow>();
const emit = (event: DesktopEvent) => { if (event.type !== "error") companionChanged(); for (const target of [window, ...stickies.values()]) if (target && !target.isDestroyed()) target.webContents.send("desktop-event", event); };

function readData() {
  dataFile = join(app.getPath("userData"), "island-desk.json");
  mkdirSync(dirname(dataFile), { recursive: true });
  if (!existsSync(dataFile)) return;
  try { store = validateStore(JSON.parse(readFileSync(dataFile, "utf8"))); }
  catch {
    const preserved = dataFile + ".unreadable-" + Date.now(); copyFileSync(dataFile, preserved);
    dialog.showErrorBox("Island Desk recovered safely", `Your previous data could not be read. It was preserved at:\n${preserved}\n\nA fresh workspace will open. You can restore an exported backup in Settings.`);
  }
}
/** One app at a time writes the workspace. The Flutter app checks the same lock file. */
let lockFile = "";
function claimLock() {
  lockFile = join(app.getPath("userData"), "island-desk.lock");
  try {
    const held = JSON.parse(readFileSync(lockFile, "utf8"));
    if (held.app !== "electron" && Number.isInteger(held.pid) && held.pid !== process.pid) { process.kill(held.pid, 0); return false; }
  } catch { /* no lock, unreadable lock, or its process has ended */ }
  mkdirSync(dirname(lockFile), { recursive: true });
  writeFileSync(lockFile, JSON.stringify({ app: "electron", pid: process.pid }));
  return true;
}
function releaseLock() {
  try { if (lockFile && JSON.parse(readFileSync(lockFile, "utf8")).pid === process.pid) unlinkSync(lockFile); } catch { /* already gone */ }
}
function flush() {
  if (saveTimer) { clearTimeout(saveTimer); saveTimer = undefined; }
  const temporary = dataFile + ".tmp";
  writeFileSync(temporary, JSON.stringify(store, null, 2), "utf8");
  renameSync(temporary, dataFile);
  emit({ type: "saved" });
}
function save(immediate = false) {
  if (saveTimer) clearTimeout(saveTimer);
  if (immediate) return flush();
  saveTimer = setTimeout(() => { try { flush(); } catch { emit({ type: "error", message: "Could not save to disk. Export a backup and check disk space or folder permissions." }); } }, 150);
}
function snapshot(): Snapshot {
  const primary = screen.getPrimaryDisplay().id;
  return { store, displays: screen.getAllDisplays().map(display => ({ id: display.id, label: display.label || `Display ${display.id}`, primary: display.id === primary, width: display.workArea.width, height: display.workArea.height })), dataPath: dirname(dataFile), startupSupported: process.platform === "win32" && app.isPackaged, version: app.getVersion() };
}
function position() {
  const display = screen.getAllDisplays().find(display => display.id === store.settings.displayId) || screen.getPrimaryDisplay();
  const area = display.workArea, width = Math.min(1100, area.width), y = area.y + Math.min(Math.round(store.settings.offsetY), Math.max(0, area.height - 160));
  const x = Math.round(Math.max(area.x, Math.min(area.x + area.width - width, area.x + (area.width - width) / 2 + store.settings.offsetX)));
  window.setBounds({ x, y, width, height: Math.min(820, area.y + area.height - y) });
  window.setAlwaysOnTop(store.settings.alwaysOnTop, floatingLevel);
}
let captureReturn: "expanded" | "compact" | "hidden" | undefined;
let hideFade: ReturnType<typeof setInterval> | undefined;let hiding=false;let restoringTop=false;
function hideIsland(){
 if(hideFade)return;captureReturn=undefined;hiding=true;dimWanted=false;dimShown=false;spotlight(false,[],store.settings.reducedMotion);
 if(store.settings.reducedMotion){window.hide();trayMenu();return;}
 const start=Date.now();hideFade=setInterval(()=>{if(window.isDestroyed()){clearInterval(hideFade);hideFade=undefined;return;}const progress=Math.min(1,(Date.now()-start)/180);window.setOpacity(1-progress*progress);if(progress===1){clearInterval(hideFade);hideFade=undefined;window.hide();window.setOpacity(1);trayMenu();}},16);
}
function setMode(next: Mode) {
  hiding=false;if(hideFade){clearInterval(hideFade);hideFade=undefined;}window.setOpacity(1);
  if (next !== "expanded") captureReturn = undefined;
  mode = next; pendingCollapse = false; previewFocused = false;
  if (!window.isVisible()) window.showInactive();
  emit({ type: "mode", mode });
  if (mode === "expanded") { window.show(); window.focus(); app.focus({ steal: true }); window.webContents.focus(); }
  // The island stays focusable: a click on it activates the window, so typing works immediately.
  // Changing focusability can drop the topmost flag on Windows; restore it and stay above the blur.
  if (store.settings.alwaysOnTop || mode === "expanded") window.moveTop(); if (store.settings.alwaysOnTop) window.setAlwaysOnTop(true, floatingLevel);
}
function toggle() { if (mode === "expanded" && window.isVisible()) setMode("compact"); else { window.setFocusable(true); setMode("expanded"); } }
function registerShortcut(accelerator: string) {
  if (accelerator === currentShortcut) return;
  let registered = false;
  try { registered = globalShortcut.register(accelerator, toggle); } catch { /* Return a clear validation error. */ }
  if (!registered) throw Error("That shortcut is invalid or already used by another app. Try another combination.");
  if (currentShortcut) globalShortcut.unregister(currentShortcut);
  currentShortcut = accelerator;
}
function quickCapture(kind: CaptureKind) {
  captureReturn ??= !window.isVisible() ? "hidden" : mode === "expanded" ? "expanded" : "compact";
  window.setFocusable(true);
  setMode("expanded");
  emit({ type: "capture", kind });
}
function finishCapture() {
  const target = captureReturn;
  captureReturn = undefined;
  if (!target || target === "expanded") return;
  window.hide();
  setMode("compact");
  if (target === "hidden") window.hide();
}
function trayMenu() {
  tray.setContextMenu(Menu.buildFromTemplate([
    { label: "Open Island Desk", click: () => { window.setFocusable(true); setMode("expanded"); } },
    { label: "Quick capture", click: () => quickCapture("auto") },
    { label: "Quick note", click: () => quickCapture("note") },
    { label: "Quick task", click: () => quickCapture("task") },
    { label: window.isVisible() ? "Hide island" : "Show island", click: () => window.isVisible() ? hideIsland() : setMode("compact") },
    { type: "separator" }, { label: store.timer.running ? "Pause focus timer" : "Start focus timer", click: () => { timerAction(store, "toggle"); save(true); emit({ type: "timer", timer: store.timer }); trayMenu(); } },
    { label: "Always on top", type: "checkbox", checked: store.settings.alwaysOnTop, click: item => { store.settings.alwaysOnTop = item.checked; position(); for (const s of stickies.values()) if (!s.isDestroyed()) s.setAlwaysOnTop(item.checked); save(true); emit({ type: "replace", snapshot: snapshot() }); } },
    { type: "separator" }, { label: "Quit Island Desk", click: () => { quitting = true; app.quit(); } },
  ]));
}
function syncWindowsNotifications() {
  watchWindowsNotifications(store.settings.windowsNotifications && !quitting, activity => {
    if (window.isVisible() && !hiding) window.webContents.send("desktop-event", { type: "activity", activity } satisfies DesktopEvent);
  });
}
function notify(title: string, body: string) {
  if (!store.settings.notifications || !Notification.isSupported()) return;
  const notification = new Notification({ title, body, silent: true });
  notification.on("click", () => { window.setFocusable(true); setMode("expanded"); }); notification.show();
}
function tick() {
  const phase = store.timer.phase;
  if (advanceTimer(store)) { save(true); emit({ type: "timer", timer: store.timer, completedPhase: phase }); notify(phase === "work" ? "A little space to breathe" : "Ready for a fresh start?", phase === "work" ? "Your focus session is complete. Start your break when you’re ready." : "Your break is complete. Start your next focus session."); trayMenu(); }
  if (!store.settings.notifications) return;
  let changed = false;
  const now = Date.now();
  for (const task of store.tasks) {
    const occurrence = reminderOccurrence(task, now);
    if (occurrence === null) continue;
    if (task.reminderDays?.length) task.reminderLastAt = occurrence;
    else task.notified = true;
    changed = true;
    notify("A gentle reminder", task.text);
    emit({ type: "activity", activity: { kind: "reminder", title: "Reminder", text: task.text } });
  }
  if (changed) { save(); emit({ type: "replace", snapshot: snapshot() }); }
}
function trust(event: IpcMainInvokeEvent | Electron.IpcMainEvent) { const owner = [window, ...stickies.values()].find(w => !w.isDestroyed() && w.webContents === event.sender); if (!owner || event.senderFrame !== owner.webContents.mainFrame) throw Error("This request is not allowed."); }
function handle(name: string, fn: (value: any, extra?: any) => unknown) { ipcMain.handle(name, (event, value, extra) => { trust(event); return fn(value, extra); }); }
async function withDialog<T>(operation: () => Promise<T>) {
  modalDepth++; try { return await operation(); } finally { modalDepth--; window.show(); if (mode === "expanded") window.focus(); }
}
function installIpc() {
  handle("snapshot", snapshot);
  handle("content", (patch: ContentPatch) => {
    if (!patch || typeof patch !== "object" || Object.keys(patch).some(key => !["notes", "tasks", "calculations", "shortcuts"].includes(key))) throw Error("Invalid content update.");
    // Sticky placement is owned by the main process; keep it when the island sends a notes list.
    if (patch.notes) patch.notes = patch.notes.map(note => ({ ...note, sticky: store.notes.find(old => old.id === note.id)?.sticky ?? null }));
    const next = validateStore({ ...store, ...patch });
    if (patch.tasks) {
      const previous = new Map(store.tasks.map(task => [task.id, task]));
      for (const task of next.tasks) {
        const old = previous.get(task.id);
        if (!old || !sameReminder(task, old)) { task.reminderLastAt = undefined; task.notified = false; }
        else { task.reminderLastAt = old.reminderLastAt; task.notified = old.notified; }
      }
    }
    store = next; save(); syncStickies(); if (patch.notes) emit({ type: "replace", snapshot: snapshot() });
  });
  handle("capture-save", (kind: CaptureKind, input: string) => {
    if (!captureReturn || !["auto", "note", "task"].includes(kind) || typeof input !== "string" || input.length > 2000)
      throw Error("Invalid quick capture.");
    let text = input.trim();
    if (kind === "auto") {
      const prefix = /^(note|task)(?:\s+|$)/i.exec(text);
      kind = prefix?.[1].toLowerCase() === "task" ? "task" : "note";
      if (prefix) text = text.slice(prefix[0].length).trim();
    }
    let due = "";
    if (kind === "task") {
      const dateWord = /\s+(today|tomorrow)$/i.exec(text);
      if (dateWord) {
        const date = new Date();
        if (dateWord[1].toLowerCase() === "tomorrow") date.setDate(date.getDate() + 1);
        due = new Intl.DateTimeFormat("sv-SE", { year: "numeric", month: "2-digit", day: "2-digit" }).format(date);
        text = text.slice(0, dateWord.index).trim();
      }
    }
    if (!text) throw Error("Enter a note title or task.");
    if (kind === "note" && text.length > 300) throw Error("Keep the note title to 300 characters.");
    if (store[kind === "note" ? "notes" : "tasks"].length >= 10000) throw Error("Your list is full. Remove an item before adding another.");
    const id = randomUUID(), now = Date.now(), previous = store;
    store = kind === "note"
      ? { ...store, notes: [{ id, title: text, body: "", pinned: false, checklist: false, updatedAt: now }, ...store.notes] }
      : { ...store, tasks: [{ id, text, priority: "medium", due, reminderAt: "", notified: false, done: false, createdAt: now }, ...store.tasks] };
    try { flush(); } catch {
      store = previous;
      save();
      throw Error("Could not save the capture. Check disk space and try again.");
    }
    emit({ type: "replace", snapshot: snapshot() });
    finishCapture();
    return kind;
  });
  handle("note-patch", (id: string, patch: Record<string, unknown>) => {
    const note = store.notes.find(item => item.id === id); if (!note || !patch || typeof patch !== "object") throw Error("That note no longer exists.");
    const next = { ...note, updatedAt: Date.now() } as Record<string, unknown>;
    for (const key of ["title", "body", "checklist"]) if (key in patch) next[key] = patch[key];
    store = validateStore({ ...store, notes: store.notes.map(item => item.id === id ? next : item) }); save(); emit({ type: "replace", snapshot: snapshot() });
  });
  handle("sticky-open", (id: string, at?: { x: number; y: number }) => {
    const note = store.notes.find(item => item.id === id); if (!note) throw Error("That note no longer exists.");
    const dropped = at && Number.isFinite(at.x) && Number.isFinite(at.y);
    const area = screen.getDisplayNearestPoint(dropped ? at : screen.getCursorScreenPoint()).workArea;
    const point = dropped ? { x: Math.round(at.x - 40), y: Math.round(at.y - 20) } : { x: area.x + area.width - 300, y: area.y + 120 + stickies.size * 30 };
    note.sticky = note.sticky && !dropped ? note.sticky : { ...point, width: 260, height: 240 }; save(); openSticky(note.id); emit({ type: "replace", snapshot: snapshot() });
  });
  handle("sticky-close", (id: string) => { const note = store.notes.find(item => item.id === id); if (note) note.sticky = null; save(); syncStickies(); emit({ type: "replace", snapshot: snapshot() }); });
  handle("settings", async (patch: Partial<Settings>) => {
    const next = validateStore({ ...store, settings: { ...store.settings, ...patch } }).settings;
    if (!testing && next.launchAtStartup !== store.settings.launchAtStartup) {
      if (!app.isPackaged || process.platform !== "win32") throw Error("Launch at startup is available in the installed Windows app.");
      app.setLoginItemSettings({ openAtLogin: next.launchAtStartup, path: process.execPath });
    }
    // Only a shortcut the user is changing must register; an unchanged one that another app holds must not block other settings.
    if (next.globalShortcut !== store.settings.globalShortcut) registerShortcut(next.globalShortcut); else try { registerShortcut(next.globalShortcut); } catch { /* still taken; keep using the tray */ }
    if (next.companion && !store.settings.companion) await startCompanion(companionHost); else if (!next.companion && store.settings.companion) stopCompanion();
    const oldDuration = duration(store.timer.phase, store.settings);
    store.settings = next; syncWindowsNotifications();
    if (!store.timer.running && store.timer.remainingMs === oldDuration) store.timer.remainingMs = duration(store.timer.phase, next);
    if (next.weatherCity !== weatherCity) setTimeout(() => void refreshWeather(true), 0);
    position(); for (const s of stickies.values()) if (!s.isDestroyed()) s.setAlwaysOnTop(next.alwaysOnTop); save(true); trayMenu(); emit({ type: "timer", timer: store.timer }); return next;
  });
  handle("timer", action => { if (!["toggle", "reset", "skip", "work", "break"].includes(action)) throw Error("Invalid timer action."); advanceTimer(store); timerAction(store, action); save(true); emit({ type: "timer", timer: store.timer }); trayMenu(); return store.timer; });
  handle("export", () => withDialog(async () => {
    const result = await dialog.showSaveDialog(window, { title: "Export Island Desk backup", defaultPath: `Island-Desk-${new Date().toISOString().slice(0, 10)}.json`, filters: [{ name: "Island Desk backup", extensions: ["json"] }] });
    if (result.canceled || !result.filePath) return false;
    flush(); writeFileSync(result.filePath, JSON.stringify(store, null, 2)); return true;
  }));
  handle("import", () => withDialog(async () => {
    const result = await dialog.showOpenDialog(window, { title: "Restore an Island Desk backup", properties: ["openFile"], filters: [{ name: "Island Desk backup", extensions: ["json"] }] });
    if (result.canceled || !result.filePaths[0]) return false;
    if (statSync(result.filePaths[0]).size > 15 * 1024 * 1024) throw Error("Choose a backup smaller than 15 MB.");
    const imported = validateStore(JSON.parse(readFileSync(result.filePaths[0], "utf8")));
    const confirmation = await dialog.showMessageBox(window, { type: "warning", title: "Replace this workspace?", message: "Import replaces your notes, tasks, timer and shortcuts.", detail: "A recovery copy of the current workspace will be kept on this device. Display, startup and global shortcut settings stay unchanged.", buttons: ["Cancel", "Restore backup"], defaultId: 0, cancelId: 0 });
    if (confirmation.response !== 1) return false;
    flush(); copyFileSync(dataFile, dataFile + ".before-import-" + Date.now());
    imported.settings = { ...imported.settings, displayId: store.settings.displayId, offsetX: store.settings.offsetX, offsetY: store.settings.offsetY, scale: store.settings.scale, globalShortcut: store.settings.globalShortcut, launchAtStartup: store.settings.launchAtStartup, windowsNotifications: store.settings.windowsNotifications };
    if (imported.settings.companion) await startCompanion(companionHost); else stopCompanion();
    store = imported; position(); repositionStickies(); syncStickies();
    for (const sticky of stickies.values()) sticky.setAlwaysOnTop(store.settings.alwaysOnTop);
    void refreshWeather(true); save(true); trayMenu(); emit({ type: "replace", snapshot: snapshot() }); tick(); return true;
  }));
  handle("pick", kind => withDialog(async () => {
    if (kind !== "app" && kind !== "folder") throw Error("Choose an app or folder.");
    const result = await dialog.showOpenDialog(window, { title: kind === "app" ? "Choose an application" : "Choose a folder", properties: [kind === "folder" ? "openDirectory" : "openFile"], ...(kind === "app" ? { filters: [{ name: "Windows application", extensions: ["exe"] }] } : {}) });
    return result.canceled ? null : result.filePaths[0];
  }));
  handle("open", async (shortcut: Shortcut) => {
    const saved = store.shortcuts.find(item => item.id === shortcut?.id);
    if (!saved) throw Error("Save this shortcut before opening it.");
    if (saved.kind === "website") { const url = new URL(saved.target); if (!["https:", "http:"].includes(url.protocol) || url.username || url.password) throw Error("Use a normal https:// or http:// website address."); await shell.openExternal(url.toString()); }
    else { if (!/^[A-Za-z]:[\\/]/.test(saved.target) || !existsSync(saved.target)) throw Error("This local path no longer exists."); if (saved.kind === "app" && !saved.target.toLowerCase().endsWith(".exe")) throw Error("Choose an .exe application."); if (saved.kind === "folder" && !statSync(saved.target).isDirectory()) throw Error("Choose a folder."); const error = await shell.openPath(saved.target); if (error) throw Error(error); }
  });
  handle("companion-info", () => companionInfo());
  handle("companion-reset", () => { resetToken(); return companionInfo(); });
  handle("media-get", () => media);
  handle("phone-get", () => phoneFeed);
  handle("weather-get", () => weather);
  handle("battery-get", () => getBattery());
  handle("translation", async request => {
    translationController?.abort();
    const controller = new AbortController(); translationController = controller;
    try { return await translateText(request, AbortSignal.any([controller.signal, AbortSignal.timeout(90000)])); }
    finally { if (translationController === controller) translationController = null; }
  });
  handle("translation-cancel", () => { translationController?.abort(); translationController = null; });
  handle("clipboard-write", async text => { if (typeof text !== "string" || text.length > 50000) throw Error("Text is too long to copy."); await clipboard.writeText(text); });
  ipcMain.on("stats-watch", (event, on) => { trust(event); watchStats(on === true, stats => emit({ type: "stats", stats })); });
  handle("media-command", (command: string) => mediaCommand(command));
  handle("display-get", () => displayState);
  handle("wifi-status", getWifiStatus);
  handle("wifi-settings", () => shell.openExternal("ms-settings:network-wifi"));
  handle("system-settings", (page: unknown) => {
    const uri = page === "bluetooth" ? "ms-settings:bluetooth" : page === "power" ? "ms-settings:powersleep" : page === "notification-access" ? "ms-settings:privacy-notifications" : null;
    if (process.platform !== "win32" || !uri) throw Error("This Windows Settings page is unavailable.");
    return shell.openExternal(uri);
  });
  handle("windows-notification-status", notificationStatus);
  handle("chrome-search", chromeSearch);
  handle("volume-get", getVolume);
  handle("volume-set", setVolume);
  handle("display-set", async (patch: { brightness?: unknown; nightLight?: unknown }) => {
    if (typeof patch?.brightness === "number" && Number.isFinite(patch.brightness)) await setBrightness(patch.brightness);
    if (typeof patch?.nightLight === "boolean") await setNightLight(patch.nightLight);
    if (typeof patch?.brightness === "number") displayState.brightness = Math.round(patch.brightness);
    if (typeof patch?.nightLight === "boolean") displayState.nightLight = patch.nightLight;
    void refreshDisplay(); return displayState;
  });
  handle("open-data", () => shell.openPath(dirname(dataFile)));
  ipcMain.on("capture-cancel", event => { trust(event); finishCapture(); });
  ipcMain.on("mode", (event, next) => { trust(event); if (["compact", "preview", "expanded"].includes(next)) { if (next === "expanded") window.setFocusable(true); setMode(next); } });
  ipcMain.on("preview-focus", (event, focused: unknown) => {
    trust(event);
    if (event.sender !== window.webContents || mode !== "preview" || typeof focused !== "boolean") return;
    previewFocused = focused;
    if (focused) pendingCollapse = false;
  });
  ipcMain.on("geometry", (event, value) => { trust(event); if (value && ["x", "y", "width", "height", "radius"].every(key => typeof value[key] === "number" && Number.isFinite(value[key]) && value[key] >= 0 && value[key] <= 5000)) rect = value; });
  ipcMain.on("hide", event => { trust(event); hideIsland(); });
  ipcMain.on("quit", event => { trust(event); quitting = true; app.quit(); });
}
function openSticky(id: string) {
  const note = store.notes.find(item => item.id === id); if (!note?.sticky) return;
  const area = screen.getDisplayMatching(note.sticky).workArea;
  const bounds = fitSticky(note.sticky, area);
  note.sticky = bounds;
  const existing = stickies.get(id); if (existing && !existing.isDestroyed()) { existing.setBounds(bounds); existing.showInactive(); return; }
  const sticky = new BrowserWindow({ ...bounds, minWidth: 180, minHeight: 140, frame: false, transparent: true, backgroundColor: "#00000000", hasShadow: false, resizable: true, maximizable: false, minimizable: false, fullscreenable: false, skipTaskbar: true, alwaysOnTop: store.settings.alwaysOnTop, show: false, title: "Island Desk note", webPreferences: { preload: join(here, "preload.cjs"), contextIsolation: true, nodeIntegration: false, sandbox: true, spellcheck: true, devTools: !app.isPackaged } });
  stickies.set(id, sticky);
  sticky.webContents.setWindowOpenHandler(() => ({ action: "deny" })); sticky.webContents.on("will-navigate", event => event.preventDefault());
  let moveTimer: ReturnType<typeof setTimeout> | undefined;
  const remember = () => { if (moveTimer) clearTimeout(moveTimer); moveTimer = setTimeout(() => { const n = store.notes.find(item => item.id === id); if (n && n.sticky && !sticky.isDestroyed()) { n.sticky = sticky.getBounds(); save(); } }, 250); };
  sticky.on("move", remember); sticky.on("resize", remember);
  sticky.on("closed", () => { if (stickies.get(id) === sticky) stickies.delete(id); });
  sticky.once("ready-to-show", () => sticky.showInactive());
  const devUrl = process.env.ISLAND_DESK_DEV_URL;
  if (devUrl === "http://127.0.0.1:5178") void sticky.loadURL(devUrl + "/?sticky=" + encodeURIComponent(id)); else void sticky.loadFile(join(here, "../../dist/index.html"), { query: { sticky: id } });
}
/** Close sticky windows whose note was deleted or docked back, and open ones that should be showing. */
function syncStickies() {
  for (const [id, sticky] of stickies) if (!store.notes.some(note => note.id === id && note.sticky)) { stickies.delete(id); if (!sticky.isDestroyed()) sticky.destroy(); }
  for (const note of store.notes) if (note.sticky && !stickies.has(note.id)) openSticky(note.id);
}
function repositionStickies() {
  for (const note of store.notes) {
    if (!note.sticky) continue;
    note.sticky = fitSticky(note.sticky, screen.getDisplayMatching(note.sticky).workArea);
    const sticky = stickies.get(note.id);
    if (sticky && !sticky.isDestroyed()) sticky.setBounds(note.sticky);
  }
  save();
}
// Reading brightness from Windows takes ~1s, so keep a cached copy the preview can show instantly.
let displayState: { brightness: number | null; nightLight: boolean | null } = { brightness: null, nightLight: null };
async function refreshDisplay() { const [brightness, nightLight] = await Promise.all([getBrightness(), getNightLight()]); displayState = { brightness, nightLight }; }
/** What the phone companion may read and change; every change goes through the same validation as the app. */
const companionHost = {
  store: () => store,
  media: () => media,
  change(patch: Partial<Pick<Store, "notes" | "tasks" | "calculations">>) { store = validateStore({ ...store, ...patch }); save(); syncStickies(); emit({ type: "replace", snapshot: snapshot() }); },
  timer(action: "toggle" | "reset" | "skip" | "work" | "break", requestId?: string) { applyPhoneTimer(store, action, requestId); save(true); emit({ type: "timer", timer: store.timer }); trayMenu(); },
  mediaCommand: (command: "toggle" | "next" | "previous") => mediaCommand(command),
  async askPair(device: string) {
    if (testing) { emit({ type: "activity", activity: { kind: "connected", title: "Phone connected", text: device } }); return true; }
    if (!window.isVisible()) window.showInactive();
    const answer = await dialog.showMessageBox({ type: "question", title: "Connect a phone?", message: `${device} wants to connect to Island Desk`, detail: "It found this computer on your Wi-Fi. Allow it to sync notes, tasks and the timer, and to show its notifications in the island?", buttons: ["Don't allow", "Allow"], defaultId: 1, cancelId: 0, noLink: true });
    if (answer.response === 1) emit({ type: "activity", activity: { kind: "connected", title: "Phone connected", text: device } });
    return answer.response === 1;
  },
  phoneNotifications(device: string, items: PhoneItem[]) {
    const known = new Set(phoneFeed.items.map(item => item.key));
    const fresh = items.filter(item => !known.has(item.key) && Date.now() - item.time < 10 * 60000);
    phoneFeed = { connected: true, device, items, at: Date.now() };
    emit({ type: "phone", phone: phoneFeed });
    for (const item of fresh.slice(0, 2)) emit({ type: "activity", activity: { kind: "phone", title: item.title && item.app ? `${item.app} — ${item.title}` : item.title || item.app, text: item.text || "New notification", icon: item.icon } });
  },
};
// Weather refreshes every 20 minutes, and right away when the city setting changes.
let weather: Weather | null = null, weatherCity: string | null = null;
async function refreshWeather(force = false) {
  if (!force && weather && weatherCity === store.settings.weatherCity && Date.now() - weather.at < 20 * 60000) return;
  weatherCity = store.settings.weatherCity;
  try { weather = await fetchWeather(store.settings.weatherCity); } catch { /* offline: keep the last reading */ }
  emit({ type: "weather", weather });
}
let phoneFeed: PhoneFeed = { connected: false, device: "", items: [], at: 0 };
// The phone reports every ~20 s while connected; after a minute of silence treat it as gone.
setInterval(() => { if (phoneFeed.connected && Date.now() - phoneFeed.at > 75000) { phoneFeed = { ...phoneFeed, connected: false, items: [] }; emit({ type: "phone", phone: phoneFeed }); } }, 15000);
function createWindow() {
  window = new BrowserWindow({ width: 1100, height: 820, frame: false, transparent: true, backgroundColor: "#00000000", hasShadow: false, resizable: false, maximizable: false, minimizable: false, fullscreenable: false, skipTaskbar: true, show: false, title: "Island Desk", webPreferences: { preload: join(here, "preload.cjs"), contextIsolation: true, nodeIntegration: false, sandbox: true, spellcheck: true, devTools: !app.isPackaged } });
  window.setIgnoreMouseEvents(true, { forward: true }); position();
  window.webContents.setWindowOpenHandler(() => ({ action: "deny" }));
  window.webContents.on("will-navigate", event => event.preventDefault());
  window.webContents.session.setPermissionRequestHandler((wc, permission, callback) => callback(permission === "display-capture" && wc === window.webContents));
  window.webContents.session.setDisplayMediaRequestHandler(async (request, callback) => {
    if(process.platform !== "win32" || !request.userGesture || request.frame !== window.webContents.mainFrame){callback({});return;}
    try{const sources=await desktopCapturer.getSources({types:["screen"],thumbnailSize:{width:0,height:0}});if(sources[0])callback({video:sources[0],audio:"loopback"});else callback({});}catch{callback({});}
  });
  window.on("always-on-top-changed", (_event, onTop) => { if(!onTop && store.settings.alwaysOnTop && !restoringTop){restoringTop=true;setImmediate(()=>{if(!window.isDestroyed() && store.settings.alwaysOnTop && window.isVisible() && !window.isAlwaysOnTop())window.setAlwaysOnTop(true,floatingLevel);restoringTop=false;});} });
  window.on("blur", () => { previewFocused = false; if (mode === "expanded" && !modalDepth && !hiding) setMode("compact"); });
  window.on("close", event => { if (!quitting) { event.preventDefault(); hideIsland(); } });
  window.once("ready-to-show", () => window.showInactive());
  const devUrl = process.env.ISLAND_DESK_DEV_URL;
  if (devUrl === "http://127.0.0.1:5178") void window.loadURL(devUrl); else void window.loadFile(join(here, "../../dist/index.html"));
  // Native cursor polling tests the live animated rounded rectangle, not the transparent canvas.
  hitTimer = setInterval(() => {
    if (window.isDestroyed() || !window.isVisible()) {
      dimWanted = false; dimShown = false; spotlight(false, [], store.settings.reducedMotion); return;
    }
    const point = screen.getCursorScreenPoint(), bounds = window.getBounds();
    const inside = insideRoundedRect(point.x - bounds.x, point.y - bounds.y, rect);
    if (ignoring === inside) { ignoring = !inside; window.setIgnoreMouseEvents(ignoring, { forward: true }); }
    if (!inside && mode === "preview" && !previewFocused && !pendingCollapse) {
      pendingCollapse = true;
      setTimeout(() => { if (pendingCollapse && mode === "preview" && !previewFocused) setMode("compact"); }, 220);
    }
    if (inside) pendingCollapse = false;
    // Spotlight whatever is under the pointer: the island, or a sticky note on the desktop.
    const hoveredSticky = [...stickies.values()].find(s => { if (s.isDestroyed() || !s.isVisible()) return false; const b = s.getBounds(); return point.x >= b.x && point.x < b.x + b.width && point.y >= b.y && point.y < b.y + b.height; });
    const lit = !hiding && store.settings.dimOnHover && modalDepth === 0 && (inside || mode === "expanded" || !!hoveredSticky);
    // Hysteresis: brief edge crossings and resize animations don't flash the dim on and off.
    const now = Date.now();
    if (lit !== dimWanted) { dimWanted = lit; dimChangedAt = now; }
    if (dimWanted !== dimShown && now - dimChangedAt >= (dimWanted ? 90 : 260)) dimShown = dimWanted;
    spotlight(dimShown, hoveredSticky ? [hoveredSticky] : [window], store.settings.reducedMotion);
  }, 24);
}
if (!app.requestSingleInstanceLock() && !testing) app.quit();
else {
  app.whenReady().then(() => {
    if (!testing && !claimLock()) { dialog.showErrorBox("Island Desk is already open", "The new Island Desk app is using your workspace. Quit it from its tray icon, then open this one again."); app.exit(0); return; }
    readData(); createWindow(); installIpc(); syncWindowsNotifications(); syncStickies(); setTimeout(prepareOverlays, 1500); let lastTrack = "";
    void refreshWeather(); setInterval(() => void refreshWeather(), 5 * 60000);
    startMedia(state => {
      emit({ type: "media", media: state });
      const track = state.active ? `${state.title}|${state.artist}` : "";
      if (state.active && state.playing && track !== lastTrack) emit({ type: "activity", activity: { kind: "music", title: state.title, text: state.artist || state.app, icon: state.art } });
      if (!state.active || state.playing) lastTrack = track;
    });
    if (store.settings.companion) startCompanion(companionHost).catch(error => setTimeout(() => emit({ type: "error", message: "Phone companion: " + error.message }), 1500)); void refreshDisplay(); setInterval(() => void refreshDisplay(), 20000);
    const image = nativeImage.createFromDataURL("data:image/png;base64," + readFileSync(join(here, "../../dist/tray.png")).toString("base64"));
    tray = new Tray(image); tray.setToolTip("Island Desk · a little room for your day"); tray.on("click", toggle); trayMenu();
    try { registerShortcut(store.settings.globalShortcut); } catch (error) { setTimeout(() => emit({ type: "error", message: (error as Error).message + " Use the tray to open Settings." }), 1500); }
    for (const [kind, accelerator] of [["auto", "Control+Alt+Space"], ["note", "Control+Alt+N"], ["task", "Control+Alt+T"]] as const) {
      try { globalShortcut.register(accelerator, () => quickCapture(kind)); } catch { /* Quick capture is also available from the tray. */ }
    }
    screen.on("display-added", () => { resetOverlays(); position(); repositionStickies(); emit({ type: "replace", snapshot: snapshot() }); }); screen.on("display-removed", () => { resetOverlays(); position(); repositionStickies(); emit({ type: "replace", snapshot: snapshot() }); }); screen.on("display-metrics-changed", () => { resetOverlays(); position(); repositionStickies(); });
    const refreshBattery = () => { void getBattery().then(battery => emit({ type: "battery", battery })); };
    powerMonitor.on("on-ac", refreshBattery); powerMonitor.on("on-battery", refreshBattery); powerMonitor.on("resume", refreshBattery);
    powerMonitor.on("resume", tick); trayTimer = setInterval(tick, 1000); tick();
    app.on("second-instance", () => { window.setFocusable(true); setMode("expanded"); });
    if (testing && process.argv.includes("--smoke")) void import("./smoke.js").then(module => module.runSmoke(window, () => ({ store, mode, rect, ignoring, dataFile }), setMode, quickCapture, () => { quitting = true; app.quit(); }));
  }).catch(error => { dialog.showErrorBox("Island Desk could not start", String(error)); app.quit(); });
}
app.on("before-quit", () => { quitting = true; syncWindowsNotifications(); stopStats(); stopCompanion(); stopMedia(); resetOverlays(); clearInterval(hitTimer); clearInterval(trayTimer); try { if (dataFile) flush(); } catch { /* Keep the last successfully saved file. */ } globalShortcut.unregisterAll(); releaseLock(); });
app.on("window-all-closed", () => { if (quitting) app.quit(); });
