import { allows, PrivateRequest, searchMode } from "./mode";
import { readJson, writeJson } from "./storage";
import type {
  Catalog,
  Found,
  Journey,
  Me,
  Place,
  Plan,
  RouteSet,
  Sets,
  Shapes,
  Streets,
  Traffic,
  VehicleStops,
} from "./types";

/** Same origin by default: Vite proxies `/api` and `/ws` in development, so the
 * session cookie is first-party either way. */
export const BASE = import.meta.env.VITE_API_URL ?? "";

/** The server's default model epoch: what it predicts changes no faster, so
 * what is polled is asked for again on it */
export const EPOCH_MS = 60_000;

type Failure = { error?: string; retry?: number; preparing?: boolean };

export class ApiError extends Error {
  constructor(
    message: string,
    readonly status: number,
    readonly retry?: number,
    /** The planner is on its way, not missing */
    readonly preparing = false,
  ) {
    super(message);
  }
}

function csrf(): string {
  // The service prefixes the name with __Host- when it sets secure cookies
  for (const part of document.cookie.split("; ")) {
    const eq = part.indexOf("=");
    const name = part.slice(0, eq);
    if (name === "lp_csrf" || name === "__Host-lp_csrf") return part.slice(eq + 1);
  }
  return "";
}

async function call<T>(path: string, options: RequestInit = {}): Promise<T> {
  const method = options.method ?? "GET";
  if (!allows(searchMode(), method, path)) throw new PrivateRequest(method, path);
  const unsafe = method !== "GET";
  const res = await fetch(BASE + path, {
    ...options,
    credentials: "include",
    headers: {
      ...(options.body ? { "Content-Type": "application/json" } : {}),
      ...(unsafe ? { "X-CSRF-Token": csrf() } : {}),
      ...options.headers,
    },
  });
  const text = await res.text();
  const data = (text ? JSON.parse(text) : null) as (T & Failure) | null;
  if (!res.ok)
    throw new ApiError(data?.error ?? res.statusText, res.status, data?.retry, data?.preparing);
  return data as T;
}

const post = <T>(path: string, body?: unknown) =>
  call<T>(path, { method: "POST", body: body === undefined ? undefined : JSON.stringify(body) });

/** What a client asks before anyone is signed in: does the city need an
 * account? False lets a rider go on as a guest, with nothing synced. */
let accounts = true;
export const accountsRequired = () => accounts;

export const api = {
  me: (): Promise<Me> => call("/api/me"),
  login: (username: string, password: string, remember: boolean): Promise<{ sets: Sets }> =>
    post("/api/login", { username, password, remember }),
  register: (
    code: string,
    username: string,
    password: string,
    remember: boolean,
  ): Promise<{ sets: Sets }> =>
    // No code posts to the codeless route, which only a server with
    // registration `open` accepts
    post(code ? `/api/register/${encodeURIComponent(code)}` : "/api/register", {
      username,
      password,
      remember,
    }),
  /** The one endpoint readable before sign-in */
  health: async (): Promise<{ registration?: string; tiles?: boolean; accounts?: boolean }> => {
    const h = await call<{ registration?: string; tiles?: boolean; accounts?: boolean }>("/api/health");
    accounts = h.accounts ?? true;
    return h;
  },
  logout: () => post<void>("/api/logout"),
  password: (oldPassword: string, newPassword: string) =>
    post<void>("/api/password", { old: oldPassword, new: newPassword }),

  sets: (): Promise<Sets> => call("/api/sets"),
  /** Pinned stops by feed id: the catalog is rebuilt whenever the city's feed
   * changes, so a stored index quietly becomes a different stop. */
  setPins: (pins: string[]): Promise<{ pins: string[] }> => post("/api/pins", { pins }),
  /** The whole list, every time: the name is the identity server-side, so a
   * rename is the old one dropped and the new one saved in one write */
  setPlaces: (places: Place[]): Promise<{ places: Place[] }> => post("/api/places", { places }),
  createSet: (name: string, routes: string[]): Promise<RouteSet> =>
    post("/api/sets", { name, routes }),
  updateSet: (id: string, name: string, routes: string[]): Promise<RouteSet> =>
    call(`/api/sets/${id}`, { method: "PUT", body: JSON.stringify({ name, routes }) }),
  deleteSet: (id: string) => call<void>(`/api/sets/${id}`, { method: "DELETE" }),
  activateSet: (id: string | null) => post<void>("/api/sets/active", { id }),

  vehicle: (veh: number): Promise<VehicleStops> =>
    call(`/api/vehicle?veh=${veh}`),
  /** The anonymous live snapshot: one public body per epoch, identical for
   *  every rider. `call` parses JSON, so this goes through `fetch` directly:
   *  no query - any is a 400 - and a matching `If-None-Match` is a bodiless
   *  304, which reads as null and keeps the current data. */
  liveSnapshot: async (tag?: string): Promise<{ bytes: ArrayBuffer; tag: string | null } | null> => {
    if (!allows(searchMode(), "GET", "/api/live")) throw new PrivateRequest("GET", "/api/live");
    const res = await fetch(BASE + "/api/live", {
      credentials: "include",
      headers: tag ? { "If-None-Match": tag } : {},
    });
    if (res.status === 304) return null;
    if (!res.ok) throw new ApiError(`/api/live ${res.status}`, res.status);
    return { bytes: await res.arrayBuffer(), tag: res.headers.get("ETag") };
  },
  /** The timetabled departures of a route from a stop today, unix seconds */
  departures: (route: number, stop: number): Promise<{ t: number; dep: number[] }> =>
    call(`/api/departures?route=${route}&stop=${stop}`),
  /** `at` in unix seconds leaves at that time instead of now; a future one has
   * no vehicles to see, so every leg comes back on the timetable. `speed` is
   * how fast you walk on the level, in km/h, and `hurry` how fast you would
   * to catch a bus, null for not at all. From `{ veh }` the journey
   * starts on board that vehicle, and only its id leaves the device. `close`
   * also offers ways another beats only narrowly. With `timetable` off, no
   * ride rests on the timetable alone: only tracked vehicles are ridden */
  plan: (
    from: [number, number] | { veh: number },
    to: [number, number],
    at: number | null,
    speed: number,
    hurry: number | null,
    avoid: readonly string[] = [],
    close = false,
    timetable = true,
  ): Promise<Plan> =>
    call(
      `/api/plan?${"veh" in from ? `veh=${from.veh}` : `from=${from[0]},${from[1]}`}` +
        `&to=${to[0]},${to[1]}&speed=${speed}` +
        (hurry ? `&hurry=${hurry}` : "") +
        (at ? `&at=${Math.round(at)}` : "") +
        (avoid.length ? `&avoid=${avoid.join(",")}` : "") +
        (close ? "&close=1" : "") +
        (timetable ? "" : "&timetable=0"),
    ),
  /** Keeps the search `id` names, with what it ran on, for a look at why it
   * answered as it did */
  report: (id: string, note: string) => post<void>("/api/report", { id, note }),
  /** The search `id` names with option `option` taking the `n`-th backup of
   * its `leg`-th leg, drawn as an option is */
  backup: (id: string, option: number, leg: number, n: number): Promise<Journey> =>
    call(`/api/backup?report=${id}&option=${option}&leg=${leg}&backup=${n}`),
  search: (q: string, signal?: AbortSignal): Promise<{ places: Found[] }> =>
    call(`/api/search?q=${encodeURIComponent(q)}`, { signal }),
  traffic: (): Promise<Traffic> => call("/api/traffic"),
};

/** The ETag of what each `held` key last answered with */
const tags = new Map<string, string>();

/** Cached in local storage against the service's ETag: the usual request comes
 * back 304 with no body. */
async function held<T>(path: string, key: string): Promise<T> {
  if (!allows(searchMode(), "GET", path)) throw new PrivateRequest("GET", path);
  const had = readJson<{ tag: string; data: T }>(key);
  const res = await fetch(BASE + path, {
    credentials: "include",
    headers: had ? { "If-None-Match": had.tag } : {},
  });
  if (res.status === 304 && had) {
    tags.set(key, had.tag);
    return had.data;
  }
  if (!res.ok) throw new ApiError(`${path} ${res.status}`, res.status);
  const data = (await res.json()) as T;
  const tag = res.headers.get("ETag");
  if (tag) {
    tags.set(key, tag);
    writeJson(key, { tag, data });
  }
  return data;
}

const CATALOG = "commuterlviv.catalog";

export const catalog = () => held<Catalog>("/api/catalog", CATALOG);

/** The catalog held on the device, without asking the network: what an
 * offline start renders from while the bundle loads in the background. */
export function cachedCatalog(): Catalog | null {
  const held = readJson<{ tag: string; data: Catalog }>(CATALOG);
  return held && Array.isArray(held.data?.routes) && Array.isArray(held.data?.stops)
    ? held.data
    : null;
}

/** Which catalog this page holds, once it holds one */
export const catalogTag = () => tags.get(CATALOG);

/** Half a megabyte, so fetched only once something draws a route line */
export const shapes = () => held<Shapes>("/api/shapes", "commuterlviv.shapes");

/** Which stretch of street each traffic number belongs to: a quarter of a
 * megabyte that never changes, against numbers that change every minute */
export const streets = () => held<Streets>("/api/traffic/streets", "commuterlviv.streets");
