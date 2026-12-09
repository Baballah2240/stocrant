import { app } from "electron";
import { spawn, type ChildProcess } from "node:child_process";
import { createInterface } from "node:readline";
import { fileURLToPath } from "node:url";
import { join } from "node:path";
import type { Activity, DesktopBridge } from "../shared/bridge.js";

let helper: ChildProcess | undefined;
let status: Awaited<ReturnType<DesktopBridge["windowsNotificationStatus"]>> = "unavailable";

export const notificationStatus = () => status;

export function watchWindowsNotifications(enabled: boolean, announce: (activity: Activity) => void) {
  if (!enabled || process.platform !== "win32") {
    const child = helper;
    helper = undefined;
    child?.kill();
    status = "unavailable";
    return;
  }
  if (helper) return;
  status = "checking";
  const path = app.isPackaged ? join(process.resourcesPath, "notifications.ps1") : fileURLToPath(new URL("../../electron/notifications.ps1", import.meta.url));
  const child = spawn("powershell.exe", ["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", path], {
    windowsHide: true, stdio: ["ignore", "pipe", "ignore"],
  });
  helper = child;
  const stop = () => { if (helper === child) { helper = undefined; status = "unavailable"; } };
  child.once("error", stop);
  child.once("exit", stop);
  createInterface({ input: child.stdout }).on("line", line => {
    if (helper !== child) return;
    try {
      const value = JSON.parse(line);
      if (value.status === "allowed" || value.status === "blocked" || value.status === "unavailable") status = value.status;
      else if (typeof value.title === "string" && typeof value.text === "string" && typeof value.app === "string") {
        announce({ kind: "windows", title: value.title.slice(0, 180), text: [value.app, value.text].filter(Boolean).join(" · ").slice(0, 360) });
      }
    } catch { /* Ignore incomplete helper output. */ }
  });
}
