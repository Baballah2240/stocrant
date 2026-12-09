import { BrowserWindow, screen, dialog } from "electron";
import { createSocket } from "node:dgram";
import { existsSync, writeFileSync } from "node:fs";
import type { Mode, Store } from "../shared/model.js";
import type { CaptureKind } from "../shared/bridge.js";
import { translationSmoke } from "./translation-smoke.js";
type State = () => { store: Store; mode: Mode; rect: { width: number; height: number }; ignoring: boolean; dataFile: string };
const wait = (ms: number) => new Promise(r => setTimeout(r, ms));

function luminance(rgb: number[]) {
  return rgb.reduce((sum, channel, index) => {
    const level = channel / 255;
    const linear = level <= 0.04045 ? level / 12.92 : ((level + 0.055) / 1.055) ** 2.4;
    return sum + linear * [0.2126, 0.7152, 0.0722][index];
  }, 0);
}

async function wallpaperContrast(window: BrowserWindow, setMode: (mode: Mode) => void) {
  const contents = window.webContents;
  await contents.executeJavaScript(`(() => {
    const style = document.createElement("style");
    style.id = "wallpaper-smoke";
    style.textContent = ".island { transition: none !important; } .island > * { visibility: hidden !important; }";
    document.head.append(style);
  })()`);
  let readable = true;
  try {
    for (const mode of ["compact", "expanded"] as const) {
      setMode(mode);
      await wait(120);
      for (const appearance of ["dark", "light"] as const) {
        for (const wallpaper of ["#fff", "#101822", "repeating-conic-gradient(#ffe06a 0% 25%, #17295e 0% 50%) 0 0 / 22px 22px"]) {
          const { rect, ink, muted, viewport } = await contents.executeJavaScript(`(() => {
            document.documentElement.dataset.appearance = ${JSON.stringify(appearance)};
            document.querySelector(".canvas").style.background = ${JSON.stringify(wallpaper)};
            const island = document.querySelector(".island");
            const { x, y, width, height } = island.getBoundingClientRect();
            const style = getComputedStyle(island);
            const colors = [style.color, style.getPropertyValue("--muted")].map(value => {
              const context = document.createElement("canvas").getContext("2d");
              context.fillStyle = value.trim();
              context.fillRect(0, 0, 1, 1);
              return Array.from(context.getImageData(0, 0, 1, 1).data).slice(0, 3);
            });
            return { rect: { x: x + width / 4, y: y + height / 4, width: width / 2, height: height / 2 }, ink: colors[0], muted: colors[1], viewport: { width: innerWidth, height: innerHeight } };
          })()`);
          await wait(120);
          const capture = await contents.capturePage();
          const { width, height } = capture.getSize(1);
          const pixels = capture.toBitmap({ scaleFactor: 1 });
          readable &&= pixels.length > 0;
          const foregrounds = [luminance(ink), luminance(muted)];
          let minimum = Infinity;
          const scaleX = width / viewport.width, scaleY = height / viewport.height;
          for (let y = Math.ceil(rect.y * scaleY); y < (rect.y + rect.height) * scaleY; y += 4) {
            for (let x = Math.ceil(rect.x * scaleX); x < (rect.x + rect.width) * scaleX; x += 4) {
              const offset = (y * width + x) * 4;
              const background = luminance([pixels[offset + 2], pixels[offset + 1], pixels[offset]]);
              for (const foreground of foregrounds) minimum = Math.min(minimum, (Math.max(foreground, background) + 0.05) / (Math.min(foreground, background) + 0.05));
            }
          }
          console.log("DISPLAY contrast " + [mode, appearance, wallpaper, minimum.toFixed(2)].join(" "));
          readable &&= Number.isFinite(minimum) && minimum >= 4.5;
        }
      }
    }
  } finally {
    await contents.executeJavaScript(`document.querySelector("#wallpaper-smoke").remove();
      document.querySelector(".canvas").style.removeProperty("background");
      document.documentElement.dataset.appearance = "dark";`);
  }
  return readable;
}
/** Launch check: renders, expands, collapses, saves to disk, and keeps transparent area click-through. */
export async function runSmoke(window: BrowserWindow, state: State, setMode: (m: Mode) => void, quickCapture: (kind: CaptureKind) => void, quit: () => void) {
  const results: Record<string, boolean> = {};
  await wait(1500);
  results.rendered = (await window.webContents.executeJavaScript("document.querySelector('#root')?.children.length > 0")) as boolean;
  const compact = state().rect.width * state().rect.height;
  results.clickThrough = state().ignoring;
  const area = screen.getDisplayMatching(window.getBounds()).workArea;
  results.floatingBar = state().rect.height <= 36 && window.getBounds().y - area.y === 5 &&
    await window.webContents.executeJavaScript("!!document.querySelector('.bar-wifi') && !document.querySelector('.chrome-search')");
  const battery = await window.webContents.executeJavaScript("window.island.battery()");
  results.nativeBatteryValid = battery === null || (Number.isInteger(battery.level) && battery.level >= 0 && battery.level <= 100 && typeof battery.charging === "boolean" && typeof battery.onAC === "boolean");
  window.webContents.send("desktop-event", { type: "battery", battery: { level: 45, charging: true, onAC: true } }); await wait(150);
  results.batteryChargingVisible = await window.webContents.executeJavaScript("document.querySelector('.compact-face .island-battery')?.getAttribute('aria-label')==='45% · Charging'");
  window.webContents.send("desktop-event", { type: "battery", battery: { level: 12, charging: false, onAC: false } }); await wait(150);
  results.batteryLowVisible = await window.webContents.executeJavaScript("Boolean(document.querySelector('.compact-face .island-battery.is-low'))");
  window.webContents.send("desktop-event", { type: "battery", battery: null }); await wait(150);
  results.batteryUnavailableHidden = await window.webContents.executeJavaScript("!document.querySelector('.island-battery')");
  window.webContents.send("desktop-event", { type: "battery", battery });
  const volume = await window.webContents.executeJavaScript("window.island.volume()");
  results.nativeVolumeValid = volume === null || (Number.isInteger(volume) && volume >= 0 && volume <= 100);
  window.focus(); window.webContents.focus();
  await window.webContents.executeJavaScript("document.querySelector('.bar-strip').closest('.island').dispatchEvent(new MouseEvent('mouseover', { bubbles: true }))");
  await wait(240);
  results.hoverSearch = state().mode === "preview" &&
    await window.webContents.executeJavaScript("!!document.querySelector('input[aria-label=\"Search in Chrome\"]')");
  await window.webContents.executeJavaScript("document.querySelector('.bar-controls')?.click()");
  await wait(450);
  results.previewKeepsSearchFocus = state().mode === "preview" &&
    await window.webContents.executeJavaScript("document.activeElement === document.querySelector('.chrome-search input')");
  results.quickControlsVisible = await window.webContents.executeJavaScript(`(() => {
    const light = document.querySelector('input[aria-label="Screen brightness"]');
    const volume = document.querySelector('input[aria-label="Output volume"]');
    const actions = document.querySelector('.quick-actions')?.textContent ?? '';
    return !!light && !!volume && light.getBoundingClientRect().top < volume.getBoundingClientRect().top &&
      actions.includes('Battery mode') && actions.includes('Bluetooth');
  })()`);
  setMode("expanded"); await wait(900);
  results.expanded = state().mode === "expanded" && state().rect.width * state().rect.height > compact;
  results.keyboardFocus = window.isFocused() && (await window.webContents.executeJavaScript("document.hasFocus()")) === true;
  window.webContents.send("desktop-event", { type: "activity", activity: { kind: "windows", title: "Windows smoke test", text: "Test popup" } });
  await wait(150);
  results.windowsPopup = await window.webContents.executeJavaScript(`(async () => {
    const popup = document.querySelector(".live-overlay");
    const close = popup?.querySelector('button[aria-label="Dismiss Windows notification"]');
    const visible = !!close && popup.textContent.includes("Windows smoke test") && getComputedStyle(popup).animationName !== "none";
    close?.click();
    await new Promise(requestAnimationFrame);
    return visible && !document.querySelector(".live-overlay");
  })()`).then(Boolean);
  await window.webContents.executeJavaScript("document.querySelector('button[aria-label=Settings]').click()"); await wait(400);
  const settingsLayout = await window.webContents.executeJavaScript(`(() => {
    const content = document.querySelector(".settings-content");
    const cards = document.querySelectorAll(".settings-grid > section");
    const pane = content.getBoundingClientRect();
    const first = cards[0].getBoundingClientRect(), second = cards[1].getBoundingClientRect();
    const wide = pane.height > 120 && first.top >= pane.top && first.top < pane.bottom &&
      Math.abs(first.top - second.top) < 1 && first.right < second.left && content.clientWidth >= content.scrollWidth;
    const data = document.querySelector(".settings-data");
    content.scrollTop = content.scrollHeight;
    const dataReachable = content.scrollTop > 0 && data.getBoundingClientRect().bottom <= pane.bottom;
    content.scrollTop = 0;
    content.style.maxWidth = "420px";
    const narrowFirst = cards[0].getBoundingClientRect(), narrowSecond = cards[1].getBoundingClientRect();
    const narrow = Math.abs(narrowFirst.left - narrowSecond.left) < 1 &&
      narrowFirst.bottom < narrowSecond.top && content.clientWidth >= content.scrollWidth;
    content.style.removeProperty("max-width");
    return { wide, narrow, dataReachable };
  })()`);
  results.settingsVisible = settingsLayout.wide;
  results.settingsStackWithoutOverflow = settingsLayout.narrow;
  results.settingsDataReachable = settingsLayout.dataReachable;
  await window.webContents.executeJavaScript("(()=>{const s=document.querySelector('.atmosphere select');s.value='light';s.dispatchEvent(new Event('change',{bubbles:true}));})()");await wait(200);
  results.lightAppearance = await window.webContents.executeJavaScript(`(() => {
    const style = getComputedStyle(document.querySelector(".island"));
    return document.documentElement.dataset.appearance === "light" &&
      style.color === "rgb(26, 26, 26)" && style.backgroundImage.includes("gradient") &&
      style.boxShadow.includes("inset");
  })()`);
  if(process.env.ISLAND_DESK_QA_SCREENSHOT)writeFileSync(process.env.ISLAND_DESK_QA_SCREENSHOT,(await window.webContents.capturePage()).toPNG());
  await window.webContents.executeJavaScript("(()=>{const s=document.querySelector('.atmosphere select');s.value='dark';s.dispatchEvent(new Event('change',{bubbles:true}));})()");await wait(100);

  setMode("compact");
  quickCapture("note");
  await wait(500);
  results.quickCaptureOpens = state().mode === "expanded" && await window.webContents.executeJavaScript("document.activeElement === document.querySelector('.capture-dialog input')");
  async function submitCapture(text: string) {
    for (const keyCode of text) window.webContents.sendInputEvent({ type: "char", keyCode });
    for (let attempt = 0; attempt < 20; attempt++) {
      const value = await window.webContents.executeJavaScript("document.querySelector('.capture-dialog input')?.value");
      if (value === text) break;
      await wait(25);
    }
    await window.webContents.executeJavaScript("document.querySelector('.capture-dialog').requestSubmit()");
    await wait(250);
  }
  await submitCapture("Quick note");
  results.quickNoteSaved = state().store.notes.some(note => note.title === "Quick note");
  quickCapture("task");
  await wait(120);
  await submitCapture("Quick task");
  results.quickTaskSaved = state().store.tasks.some(task => task.text === "Quick task");
  setMode("compact");
  quickCapture("auto");
  await wait(250);
  await submitCapture("task Call Ahmad tomorrow");
  results.globalCaptureSavesAndCollapses = state().mode === "compact" && state().store.tasks.some(task => task.text === "Call Ahmad" && /^\d{4}-\d{2}-\d{2}$/.test(task.due));
  setMode("expanded");
  results.wallpaperContrast = await wallpaperContrast(window, setMode);

  await window.webContents.executeJavaScript("[...document.querySelectorAll(\"button\")].find(b => b.textContent.trim() === \"Calculator\").click()"); await wait(400);
  for (const ch of "7*6") window.webContents.sendInputEvent({ type: "char", keyCode: ch }); window.webContents.sendInputEvent({ type: "keyDown", keyCode: "Return" }); window.webContents.sendInputEvent({ type: "char", keyCode: "\r" }); window.webContents.sendInputEvent({ type: "keyUp", keyCode: "Return" }); await wait(500);
  results.typingWorks = (await window.webContents.executeJavaScript("document.querySelector(\".workspace\").innerText.includes(\"42\")")) === true;
  await window.webContents.executeJavaScript("(()=>{window.__captureOriginal=navigator.mediaDevices.getDisplayMedia;window.__toneContext=new AudioContext();const oscillator=__toneContext.createOscillator(),destination=__toneContext.createMediaStreamDestination();oscillator.connect(destination);oscillator.start();__toneContext.resume();window.__synthetic=destination.stream;navigator.mediaDevices.getDisplayMedia=async()=>__synthetic;document.querySelector('button[aria-label=Settings]').click();})()");await wait(100);
  await window.webContents.executeJavaScript("document.querySelector('.system-audio-button').click()",true);await wait(450);results.syntheticAudioReacts=await window.webContents.executeJavaScript("document.querySelector('.system-audio-button').textContent.includes('Stop')&&Number(document.documentElement.style.getPropertyValue('--music-energy'))>0");
  await window.webContents.executeJavaScript("document.querySelector('.system-audio-button').click();navigator.mediaDevices.getDisplayMedia=__captureOriginal;__toneContext.close()");await wait(100);results.audioCaptureStops=await window.webContents.executeJavaScript("__synthetic.getTracks().every(t=>t.readyState==='ended')");
  results.noCornerEars=await window.webContents.executeJavaScript("getComputedStyle(document.querySelector('.ear')).display==='none'");
  await window.webContents.executeJavaScript("window.island.settings({alwaysOnTop:false})");setMode("preview");await wait(200);results.floatOffRespected=!window.isAlwaysOnTop();setMode("expanded");
  await window.webContents.executeJavaScript("window.island.settings({alwaysOnTop:true})");await wait(200);results.floatOnRestored=window.isAlwaysOnTop();
  await window.webContents.executeJavaScript("window.dispatchEvent(new Event('island-local-music'))");await wait(60);results.localMusicMotion=await window.webContents.executeJavaScript("document.querySelector('.island').classList.contains('ok-flash')");
  await window.webContents.executeJavaScript("window.island.timer('toggle')");await wait(80);results.focusMotion=await window.webContents.executeJavaScript("document.querySelector('.island').classList.contains('focus-reacting')");setMode("compact");await wait(80);const firstBars=await window.webContents.executeJavaScript("[...document.querySelectorAll('.compact-face .signal.active i')].map(n=>getComputedStyle(n).transform).join('|')");await wait(170);const secondBars=await window.webContents.executeJavaScript("[...document.querySelectorAll('.compact-face .signal.active i')].map(n=>getComputedStyle(n).transform).join('|')");results.waveformBarsMove=firstBars!==secondBars;results.islandStaysStill=await window.webContents.executeJavaScript("getComputedStyle(document.querySelector('.island')).translate==='none'");setMode("expanded");await window.webContents.executeJavaScript("window.island.timer('reset')");
  await window.webContents.executeJavaScript("window.island.hide()");await wait(45);results.smoothHide=window.isVisible()&&window.getOpacity()>0&&window.getOpacity()<1;await wait(220);results.hideCompletes=!window.isVisible()&&window.getOpacity()===1;setMode("expanded");await wait(400);
  Object.assign(results, await translationSmoke(window));
  const dims = () => BrowserWindow.getAllWindows().filter(w => w !== window && w.webContents.getURL().includes("blur.html") && w.isVisible());
  await wait(800); results.dimmedWhileOpen = dims().length > 0 && (await dims()[0].webContents.executeJavaScript("document.querySelector(\"img\").classList.contains(\"on\")")) === true;
  setMode("compact"); await wait(900);
  results.collapsed = state().mode === "compact";
  await wait(600); results.undimmedAfter = dims().length === 0;
  // The blur must come back on every open, not just the first.
  setMode("expanded"); await wait(1700);
  results.dimmedSecondTime = dims().length > 0 && (await dims()[0].webContents.executeJavaScript("document.querySelector(\"img\").classList.contains(\"on\")")) === true;
  window.hide(); await wait(900);
  results.undimmedWhenHidden = dims().length === 0;
  setMode("compact"); await wait(900);
  await window.webContents.executeJavaScript("window.island.timer(\"toggle\").then(() => window.island.timer(\"toggle\"))"); await wait(300);
  results.saved = existsSync(state().dataFile) && !state().store.timer.running;
  await window.webContents.executeJavaScript("window.island.save({ notes: [{ id: \"n1\", title: \"Hi\", body: \"x\", pinned: false, checklist: false, updatedAt: 1 }] }).then(() => window.island.stickyOpen(\"n1\", { x: 300, y: 300 }))"); await wait(1500);
  const notes = () => BrowserWindow.getAllWindows().filter(w => w.webContents.getURL().includes("sticky=")); const sticky = notes()[0];
  results.stickyOpened = !!sticky && sticky.isVisible() && state().store.notes[0].sticky?.x === 260;
  if (sticky) { sticky.setPosition(500, 400); await wait(600); }
  results.stickyMoveSaved = state().store.notes[0].sticky?.x === 500;
  if (sticky) {
    state().store.notes[0].sticky = { x: 25000, y: 25000, width: 260, height: 240 };
    screen.emit("display-removed", {}, screen.getPrimaryDisplay());
    const b = sticky.getBounds(), a = screen.getDisplayMatching(b).workArea;
    results.stickyRecoveredAfterDisplayRemoval = b.x >= a.x && b.y >= a.y && b.x + b.width <= a.x + a.width && b.y + b.height <= a.y + a.height;
  }
  await window.webContents.executeJavaScript("window.island.stickyClose(\"n1\")"); await wait(400);
  results.stickyDocked = notes().length === 0 && !state().store.notes[0].sticky;
  // Phone companion: pair, refuse strangers, sync a note from the "phone", serve the page.
  const info = await window.webContents.executeJavaScript("window.island.settings({ companion: true }).then(() => window.island.companion())") as { url: string; qr: string };
  const base = info.url.replace(/#.*/, ""), pairing = info.url.split("#")[1] || "";
  results.companionRunning = !!base && info.qr.startsWith("data:image/png");
  const local = "http://127.0.0.1:" + new URL(base).port + "/";
  results.companionRejectsStrangers = (await fetch(local + "api/state")).status === 401;
  const posted = await fetch(local + "api/action", { method: "POST", headers: { "content-type": "application/json", authorization: "Bearer " + pairing }, body: JSON.stringify({ type: "note-save", note: { title: "From phone", body: "hello" } }) });
  await wait(400);
  results.companionSyncsNotes = posted.ok && state().store.notes.some(note => note.title === "From phone");
  const timerRequest = () => fetch(local + "api/action", { method: "POST", headers: { "content-type": "application/json", authorization: "Bearer " + pairing }, body: JSON.stringify({ type: "timer", action: "toggle", requestId: "smoke-timer-123" }) });
  await timerRequest();
  const timerAfterFirst = JSON.stringify(state().store.timer);
  await timerRequest();
  results.timerRetryDeduplicated = state().store.timer.running && JSON.stringify(state().store.timer) === timerAfterFirst;
  results.timerReceiptSaved = (await import("node:fs")).readFileSync(state().dataFile, "utf8").includes("smoke-timer-123");
  await window.webContents.executeJavaScript('window.island.timer("reset")');
  results.companionPage = (await (await fetch(local)).text()).includes("companion");
  // Discovery: the beacon a phone listens for must name this computer.
  const stateId = ((await (await fetch(local + "api/state", { headers: { authorization: "Bearer " + pairing } })).json()) as { serverId?: string }).serverId || "";
  results.companionBeacon = await new Promise<boolean>(resolve => {
    const socket = createSocket({ type: "udp4", reuseAddr: true });
    const done = (value: boolean) => { try { socket.close(); } catch { /* closed */ } resolve(value); };
    socket.on("message", data => { try { const beacon = JSON.parse(String(data)); if (beacon.app === "island-desk" && beacon.id === stateId && stateId) done(true); } catch { /* ignore */ } });
    socket.on("error", () => done(false));
    socket.bind(Number(process.env.ISLAND_DESK_BEACON_PORT));
    setTimeout(() => done(false), 5000);
  });
  // Wi-Fi pairing, phone notifications in the island, and the live announcement.
  const paired = await fetch(local + "api/pair-request", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ device: "Test Phone" }) });
  const pairBody = await paired.json() as { token?: string };
  results.wifiPairing = paired.ok && pairBody.token === pairing;
  await wait(5600); // let the "Phone connected" announcement finish
  await fetch(local + "api/action", { method: "POST", headers: { "content-type": "application/json", authorization: "Bearer " + pairing }, body: JSON.stringify({ type: "phone-notifications", device: "Test Phone", items: [{ key: "k1", app: "Gmail", title: "Sara Ahmed", text: "The contract is ready to sign", time: Date.now(), icon: "" }] }) });
  await wait(700);
  const feed = await window.webContents.executeJavaScript("window.island.phone()") as { connected: boolean; items: unknown[] };
  results.phoneNotificationsOnDesktop = feed.connected && feed.items.length === 1;
  results.liveIslandReacts = (await window.webContents.executeJavaScript("(document.querySelector('.live-card')?.textContent || '').includes('Sara Ahmed')")) === true;
  if (process.env.SHOT) { const img = await window.webContents.capturePage(); const z = img.getSize(); (await import("node:fs")).writeFileSync(process.env.SHOT, img.crop({ x: Math.round(z.width * 0.28), y: 0, width: Math.round(z.width * 0.44), height: Math.round(z.height * 0.11) }).toPNG()); }
  const openDialog = dialog.showOpenDialog, messageDialog = dialog.showMessageBox;
  const backupFile = state().dataFile + ".test-import.json";
  try {
    dialog.showOpenDialog = (async () => ({ canceled: false, filePaths: [backupFile] })) as typeof dialog.showOpenDialog;
    dialog.showMessageBox = (async () => ({ response: 1, checkboxChecked: false })) as typeof dialog.showMessageBox;
    const backup = JSON.parse(JSON.stringify(state().store)) as Store;
    backup.settings.companion = false;
    writeFileSync(backupFile, JSON.stringify(backup));
    await window.webContents.executeJavaScript("window.island.backupImport()");
    results.importStopsCompanion = (await window.webContents.executeJavaScript("window.island.companion()") as { running: boolean }).running === false;
    backup.settings.companion = true;
    writeFileSync(backupFile, JSON.stringify(backup));
    await window.webContents.executeJavaScript("window.island.backupImport()");
    results.importStartsCompanion = (await window.webContents.executeJavaScript("window.island.companion()") as { running: boolean }).running === true;
  } finally { dialog.showOpenDialog = openDialog; dialog.showMessageBox = messageDialog; }
  console.log("DISPLAY phone=" + base);
  console.log("DISPLAY " + JSON.stringify(await window.webContents.executeJavaScript("window.island.display().then(r => r, e => String(e))")));
  console.log("SMOKE " + JSON.stringify(results));
  quit();
}
