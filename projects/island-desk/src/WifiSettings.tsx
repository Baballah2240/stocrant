import { useEffect, useState } from "react";
import { Icon } from "./icons";

export function WifiSettings({ read, open, report, className, compact = false }: {
  read: () => Promise<boolean | null>;
  open: () => Promise<void>;
  report: (message: string) => void;
  className: string;
  compact?: boolean;
}) {
  const [connected, setConnected] = useState<boolean | null | undefined>();
  useEffect(() => {
    let active = true;
    let reading = false;
    const refresh = async () => {
      if (reading || document.hidden) return;
      reading = true;
      const status = await read().catch(() => null);
      if (active) setConnected(status);
      reading = false;
    };
    void refresh();
    const timer = setInterval(refresh, 5000);
    document.addEventListener("visibilitychange", refresh);
    window.addEventListener("focus", refresh);
    return () => {
      active = false;
      clearInterval(timer);
      document.removeEventListener("visibilitychange", refresh);
      window.removeEventListener("focus", refresh);
    };
  }, [read]);

  const status = connected === true ? "Connected" : connected === false ? "Not connected" : connected === undefined ? "Checking" : "Unavailable";
  const action = compact && connected === false ? "Connect to Wi-Fi" : "Open Wi-Fi settings";
  return <button type="button" className={className} aria-label={`${action}. Wi-Fi ${status.toLowerCase()}.`}
    title={compact ? action : undefined} data-connection={compact ? connected == null ? "unknown" : connected ? "connected" : "disconnected" : undefined}
    onClick={() => void open().catch(() => report("Could not open Wi-Fi settings."))}>
    <Icon name="wifi" size={compact ? 14 : 16}/>
    {compact && <span className="wifi-status-indicator" aria-hidden="true"/>}
    <span aria-live="polite">{compact ? status : `Wi-Fi · ${status}`}</span>
    {compact && connected === false && <strong>Connect</strong>}
  </button>;
}
