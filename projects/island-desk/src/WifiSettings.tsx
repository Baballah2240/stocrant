import { useEffect, useState } from "react";
import { Icon } from "./icons";

export function WifiSettings({ read, open, report, className }: {
  read: () => Promise<boolean | null>;
  open: () => Promise<void>;
  report: (message: string) => void;
  className: string;
}) {
  const [connected, setConnected] = useState<boolean | null>(null);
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

  const status = connected === null ? "Status unavailable" : connected ? "Connected" : "Disconnected";
  return <button type="button" className={className} aria-label={`Open Wi-Fi settings. Wi-Fi ${status.toLowerCase()}.`}
    onClick={() => void open().catch(() => report("Could not open Wi-Fi settings."))}>
    <Icon name="wifi" size={16}/><span aria-live="polite">Wi-Fi · {status}</span>
  </button>;
}
