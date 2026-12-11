import { beforeEach, describe, expect, test, vi } from "vitest";

import { api } from "./api";
import { allows, PrivateRequest, searchMode, setSearchMode } from "./mode";

beforeEach(() => {
  localStorage.removeItem("commuterlviv.searchMode");
  vi.restoreAllMocks();
});

describe("search mode", () => {
  test("is online until chosen, and kept once chosen", () => {
    expect(searchMode()).toBe("online");
    setSearchMode("private");
    expect(searchMode()).toBe("private");
    setSearchMode("online");
    expect(searchMode()).toBe("online");
  });

  test("private allows city data and account actions only", () => {
    for (const path of [
      "/api/health",
      "/api/me",
      "/api/catalog",
      "/api/shapes",
      "/api/traffic/streets",
      "/api/offline",
      "/api/live",
    ]) {
      expect(allows("private", "GET", `${path}?tag=1`), path).toBe(true);
    }
    for (const path of ["/api/login", "/api/logout", "/api/register", "/api/password"]) {
      expect(allows("private", "POST", path), path).toBe(true);
    }
    expect(allows("private", "GET", "/tiles/pack")).toBe(true);
    expect(allows("private", "GET", "/api/tiles/pack")).toBe(true);

    const refused: [string, string][] = [
      ["GET", "/api/plan?from=49.8,24.0&to=49.81,24.02&speed=4.5"],
      ["GET", "/api/backup?report=x&option=0&leg=0&backup=0"],
      ["GET", "/api/vehicle?veh=1"],
      ["GET", "/api/departures?route=1&stop=2"],
      ["GET", "/api/arrivals?stops=1,2,3"],
      ["GET", "/api/places"],
      ["GET", "/api/pins"],
      ["GET", "/api/sets"],
      ["GET", "/api/search?q=home"],
      ["GET", "/api/traffic"],
      ["POST", "/api/report"],
      ["POST", "/api/places"],
      ["POST", "/api/pins"],
      ["POST", "/api/sets"],
      ["GET", "/ws"],
    ];
    for (const [method, path] of refused) {
      expect(allows("private", method, path), `${method} ${path}`).toBe(false);
    }
  });

  test("online allows every request", () => {
    expect(allows("online", "GET", "/api/plan?from=1,2&to=3,4")).toBe(true);
    expect(allows("online", "POST", "/api/sets")).toBe(true);
    expect(allows("online", "GET", "/ws")).toBe(true);
  });

  test("a private search is refused before anything is sent", async () => {
    setSearchMode("private");
    const fetch = vi.fn();
    vi.stubGlobal("fetch", fetch);

    await expect(
      api.plan([49.8, 24.0], [49.81, 24.02], null, 4.5, null),
    ).rejects.toBeInstanceOf(PrivateRequest);
    expect(fetch).not.toHaveBeenCalled();
  });
});
