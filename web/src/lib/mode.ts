import { readJson, writeJson } from "./storage";

/** What this page may ask of the server. `online` sends every request the app
 * has always sent. `private` sends only versioned city data and the account:
 * no fix, destination, journey, saved place or report. */
export type SearchMode = "online" | "private";

const KEY = "commuterlviv.searchMode";

export function searchMode(): SearchMode {
  return readJson<string>(KEY) === "private" ? "private" : "online";
}

export function setSearchMode(mode: SearchMode) {
  writeJson(KEY, mode);
}

/** A request private mode refuses, raised before anything is sent. */
export class PrivateRequest extends Error {
  constructor(
    readonly method: string,
    readonly path: string,
  ) {
    super(`private mode does not send ${method} ${path}`);
  }
}

/** The paths private mode may send. They carry versioned city data, the map
 * pack or the account: none carries a fix, a destination, a journey or a saved
 * place. `/api/live` is the anonymous snapshot S4 adds and `/api/tiles/pack`
 * the whole map S3 downloads once. */
const READS = new Set([
  "/api/health",
  "/api/me",
  "/api/catalog",
  "/api/shapes",
  "/api/traffic/streets",
  "/api/offline",
  "/api/live",
  "/api/tiles/pack",
]);

/** Account actions that carry no rider data, so a private download can still
 * sign in on a server with mandatory accounts. */
const WRITES = new Set(["/api/login", "/api/logout", "/api/register", "/api/password"]);

/** Whether `method` `path` may leave the page in `mode`. The one place private
 * mode is decided for API requests; `call` and `held` pass through it. MapLibre
 * tiles and styles bypass it, which is why private mode hides the map until
 * S3's pack gives it a local source. */
export function allows(mode: SearchMode, method: string, path: string): boolean {
  if (mode === "online") return true;
  const at = path.split("?")[0] ?? path;
  const get = method === "GET" || method === "HEAD";
  if (get) return READS.has(at) || at.startsWith("/tiles/pack");
  return WRITES.has(at) || at.startsWith("/api/register/");
}
