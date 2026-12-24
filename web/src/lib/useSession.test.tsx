/** A guest where nobody is signed in: a 401 on an optional-accounts service,
 * or a dead network over a held catalog. Private mode asks `/api/me` only
 * for the name; its lists stay local. Mounted for real, through `act`, with
 * fetch mocked. */

import { createElement } from "react";
import { beforeEach, describe, expect, test, vi } from "vitest";
import { act, create } from "react-test-renderer";

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);

import { api } from "./api";
import { loadLocalSets, saveLocalSets } from "./localSets";
import { setSearchMode } from "./mode";
import { useSession } from "./useSession";

type Session = ReturnType<typeof useSession>;

function Probe({ on }: { on: (s: Session) => void }) {
  on(useSession(null));
  return null;
}

/** The session as last rendered, and every URL fetch was asked for */
async function mounted(): Promise<{
  session: () => Session;
  asked: string[];
  unmount: () => void;
}> {
  let current: Session | null = null;
  const asked: string[] = [];
  const prev = globalThis.fetch;
  const wrapped = vi.fn(async (url: string) => {
    asked.push(url);
    return prev(url);
  });
  vi.stubGlobal("fetch", wrapped);
  const box: { renderer: { unmount: () => void } | null } = { renderer: null };
  await act(async () => {
    box.renderer = create(createElement(Probe, { on: (s: Session) => (current = s) }));
  });
  return {
    session: () => current!,
    asked,
    unmount: () => box.renderer?.unmount(),
  };
}

const health = (accounts: boolean) =>
  new Response(JSON.stringify({ registration: "code", accounts }), { status: 200 });

const refused = () => new Response(JSON.stringify({ error: "sign in" }), { status: 401 });

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status });

const signedIn = (username: string) =>
  json({
    username,
    sets: { sets: [], active: null, pins: [], places: [] },
    password_change: false,
  });

beforeEach(() => {
  vi.restoreAllMocks();
  setSearchMode("online");
});

describe("guest session", () => {
  test("a 401 is a guest when accounts are optional", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string) => (url.endsWith("/api/health") ? health(false) : refused())),
    );
    // Optional accounts, as `/api/health` says
    expect(await api.health()).toEqual(expect.objectContaining({ accounts: false }));

    const { session, asked } = await mounted();
    expect(session().guest).toBe(true);
    expect(session().me).not.toBeNull();
    expect(session().me).not.toBeUndefined();
    // Nobody signed in, so no sets, pins or places are asked for
    expect(
      asked.filter(
        (u) => u.includes("/api/sets") || u.includes("/api/pins") || u.includes("/api/places"),
      ),
    ).toEqual([]);
  });

  test("a 401 is a sign-in when accounts are required", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string) => (url.endsWith("/api/health") ? health(true) : refused())),
    );
    expect(await api.health()).toEqual(expect.objectContaining({ accounts: true }));

    const { session } = await mounted();
    expect(session().guest).toBe(false);
    expect(session().me).toBeNull();
  });

  test("a dead network over a held catalog is a guest", async () => {
    localStorage.setItem(
      "commuterlviv.catalog",
      JSON.stringify({ tag: '"city-1"', data: { routes: [], stops: [] } }),
    );
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => {
        throw new TypeError("offline");
      }),
    );

    const { session } = await mounted();
    expect(session().guest).toBe(true);
    expect(session().me).not.toBeNull();
  });

  test("a private session that expired is a guest, with the name kept", async () => {
    setSearchMode("private");
    localStorage.setItem("commuterlviv.lastUser", "olena");
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => refused()),
    );

    const { session, asked } = await mounted();
    expect(asked).toEqual(["/api/me"]);
    // Nothing is signed in, so the account area offers a sign-in; the name
    // stays for display, and the local lists are kept.
    expect(session().guest).toBe(true);
    expect(session().me?.username).toBe("olena");
  });

  test("a private network failure is a guest, with the name kept", async () => {
    setSearchMode("private");
    localStorage.setItem("commuterlviv.lastUser", "olena");
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => {
        throw new TypeError("offline");
      }),
    );

    const { session, asked } = await mounted();
    expect(asked).toEqual(["/api/me"]);
    expect(session().guest).toBe(true);
    expect(session().me?.username).toBe("olena");
  });

  test("a private guest asks to sign in without dropping its lists", async () => {
    setSearchMode("private");
    localStorage.setItem("commuterlviv.lastUser", "olena");
    const kept = { sets: [], active: null, pins: ["p1"], places: [] };
    saveLocalSets(kept, "olena");
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => refused()),
    );
    const { session } = await mounted();

    await act(async () => {
      session().signIn();
    });
    expect(session().me).toBeNull();
    expect(loadLocalSets("olena")).toEqual(kept);
  });

  test("an expired private guest signs out to the guest lists", async () => {
    setSearchMode("private");
    localStorage.setItem("commuterlviv.lastUser", "olena");
    const guest = { sets: [], active: null, pins: ["g"], places: [] };
    const rider = { sets: [], active: null, pins: ["o"], places: [] };
    saveLocalSets(guest);
    saveLocalSets(rider, "olena");
    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string) =>
        url.endsWith("/api/logout") ? new Response(null, { status: 204 }) : refused(),
      ),
    );
    const { session } = await mounted();
    expect(session().pinIds).toEqual(["o"]);

    await act(async () => {
      await session().signOut();
    });
    expect(session().pinIds).toEqual(["g"]);
    // The expired account is a guest, so its local lists stay for its next
    // sign-in; the guest lists are back on screen.
    expect(loadLocalSets("olena")).toEqual(rider);
    expect(session().guest).toBe(true);
  });

  test("a signed-in private sign-out drops only that rider's lists", async () => {
    setSearchMode("private");
    localStorage.setItem("commuterlviv.lastUser", "olena");
    const guest = { sets: [], active: null, pins: ["g"], places: [] };
    const rider = { sets: [], active: null, pins: ["o"], places: [] };
    saveLocalSets(guest);
    saveLocalSets(rider, "olena");
    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string) =>
        url.endsWith("/api/logout") ? new Response(null, { status: 204 }) : signedIn("olena"),
      ),
    );
    const { session } = await mounted();
    expect(session().guest).toBe(false);
    expect(session().pinIds).toEqual(["o"]);

    await act(async () => {
      await session().signOut();
    });
    expect(loadLocalSets("olena")).toEqual({ sets: [], active: null, pins: [], places: [] });
    expect(loadLocalSets()).toEqual(guest);
    expect(session().pinIds).toEqual(["g"]);
  });

  test("a failed load after Sign in returns an optional guest home", async () => {
    localStorage.setItem(
      "commuterlviv.catalog",
      JSON.stringify({ tag: '"city-1"', data: { routes: [], stops: [] } }),
    );
    let meCalls = 0;
    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string) => {
        if (url.endsWith("/api/health")) return health(false);
        if (!url.endsWith("/api/me")) return new Response(null, { status: 204 });
        meCalls++;
        if (meCalls === 1) return refused();
        throw new TypeError("offline");
      }),
    );
    expect(await api.health()).toEqual(expect.objectContaining({ accounts: false }));
    const { session } = await mounted();
    expect(session().guest).toBe(true);

    await act(async () => {
      session().signIn();
    });
    expect(session().me).toBeNull();

    await act(async () => {
      await session().load();
    });
    // Signing in needs the network; Back still returns the guest home
    expect(session().guest).toBe(true);
    expect(session().me?.username).toBe("");
  });

  test("a later network failure keeps the signed-in lists", async () => {
    setSearchMode("private");
    localStorage.setItem("commuterlviv.lastUser", "olena");
    saveLocalSets({ sets: [], active: null, pins: ["o"], places: [] }, "olena");
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => signedIn("olena")),
    );
    const { session } = await mounted();
    expect(session().guest).toBe(false);
    expect(session().pinIds).toEqual(["o"]);

    await act(async () => {
      session().failed(new TypeError("offline"));
    });
    // A failed layer or set refresh must not move A onto the guest key
    expect(session().guest).toBe(false);
    expect(session().pinIds).toEqual(["o"]);
  });

  test("an optional-account sign-out returns the guest home", async () => {
    localStorage.setItem("commuterlviv.lastUser", "olena");
    const guest = { sets: [], active: null, pins: ["g"], places: [] };
    saveLocalSets(guest);
    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string) => {
        if (url.endsWith("/api/health")) return health(false);
        if (url.endsWith("/api/logout")) return new Response(null, { status: 204 });
        return signedIn("olena");
      }),
    );
    expect(await api.health()).toEqual(expect.objectContaining({ accounts: false }));
    const { session } = await mounted();
    expect(session().guest).toBe(false);

    await act(async () => {
      await session().signOut();
    });
    // No sign-in wall: the guest home is already usable with its own lists
    expect(session().guest).toBe(true);
    expect(session().me?.username).toBe("");
    expect(session().pinIds).toEqual(["g"]);
  });

  test("an online guest keeps a pin on the guest key", async () => {
    localStorage.setItem("commuterlviv.lastUser", "olena");
    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string) => (url.endsWith("/api/health") ? health(false) : refused())),
    );
    expect(await api.health()).toEqual(expect.objectContaining({ accounts: false }));
    const { session } = await mounted();
    expect(session().guest).toBe(true);
    expect(session().me?.username).toBe("");

    await act(async () => {
      session().savePins(["p1"]);
    });
    expect(loadLocalSets().pins).toEqual(["p1"]);
    expect(loadLocalSets("olena").pins).toEqual([]);
  });

  test("private mode asks only who is signed in, never the lists", async () => {
    setSearchMode("private");
    const calls: string[] = [];
    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string) => {
        calls.push(url);
        return refused();
      }),
    );

    const { session } = await mounted();
    expect(calls).toEqual(["/api/me"]);
    expect(session().me).not.toBeNull();
    expect(session().guest).toBe(true);
  });
});

describe("route sets", () => {
  test("a rename keeps the set's own routes, not what is watched now", async () => {
    const work = { id: "w", name: "Work", routes: ["r2"], ord: 0 };
    const lists = { sets: [work], active: null, pins: [], places: [] };
    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string) =>
        url.endsWith("/api/sets") ? json(lists) : json({ username: "olena", sets: lists, password_change: false }),
      ),
    );
    const put = vi.spyOn(api, "updateSet").mockResolvedValue({ ...work, name: "Office" });
    const { session } = await mounted();
    await act(async () => {
      session().togglePicked("r1");
    });

    await act(async () => {
      await session().routeSets.rename(work, "Office");
    });
    expect(put).toHaveBeenCalledWith("w", "Office", ["r2"]);
  });
});
