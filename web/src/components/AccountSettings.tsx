import { useEffect, useState } from "react";
import { lang, setLang, t } from "../lib/i18n";
import { Icon } from "./Icon";
import { loadPack } from "../lib/mapPack";
import { searchMode, setSearchMode } from "../lib/mode";
import { heldClose, heldTimetable, holdClose, holdTimetable } from "../lib/prefer";
import { heldRefresh, holdRefresh } from "../lib/refresh";
import { HURRY_KMH, heldHurry, heldSpeed, holdHurry, holdSpeed } from "../lib/walking";
import { PasswordForm } from "./PasswordForm";
import { Speed } from "./Speed";
import { Toggle } from "./Toggle";
import { Why } from "./Why";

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

/** A setting the phone app has and a browser cannot: listed where the app
 * lists it, saying where it is, so the two clients' settings read alike */
function OnlyIn({ label }: { label: string }) {
  return (
    <p className="flex min-h-11 items-center justify-between gap-2 px-2 text-sm text-slate-400">
      <span>{label}</span>
      <span className="shrink-0 rounded-full px-2 py-0.5 text-xs ring-1 ring-hair">{t.phoneAppOnly}</span>
    </p>
  );
}

/** Everything that belongs to the account rather than to the map, in the
 * app's groups and order (docs/clients.md, One product): who you are, the
 * language, journeys, privacy, the server and account. Signing out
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
      <h2 className="mt-3 px-2 text-xs font-medium text-slate-400">{t.language}</h2>
      {(["uk", "en"] as const).map((l) => (
        // The app's row: the language chosen checked at the row's end, as a
        // fill marks what acts
        <button
          key={l}
          onClick={() => setLang(l)}
          aria-pressed={l === lang}
          className={`flex min-h-11 items-center rounded-md px-2 text-left text-sm hover:bg-raised/70 ${
            l === lang ? "text-accent" : "text-slate-300"
          }`}
        >
          {l === "uk" ? "Українська" : "English"}
          {l === lang && <Icon name="check" className="ml-auto size-4" />}
        </button>
      ))}
      <h2 className="mt-3 px-2 text-xs font-medium text-slate-400">{t.settingsJourneys}</h2>
      {/* One heading; the speed's label at the left and its stepper at the
          right end of one row, as the app's */}
      <div className="flex items-center justify-between gap-2 pl-2 pr-1">
        <p className="flex items-center text-sm text-slate-300">
          {t.walkSpeed}
          <Why why={t.walkSpeedHint} label={t.walkSpeed} />
        </p>
        <Speed
          kmh={speed}
          onKmh={(v) => {
            setSpeed(v);
            holdSpeed(v);
          }}
        />
      </div>
      <Toggle
        label={t.hurrySpeed}
        why={t.hurrySpeedHint}
        on={hurry !== null}
        onChange={(on) => keepHurry(on ? Math.min(speed + 1, HURRY_KMH.max) : null)}
        // Its pace on its row, not an unlabelled stepper under it
        // Shown while off too, dimmed at the pace turning it on sets: the
        // label reads with it, and turning it on moves nothing
        value={
          <span className={hurry === null ? "opacity-40" : undefined} inert={hurry === null}>
            <Speed kmh={hurry ?? Math.min(speed + 1, HURRY_KMH.max)} onKmh={keepHurry} range={HURRY_KMH} />
          </span>
        }
      />
      <Toggle
        label={t.closeOptions}
        why={t.closeOptionsHint}
        on={close}
        onChange={(on) => {
          setClose(on);
          holdClose(on);
        }}
      />
      <Toggle
        label={t.useTimetable}
        why={t.useTimetableHint}
        on={timetable}
        onChange={(on) => {
          setTimetable(on);
          holdTimetable(on);
        }}
      />
      <Toggle
        label={t.journeyRefresh}
        why={t.journeyRefreshHint}
        on={refresh}
        onChange={(on) => {
          setRefresh(on);
          holdRefresh(on);
        }}
      />
      <OnlyIn label={t.followAway} />
      <h2 className="mt-3 px-2 text-xs font-medium text-slate-400">{t.settingsPrivacy}</h2>
      <PrivateToggle />
      {searchMode() === "private" && <MapPackState />}
      {searchMode() === "private" && (
        <p className="px-2 text-xs text-slate-400">{t.reportsOff}</p>
      )}
      {p.passwordChange && (
        <>
          <h2 className="mt-3 px-2 text-xs font-medium text-slate-400">{t.settingsServer}</h2>
          <PasswordForm />
        </>
      )}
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
