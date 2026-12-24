import { useCallback, useEffect, useRef, useState } from "react";
import { accountsRequired, api, cachedCatalog, ApiError } from "./api";
import { t } from "./i18n";
import { loadWatched, saveWatched } from "./lines";
import { searchMode } from "./mode";
import { clearLocalSets, guestAdoption, isSetVariant, loadLocalSets, saveLocalSets } from "./localSets";
import type { Me, Place, RouteSet, Sets } from "./types";

/** The username last signed in with, kept on the device: private mode asks
 * `/api/me` only for the name, so this is how its account area still names
 * who is signed in. Cleared on sign-out. */
const USER_KEY = "commuterlviv.lastUser";

const lastUser = (): string | null => {
  try {
    return localStorage.getItem(USER_KEY);
  } catch {
    return null;
  }
};

/** The account signed in and what it keeps on the server - route sets, pins
 * and places - with the routes picked and the line that says what failed.
 * `linked` are the routes the address named when the page opened: they win
 * over the routes watched when the page was last left, kept on the device,
 * and those over the account's active set, which decides only before anything
 * was kept.
 *
 * A guest keeps the same lists on the device instead of the server, in the
 * same shapes: nobody is signed in on an optional-accounts service (a 401),
 * or the network failed but a catalog is held (an offline start). Private
 * mode is always local: it asks `/api/me` for the name and never asks
 * `/api/sets`, `/api/pins` or `/api/places`. `guest` says no session is signed
 * in; a remembered name may still be shown beside it. */
export function useSession(linked: string[] | null) {
  /** Undefined while asking, null when signed out */
  const [me, setMe] = useState<Me | null | undefined>(undefined);
  const [guest, setGuest] = useState(false);
  /** Read once: toggling the mode reloads the page, so it cannot change here */
  const [priv] = useState(() => searchMode() === "private");
  const [picked, setPicked] = useState<Set<string>>(() => new Set(linked ?? loadWatched() ?? []));
  const [sets, setSets] = useState<RouteSet[]>([]);
  const [active, setActive] = useState<string | null>(null);
  const [pinIds, setPinIds] = useState<string[]>([]);
  const [places, setPlaces] = useState<Place[]>([]);
  const [notice, setNotice] = useState<string | null>(null);
  /** The session as of this render, for callbacks that must not be rebuilt */
  const meRef = useRef(me);
  useEffect(() => {
    meRef.current = me;
  }, [me]);

  const applyLocal = useCallback(
    (local: Sets, name: string) => {
      setMe({ username: name, sets: local });
      setSets(local.sets);
      setActive(local.active);
      const set = local.sets.find((s) => s.id === local.active);
      if (set && linked === null && loadWatched() === null) setPicked(new Set(set.routes));
      setPinIds(local.pins);
      setPlaces(local.places);
      setNotice(null);
    },
    [linked],
  );

  const asGuest = useCallback(() => {
    setGuest(true);
    applyLocal(loadLocalSets(), "");
  }, [applyLocal]);

  const failed = useCallback(
    (err: unknown) => {
      if (err instanceof ApiError && err.status === 401) {
        // Optional accounts: a 401 is a guest, with nothing synced
        if (!accountsRequired()) {
          asGuest();
          return;
        }
        setMe(null);
        return;
      }
      if (!(err instanceof ApiError) && cachedCatalog() !== null) {
        // Only the first load settles a guest from the held city. A later
        // failure must not move a signed-in rider onto the guest lists, but
        // Back from a sign-in screen may return a guest where one is allowed.
        const guestBack =
          meRef.current === undefined ||
          (meRef.current === null &&
            (searchMode() === "private" || !accountsRequired()));
        if (guestBack) asGuest();
        else setNotice(t.noService);
        return;
      }
      setNotice(err instanceof Error ? err.message : t.noService);
    },
    [asGuest],
  );

  const load = useCallback(() => {
    if (searchMode() === "private") {
      // An account action is allowed privately: know who is signed in, so
      // their name and the sign-in path survive, but keep the lists local.
      // A refusal or a network failure leaves a guest home, with the
      // remembered name shown and the lists that name kept on disk.
      const remembered = lastUser();
      const local = () => {
        setGuest(true);
        applyLocal(loadLocalSets(remembered), remembered ?? "");
      };
      return api.me().then((who) => {
        try {
          localStorage.setItem(USER_KEY, who.username);
        } catch {
          // the name simply will not survive a reload
        }
        setGuest(false);
        applyLocal(loadLocalSets(who.username), who.username);
      }, local);
    }
    return api.me().then(async (who) => {
      try {
        localStorage.setItem(USER_KEY, who.username);
      } catch {
        // The name simply will not survive a reload
      }
      setGuest(false);
      // Guest lists kept on this device are adopted into the account, so
      // signing in does not make them vanish: uploaded once, then the guest
      // copy is dropped. A failed adoption keeps the guest copy and the
      // account's lists, and the next load tries again
      let lists = who.sets;
      const guestLists = loadLocalSets();
      const adopt = guestAdoption(who.sets, guestLists);
      if (adopt) {
        try {
          if (adopt.pins.length !== who.sets.pins.length) await api.setPins(adopt.pins);
          if (adopt.places.length !== who.sets.places.length) await api.setPlaces(adopt.places);
          for (const s of adopt.create) await api.createSet(s.name, s.routes);
          lists = await api.sets();
          // The guest copy is dropped only once its active set is resolved
          // too: an uploaded set we cannot find again keeps the copy for
          // the next load, whose adoption recognizes it by name and routes
          let resolved = true;
          if (!lists.active && guestLists.active) {
            const held = guestLists.sets.find((s) => s.id === guestLists.active);
            const uploaded =
              held &&
              lists.sets.find(
                (s) =>
                  isSetVariant(s.name, held.name) &&
                  s.routes.length === held.routes.length &&
                  s.routes.every((r) => held.routes.includes(r)),
              );
            if (uploaded) {
              await api.activateSet(uploaded.id);
              lists = { ...lists, active: uploaded.id };
            } else if (held) {
              resolved = false;
            }
          }
          if (resolved) clearLocalSets();
        } catch {
          lists = who.sets;
        }
      }
      setMe({ ...who, sets: lists });
      setSets(lists.sets);
      setActive(lists.active);
      // The account's active set only decides when neither the link nor the
      // device names routes
      const set = lists.sets.find((s) => s.id === lists.active);
      if (set && linked === null && loadWatched() === null) setPicked(new Set(set.routes));
      setPinIds(lists.pins);
      setPlaces(lists.places);
      setNotice(null);
    }, failed);
  }, [failed, linked, applyLocal]);

  useEffect(() => {
    void load();
  }, [load]);

  // Kept once signed in, so the empty start before the account is known is
  // never kept over what the active set would give
  useEffect(() => {
    if (me) saveWatched([...picked].sort());
  }, [me, picked]);

  /** What the lists are kept as when nobody is signed in or private mode is on */
  const keepLocal = useCallback(
    (next: Sets) => {
      // The name on screen owns the lists. An online guest keeps none, so a
      // stale remembered name cannot take over on its first pin.
      saveLocalSets(next, me?.username);
      setMe({ username: me?.username ?? "", sets: next });
    },
    [me?.username],
  );

  /** A guest asks for the sign-in screen without dropping the lists it kept. */
  const signIn = useCallback(() => setMe(null), []);

  const signOut = async () => {
    // Signed out whether or not the request landed
    await api.logout().catch(() => undefined);
    const name = me?.username ?? "";
    try {
      localStorage.removeItem(USER_KEY);
    } catch {
      // Already gone
    }
    // A signed-in rider's local lists go with them; a guest's own stay.
    if (!guest) clearLocalSets(name);
    if (searchMode() === "private") {
      applyLocal(loadLocalSets(), "");
      setGuest(true);
    } else if (!accountsRequired()) {
      // An optional-account service keeps a guest home behind the sign-in
      setGuest(true);
      applyLocal(loadLocalSets(), "");
    } else {
      setMe(null);
      setGuest(false);
    }
  };

  const savePins = (ids: string[]) => {
    setPinIds(ids);
    if (priv || guest) {
      keepLocal({ sets, active, pins: ids, places });
      return;
    }
    // Optimistic: a failed save comes back at the next sign-in
    void api.setPins(ids).catch(() => undefined);
  };

  const keepPlaces = (next: Place[]) => {
    setPlaces(next);
    if (priv || guest) {
      keepLocal({ sets, active, pins: pinIds, places: next });
      return;
    }
    void api.setPlaces(next).catch(() => undefined);
  };

  const togglePicked = (id: string) =>
    setPicked((was) => {
      const next = new Set(was);
      if (!next.delete(id)) next.add(id);
      return next;
    });

  const refreshSets = async () => {
    if (priv || guest) return;
    const s = await api.sets();
    setSets(s.sets);
    setActive(s.active);
  };

  const keepSets = (nextSets: RouteSet[], nextActive: string | null) => {
    setSets(nextSets);
    setActive(nextActive);
    keepLocal({ sets: nextSets, active: nextActive, pins: pinIds, places });
  };

  const routeSets = {
    sets,
    active,
    activate: (s: RouteSet) => {
      setPicked(new Set(s.routes));
      setActive(s.id);
      if (priv || guest) {
        keepLocal({ sets, active: s.id, pins: pinIds, places });
        return;
      }
      void api.activateSet(s.id).catch(failed);
    },
    /** Exactly the routes of `ids` - every route, or none - which no saved
     *  set is */
    watchOnly: (ids: string[]) => {
      setPicked(new Set(ids));
      setActive(null);
      if (priv || guest) {
        keepLocal({ sets, active: null, pins: pinIds, places });
        return;
      }
      void api.activateSet(null).catch(failed);
    },
    create: async (name: string) => {
      if (priv || guest) {
        const id = `local-${Date.now()}`;
        keepSets(
          [...sets, { id, name, routes: [...picked], ord: sets.length }],
          id,
        );
        return;
      }
      const made = await api.createSet(name, [...picked]);
      await api.activateSet(made.id);
      await refreshSets();
    },
    update: async (s: RouteSet) => {
      if (priv || guest) {
        keepSets(
          sets.map((was) => (was.id === s.id ? { ...was, name: s.name, routes: [...picked] } : was)),
          active,
        );
        return;
      }
      await api.updateSet(s.id, s.name, [...picked]);
      await refreshSets();
    },
    /** The set keeps its routes, whatever is watched now */
    rename: async (s: RouteSet, name: string) => {
      if (priv || guest) {
        keepSets(
          sets.map((was) => (was.id === s.id ? { ...was, name } : was)),
          active,
        );
        return;
      }
      await api.updateSet(s.id, name, s.routes);
      await refreshSets();
    },
    remove: async (s: RouteSet) => {
      if (priv || guest) {
        const next = sets.filter((was) => was.id !== s.id);
        keepSets(next, active === s.id ? null : active);
        return;
      }
      await api.deleteSet(s.id);
      await refreshSets();
    },
  };

  return {
    me,
    guest,
    load,
    signIn,
    signOut,
    failed,
    notice,
    setNotice,
    picked,
    togglePicked,
    routeSets,
    pinIds,
    /** Only shown: for pins the server already has, or is being sent */
    showPins: setPinIds,
    savePins,
    places,
    keepPlaces,
  };
}
