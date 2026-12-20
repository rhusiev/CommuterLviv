import { THEMES, type Theme } from "../lib/theme";
import { t } from "../lib/i18n";
import { Toggle } from "./Toggle";

/** Everything that changes what the map draws, and nothing else: the overlays
 * as switches, the basemap as a choice, and whether the panels over it blur it.
 * The rule for what belongs here is that touching it changes the map behind
 * the panel while the panel is still open. */

type Props = {
  lines: boolean;
  onLines: (on: boolean) => void;
  traffic: boolean;
  onTraffic: (on: boolean) => void;
  theme: Theme;
  onTheme: (theme: Theme) => void;
  blur: boolean;
  onBlur: (on: boolean) => void;
  lowFloor: boolean;
  onLowFloor: (on: boolean) => void;
  /** Private mode: the basemap is the downloaded pack and traffic needs the
   *  live socket, so both stay but cannot be changed here */
  priv?: boolean;
};

const hint = "px-2 pb-1 text-xs text-slate-400";

export function LayersPanel(p: Props) {
  return (
    <div className="flex flex-col gap-1">
      <h2 className="mt-1 px-2 text-xs uppercase tracking-wide text-slate-400">
        {t.layers}
      </h2>
      <Toggle label={t.everyLine} on={p.lines} onChange={p.onLines} />
      <p className={hint}>{t.everyLineHint}</p>
      <Toggle label={t.traffic} on={p.traffic} onChange={p.onTraffic} disabled={p.priv} />
      <p className={hint}>{t.trafficHint}</p>
      <Toggle label={t.lowFloorSetting} on={p.lowFloor} onChange={p.onLowFloor} />
      <p className={hint}>{t.lowFloorHint}</p>
      <Toggle label={t.blur} on={p.blur} onChange={p.onBlur} />
      <p className={hint}>{t.blurHint}</p>
      <h2 className="mt-2 px-2 text-xs uppercase tracking-wide text-slate-400">
        {t.basemap}
      </h2>
      {THEMES.map((m) => (
        <button
          key={m.id}
          disabled={p.priv}
          onClick={() => p.onTheme(m)}
          className={`rounded-md px-2 py-1.5 text-left text-sm ${
            m.id === p.theme.id
              ? "bg-accent/15 text-accent"
              : "text-slate-300 hover:bg-raised/70"
          } ${p.priv ? "cursor-not-allowed opacity-50" : ""}`}
        >
          {t.themeNames[m.id]}
        </button>
      ))}
    </div>
  );
}
