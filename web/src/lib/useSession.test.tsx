/** A guest where nobody is signed in: a 401 on an optional-accounts service,
 * or a dead network over a held catalog. Private mode asks `/api/me` only
 * for the name; its lists stay local. Mounted for real, through `act`, with
 * fetch mocked. */

import { createElement } from "react";
import { beforeEach, describe, expect, test, vi } from "vitest";
import { act, create } from "react-test-renderer";

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);

import { api } from "./api";
import { setSearchMode } from "./mode";
import { useSession } from "./useSession";

type Session = ReturnType<typeof useSession>;

function Probe({ on }: { on: (s: Session) => void }) {
  on(useSession(null));
  return null;
}

/** The session as last rendered, and every URL fetch was asked for */
async function mounted(): Promise<{ session: () => Session; asked: string[] }> {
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
  box.renderer?.unmount();
  return { session: () => current!, asked };
}

const health = (accounts: boolean) =>
  new Response(JSON.stringify({ registration: "code", accounts }), { status: 200 });

const refused = () => new Response(JSON.stringify({ error: "sign in" }), { status: 401 });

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
