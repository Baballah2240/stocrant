import { useEffect, useRef, useState } from "react";
import type { DesktopBridge, DisplayState } from "../shared/bridge";
import { Icon } from "./icons";

const api = window.island;
type Report = (message: string) => void;

export function ChromeSearch() {
  const [query, setQuery] = useState("");
  const [working, setWorking] = useState(false);
  const [error, setError] = useState("");
  return <div className="chrome-search-field"><form className="chrome-search" role="search" onSubmit={event => {
    event.preventDefault();
    if (!query.trim() || working) return;
    setWorking(true);
    setError("");
    void api.chromeSearch(query).then(() => setQuery("")).catch(error => setError(error.message)).finally(() => setWorking(false));
  }}>
    <Icon name="search" size={16}/>
    <input type="search" aria-label="Search in Chrome" placeholder="Search in Chrome" maxLength={500}
      value={query} aria-describedby={error ? "chrome-search-error" : undefined} onChange={event => { setQuery(event.target.value); setError(""); }} />
    <button type="submit" aria-label="Open search in Chrome" disabled={working || !query.trim()}><Icon name="arrow" size={15}/></button>
  </form>{error && <p id="chrome-search-error" role="alert">{error}</p>}</div>;
}

export function QuickControls() {
  const [display, setDisplay] = useState<DisplayState | null>(null);
  const [light, setLight] = useState<number | null>(null);
  const [volume, setVolume] = useState<number | null>(null);
  const [nightBusy, setNightBusy] = useState(false);
  const [error, setError] = useState("");
  const brightnessDelay = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const volumeDelay = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const brightnessRevision = useRef(0);
  const volumeRevision = useRef(0);
  useEffect(() => {
    let active = true;
    void api.display().then(state => { if (active) { setDisplay(state); setLight(state.brightness); } }).catch(() => undefined);
    void api.volume().then(level => { if (active) setVolume(level); }).catch(() => undefined);
    return () => { active = false; };
  }, []);

  function adjust(kind: "light" | "volume", value: number) {
    setError("");
    const brightness = kind === "light";
    const setLevel = brightness ? setLight : setVolume;
    const delay = brightness ? brightnessDelay : volumeDelay;
    const revision = brightness ? brightnessRevision : volumeRevision;
    const request = ++revision.current;
    setLevel(value);
    clearTimeout(delay.current);
    delay.current = setTimeout(() => {
      const change = brightness ? api.setDisplay({ brightness: value }).then(state => state.brightness) : api.setVolume(value);
      void change.then(actual => { if (request === revision.current) setLevel(actual); }).catch(async failure => {
        if (request !== revision.current) return;
        setError(failure.message);
        const actual = await (brightness ? api.display().then(state => state.brightness) : api.volume()).catch(() => null);
        if (request === revision.current) setLevel(actual);
      });
    }, 220);
  }
  function night() {
    if (display?.nightLight == null || nightBusy) return;
    setNightBusy(true);
    setError("");
    void api.setDisplay({ nightLight: !display.nightLight }).then(setDisplay).catch(failure => setError(failure.message)).finally(() => setNightBusy(false));
  }
  function open(page: "power" | "bluetooth") {
    void api.openSystemSettings(page).catch(failure => setError(failure.message));
  }

  return <section className="preview-display quick-controls" aria-label="Quick controls">
    <label title={light === null ? "Windows brightness control is unavailable for this display" : "Screen brightness"}>
      <span className="control-label"><Icon name="sun" size={16}/>Brightness</span><input type="range" min={0} max={100} value={light ?? 0} disabled={light === null} aria-label="Screen brightness" onChange={event => adjust("light", Number(event.target.value))}/><output>{light === null ? "—" : `${light}%`}</output>
    </label>
    <label title={volume === null ? "Windows audio output is unavailable" : "Output volume"}>
      <span className="control-label"><Icon name="volume" size={16}/>Volume</span><input type="range" min={0} max={100} value={volume ?? 0} disabled={volume === null} aria-label="Output volume" onChange={event => adjust("volume", Number(event.target.value))}/><output>{volume === null ? "—" : `${volume}%`}</output>
    </label>
    <div className="quick-actions">
      <button className="night" disabled={display?.nightLight == null || nightBusy} onClick={night} aria-pressed={!!display?.nightLight}><Icon name="moon" size={15}/>Night light</button>
      <button className="night" onClick={() => open("power")} title="Open Windows Power & battery settings"><Icon name="energy" size={15}/>Battery mode</button>
      <button className="night" onClick={() => open("bluetooth")} title="Open Windows Bluetooth settings"><Icon name="bluetooth" size={15}/>Bluetooth</button>
    </div>
    {error && <p className="quick-error" role="status">{error}</p>}
  </section>;
}

export function WindowsNotificationSetting({ enabled, update, report }: { enabled: boolean; update: (enabled: boolean) => void; report: Report }) {
  const [status, setStatus] = useState<Awaited<ReturnType<DesktopBridge["windowsNotificationStatus"]>>>("checking");
  useEffect(() => {
    if (!enabled) return;
    let active = true;
    const refresh = () => void api.windowsNotificationStatus().then(value => { if (active) setStatus(value); }).catch(() => undefined);
    refresh();
    const timer = setInterval(refresh, 1600);
    return () => { active = false; clearInterval(timer); };
  }, [enabled]);
  return <>
    <label className="setting-toggle">
      <span><strong>Windows notification popups</strong><small>{!enabled ? "Show new PC notifications on the island." : status === "allowed" ? "Listening for new Windows notifications." : status === "checking" ? "Checking Windows access…" : status === "blocked" ? "Allow notification access in Windows Settings." : "Windows notification access is unavailable."}</small></span>
      <input type="checkbox" role="switch" aria-label="Windows notification popups" checked={enabled} onChange={event => { setStatus("checking"); update(event.target.checked); }}/>
    </label>
    {enabled && status !== "allowed" && <button className="settings-action" onClick={() => void api.openSystemSettings("notification-access").catch(error => report(error.message))}>Open notification access settings</button>}
  </>;
}
