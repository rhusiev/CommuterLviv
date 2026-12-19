import { useEffect, useState } from "react";
import { lang, setLang, t } from "../lib/i18n";
import { loadPack } from "../lib/mapPack";
import { searchMode, setSearchMode } from "../lib/mode";
import { heldClose, heldTimetable, holdClose, holdTimetable } from "../lib/prefer";
import { heldRefresh, holdRefresh } from "../lib/refresh";
import { HURRY_KMH, heldHurry, heldSpeed, holdHurry, holdSpeed } from "../lib/walking";
import { PasswordForm } from "./PasswordForm";
import { Speed } from "./Speed";
import { Toggle } from "./Toggle";

/** The private switch, for the account sheet and the layers menu alike:
 * plans on this device, sends no location or destination. Toggling reloads
 * the page, which is the simplest reliable way to rebuild the socket and the
 * planner. */
export function PrivateToggle() {
  const [priv, setPriv] = useState(() => searchMode() === "private");
  return (
    <>
      <Toggle
        label={t.privateMode}
        on={priv}
        onChange={(on) => {
          setPriv(on);
          setSearchMode(on ? "private" : "online");
          location.reload();
        }}
      />
      <p className="px-2 text-xs text-slate-400">{t.privateHint}</p>
    </>
  );
}

/** Whether the basemap pack is on the device, read without asking the
 * network: private mode draws from it, so the account sheet says whether it
 * is downloaded. The map tab downloads it; this only reports. */
function MapPackState() {
  const [state, setState] = useState<{ size: number } | false | null>(null);
  useEffect(() => {
    let kept = true;
    void loadPack().then((pack) => {
      if (kept) setState(pack ? { size: pack.size } : false);
    });
    return () => {
      kept = false;
    };
  }, []);
  if (state === null) return null;
  return (
    <p className="px-2 text-xs text-slate-400">
      {state === false ? t.mapNotDownloaded : `${t.mapDownloaded} · ${(state.size / 1e6).toFixed(1)} MB`}
    </p>
  );
}

/** Everything that belongs to the account rather than to the map. Signing out
 * sits below a rule, so it is never the click next to anything else. */

type Props = {
  passwordChange: boolean;
  onOut: () => void;
  /** Nobody is signed in: the lists live on this device */
  guest?: boolean;
  onSignIn?: () => void;
};

export function AccountSettings(p: Props) {
  const [speed, setSpeed] = useState(heldSpeed);
  const [hurry, setHurry] = useState(heldHurry);
  const [close, setClose] = useState(heldClose);
  const [timetable, setTimetable] = useState(heldTimetable);
  const [refresh, setRefresh] = useState(heldRefresh);
  const keepHurry = (v: number | null) => {
    setHurry(v);
    holdHurry(v);
  };
  return (
    <div className="flex flex-col gap-1">
      {p.guest ? (
        <>
          <p className="px-2 text-xs text-slate-400">{t.guestHint}</p>
          {p.onSignIn && (
            <button
              onClick={p.onSignIn}
              className="rounded-md px-2 py-1.5 text-left text-sm text-accent hover:bg-raised/70"
            >
              {t.signIn}
            </button>
          )}
        </>
      ) : (
        searchMode() === "private" && (
          <p className="px-2 text-xs text-slate-400">{t.syncOff}</p>
        )
      )}
      {searchMode() === "private" && <MapPackState />}
      <h2 className="mt-1 px-2 text-xs uppercase tracking-wide text-slate-400">
        {t.settings}
      </h2>
      <h2 className="mt-1 px-2 text-xs uppercase tracking-wide text-slate-400">
        {t.language}
      </h2>
      {(["uk", "en"] as const).map((l) => (
        <button
          key={l}
          onClick={() => setLang(l)}
          className={`rounded-md px-2 py-1.5 text-left text-sm ${
            l === lang ? "bg-accent/15 text-accent" : "text-slate-300 hover:bg-raised/70"
          }`}
        >
          {l === "uk" ? "Українська" : "English"}
        </button>
      ))}
      <h2 className="mt-1 px-2 text-xs uppercase tracking-wide text-slate-400">
        {t.walkSpeed}
      </h2>
      <div className="px-1">
        <Speed
          kmh={speed}
          onKmh={(v) => {
            setSpeed(v);
            holdSpeed(v);
          }}
        />
      </div>
      <p className="px-2 text-xs text-slate-400">{t.walkSpeedHint}</p>
      <h2 className="mt-1 px-2 text-xs uppercase tracking-wide text-slate-400">
        {t.hurrySpeed}
      </h2>
      <div className="flex items-center gap-2 px-1">
        {hurry === null ? (
          <button
            onClick={() => keepHurry(Math.min(speed + 1, HURRY_KMH.max))}
            className="btn-quiet px-2 text-sm"
          >
            {t.hurryOn}
          </button>
        ) : (
          <>
            <Speed kmh={hurry} onKmh={keepHurry} range={HURRY_KMH} />
            <button onClick={() => keepHurry(null)} className="btn-quiet px-2 text-sm">
              {t.hurryOff}
            </button>
          </>
        )}
      </div>
      <p className="px-2 text-xs text-slate-400">{t.hurrySpeedHint}</p>
      <Toggle
        label={t.closeOptions}
        on={close}
        onChange={(on) => {
          setClose(on);
          holdClose(on);
        }}
      />
      <p className="px-2 text-xs text-slate-400">{t.closeOptionsHint}</p>
      <Toggle
        label={t.useTimetable}
        on={timetable}
        onChange={(on) => {
          setTimetable(on);
          holdTimetable(on);
        }}
      />
      <p className="px-2 text-xs text-slate-400">{t.useTimetableHint}</p>
      <Toggle
        label={t.journeyRefresh}
        on={refresh}
        onChange={(on) => {
          setRefresh(on);
          holdRefresh(on);
        }}
      />
      <p className="px-2 text-xs text-slate-400">{t.journeyRefreshHint}</p>
      <PrivateToggle />
      {searchMode() === "private" && (
        <p className="px-2 text-xs text-slate-400">{t.reportsOff}</p>
      )}
      {p.passwordChange && <PasswordForm />}
      {!p.guest && (
        <>
          <hr className="my-1 border-hair" />
          <button
            onClick={p.onOut}
            className="rounded-md px-2 py-1.5 text-left text-sm text-rose-300 hover:bg-raised/70"
          >
            {t.signOut}
          </button>
        </>
      )}
    </div>
  );
}
