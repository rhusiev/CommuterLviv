"""The HTTP and websocket surface.

Every request goes through four rules in order: who the caller is (rule 1,
session or remember-me cookie), whether they meant to make it (rule 2, Origin
plus an echoed CSRF token), how often they are asking (rule 3, token buckets),
and only then the work.
"""
import asyncio
import contextlib
import ipaddress
import json
import math
import time
import uuid as uuidlib

from starlette.applications import Starlette
from starlette.middleware import Middleware
from starlette.middleware.gzip import GZipMiddleware
from starlette.responses import (FileResponse, JSONResponse, Response)
from starlette.routing import Route, WebSocketRoute
from starlette.websockets import WebSocketDisconnect

from .. import __version__, localtime, map_pack, network, plan
from ..logs import brief, log
from . import (auth, db, geocode, hub, journeys, prefs, refresh, reports,
               security, service, settings, snapshot)

SESSION_COOKIE = "lp_sess"
CSRF_COOKIE = "lp_csrf"
REMEMBER_COOKIE = "lp_remember"

MAX_BODY = 8 * 1024
SESSION_RECHECK = 60.0          # s between asking whether an open socket still has a session
PLAN_WORKERS = 4                # journey searches running at once, city-wide
MAX_ID_DIGITS = 9               # `int` raises on a long enough digit string
NO_SUCH_SET = "No such set"     # missing, or another user's
PLACE_QUERY = (2, 120)          # characters a place search needs, and is cut to


def _address(raw):
    """The header as an address, or None. `auth_events.ip` is an `inet` column,
    so a non-address would make the insert on the login path raise."""
    try:
        return str(ipaddress.ip_address(raw))
    except ValueError:
        return None


class Guard:
    """Rules 2 and 3, and the cookies rule 1 rides on."""

    def __init__(self, st):
        self.set = st
        self.prefix = "__Host-" if st.secure_cookies else ""
        self.auth_ip = security.Bucket(per_minute=20, burst=20)
        self.auth_user = security.Bucket(per_minute=5, burst=5)
        self.api = security.Bucket(per_minute=600, burst=200)
        self.socket = security.Bucket(per_minute=60, burst=20)
        self.search = security.Bucket(per_minute=60, burst=15)
        # a search is expensive (half a second of a worker); a guest has no
        # account to charge, so the address is charged instead
        self.plan = security.Bucket(per_minute=30, burst=10)

    def name(self, base):
        return self.prefix + base

    def ip(self, request):
        """The caller's address; `X-Forwarded-For` is read only when the
        deployment says a proxy rewrites it."""
        if self.set.trust_proxy:
            fwd = request.headers.get("x-forwarded-for", "")
            if fwd:
                return _address(fwd.split(",")[0].strip())
        return request.client.host if request.client else None

    def origin_ok(self, request):
        """An unsafe request must come from an origin we serve; the CSRF token
        is the second lock, for proxies that strip the header."""
        origin = request.headers.get("origin")
        if origin is None:
            # not a browser fetch: a same-origin fetch always sends one
            return self.set.dev
        return origin in self.set.origins

    def csrf_ok(self, request, session):
        token = request.headers.get("x-csrf-token", "")
        return bool(token) and security.same(security.digest(token),
                                             session["csrf"])

    def set_session(self, resp, raw, csrf, max_age):
        resp.set_cookie(self.name(SESSION_COOKIE), raw, max_age=int(max_age),
                        path="/", httponly=True, samesite="lax",
                        secure=self.set.secure_cookies)
        # readable by our own scripts on purpose: they echo it back in a header,
        # which a cross-site page cannot do
        resp.set_cookie(self.name(CSRF_COOKIE), csrf, max_age=int(max_age),
                        path="/", httponly=False, samesite="lax",
                        secure=self.set.secure_cookies)

    def set_remember(self, resp, raw):
        resp.set_cookie(self.name(REMEMBER_COOKIE), raw,
                        max_age=int(self.set.remember_days * localtime.DAY_S), path="/",
                        httponly=True, samesite="lax",
                        secure=self.set.secure_cookies)

    def clear(self, resp, bases=(SESSION_COOKIE, CSRF_COOKIE, REMEMBER_COOKIE)):
        for base in bases:
            resp.delete_cookie(self.name(base), path="/",
                               secure=self.set.secure_cookies, samesite="lax")


def error(message, status=400, **extra):
    return JSONResponse({"error": message, **extra}, status_code=status)


class BadBodyError(Exception):
    """A request body refused before its handler sees it; answered as
    `error(message, status)`."""

    def __init__(self, message, status=400):
        super().__init__(message)
        self.message, self.status = message, status


async def _bad_body(request, exc):
    return error(exc.message, exc.status)


async def body(request):
    """The request's JSON object, or BadBodyError."""
    # checked before reading: buffering first would already cost the memory
    declared = request.headers.get("content-length", "")
    if declared.isdecimal() and (len(declared) > MAX_ID_DIGITS
                                 or int(declared) > MAX_BODY):
        raise BadBodyError("Request too large", 413)
    raw = b""
    async for chunk in request.stream():
        raw += chunk
        if len(raw) > MAX_BODY:
            raise BadBodyError("Request too large", 413)
    try:
        data = json.loads(raw or b"{}")
    except json.JSONDecodeError as exc:
        raise BadBodyError("Expected JSON") from exc
    if not isinstance(data, dict):
        raise BadBodyError("Expected an object")
    return data


async def resolve(request):
    """Rule 1: the session row, creating one from a remember-me cookie if that
    is all the caller has."""
    app = request.app.state
    g, st = app.guard, app.settings
    raw = request.cookies.get(g.name(SESSION_COOKIE))
    row = await auth.load_session(app.pool, raw, st.session_idle, st.session_max)
    if row is not None:
        return row, None

    remembered = request.cookies.get(g.name(REMEMBER_COOKIE))
    if not remembered:
        return None, None
    uid, replacement = await auth.consume_remember(
        app.pool, remembered, st.remember_days, g.ip(request))
    if uid is None:
        return None, "theft" if replacement == "theft" else None
    sess_raw, csrf, expires = await auth.new_session(
        app.pool, uid, st.session_idle, st.session_max, g.ip(request),
        request.headers.get("user-agent"))
    row = await auth.load_session(app.pool, sess_raw, st.session_idle,
                                  st.session_max)
    await auth.event(app.pool, "remember_used", uid, g.ip(request))
    return row, ("issue", sess_raw, csrf, replacement)


def apply_issue(resp, guard, issue, st):
    if issue and issue[0] == "issue":
        _, sess_raw, csrf, replacement = issue
        guard.set_session(resp, sess_raw, csrf, st.session_idle)
        if replacement:
            guard.set_remember(resp, replacement)


def protected(handler, unsafe=True):
    """Wrap a handler in rules 1-3."""
    async def inner(request):
        app = request.app.state
        g = app.guard
        if not g.api.take(g.ip(request)):
            return error("Slow down", 429)
        session, issue = await resolve(request)
        if issue == "theft":
            resp = error("This session was ended for safety; sign in again", 401)
            g.clear(resp)
            return resp
        if session is None:
            return error("Sign in", 401)
        if unsafe and request.method not in ("GET", "HEAD"):
            if not g.origin_ok(request):
                return error("Bad origin", 403)
            if not g.csrf_ok(request, session):
                return error("Bad csrf token", 403)
        resp = await handler(request, session)
        apply_issue(resp, g, issue, app.settings)
        return resp
    return inner


def city_data(handler, unsafe=True):
    """Wrap a city-data handler in rules 1 and 3, and rule 2 where it applies.

    Like `protected`, but a session is only required while `REQUIRE_ACCOUNT`
    is true. A guest reads nothing held per account: handlers needing a user
    id take the guest path themselves. Unsafe methods, of which city data has
    none, keep the origin and CSRF checks where a session exists."""
    async def inner(request):
        app = request.app.state
        g = app.guard
        if not g.api.take(g.ip(request)):
            return error("Slow down", 429)
        session, issue = await resolve(request)
        if issue == "theft":
            resp = error("This session was ended for safety; sign in again", 401)
            g.clear(resp)
            return resp
        if session is None:
            if app.settings.require_account:
                return error("Sign in", 401)
        elif unsafe and request.method not in ("GET", "HEAD"):
            if not g.origin_ok(request):
                return error("Bad origin", 403)
            if not g.csrf_ok(request, session):
                return error("Bad csrf token", 403)
        resp = await handler(request, session)
        apply_issue(resp, g, issue, app.settings)
        return resp
    return inner


async def me(request, session):
    app = request.app.state
    return JSONResponse({"username": session["username"],
                         "sets": await prefs.listing(app.pool, session["user_id"]),
                         "password_change": app.settings.password_change})


def _too_many(guard, ip):
    """The refusal of a sign-in or registration over its limit, saying when the
    address may try again."""
    return error("Too many attempts", 429, retry=round(guard.auth_ip.retry_after(ip)))


async def register(request):
    app = request.app.state
    g, st = app.guard, app.settings
    if not g.origin_ok(request):
        return error("Bad origin", 403)
    if not g.auth_ip.take(g.ip(request)):
        return _too_many(g, g.ip(request))
    data = await body(request)
    # the code may arrive in the path, since what an admin hands out is a link
    code = request.path_params.get("code") or data.get("code")
    uid, why = await auth.register(app.pool, app.hasher, data.get("username"),
                                   data.get("password"), code, st.registration)
    if uid is None:
        await auth.event(app.pool, "register_failed", None, g.ip(request), why)
        return error(why, 400)
    await auth.event(app.pool, "register", uid, g.ip(request))
    return await _sign_in(request, uid, bool(data.get("remember")))


async def login(request):
    app = request.app.state
    g = app.guard
    if not g.origin_ok(request):
        return error("Bad origin", 403)
    ip = g.ip(request)
    data = await body(request)
    name = security.clean_username(data.get("username")) or "?"
    if not g.auth_ip.take(ip) or not g.auth_user.take((ip, name)):
        return _too_many(g, ip)
    uid = await auth.login(app.pool, app.hasher, data.get("username"),
                           data.get("password"))
    if uid is None:
        await auth.event(app.pool, "login_failed", None, ip, name)
        return error("Wrong username or password", 401)
    await auth.event(app.pool, "login", uid, ip)
    return await _sign_in(request, uid, bool(data.get("remember")))


async def _sign_in(request, uid, remember):
    app = request.app.state
    g, st = app.guard, app.settings
    raw, csrf, _ = await auth.new_session(
        app.pool, uid, st.session_idle, st.session_max, g.ip(request),
        request.headers.get("user-agent"))
    resp = JSONResponse({"ok": True,
                         "sets": await prefs.listing(app.pool, uid)})
    g.set_session(resp, raw, csrf, st.session_idle)
    if remember:
        g.set_remember(resp, await auth.issue_remember(
            app.pool, uid, st.remember_days, g.ip(request),
            request.headers.get("user-agent")))
    return resp


async def logout(request, session):
    app = request.app.state
    await auth.drop_session(app.pool, request.cookies.get(
        app.guard.name(SESSION_COOKIE)))
    await auth.forget_remember(app.pool, request.cookies.get(
        app.guard.name(REMEMBER_COOKIE)))
    resp = JSONResponse({"ok": True})
    app.guard.clear(resp)
    return resp


async def password(request, session):
    app = request.app.state
    if not app.settings.password_change:
        return error("Changing the password is turned off", 403)
    data = await body(request)
    why = await auth.change_password(app.pool, app.hasher, session["user_id"],
                                     data.get("old"), data.get("new"),
                                     session["id"])
    if why:
        return error(why, 400)
    await auth.event(app.pool, "password_changed", session["user_id"],
                     app.guard.ip(request))
    resp = JSONResponse({"ok": True})
    app.guard.clear(resp, (REMEMBER_COOKIE,))
    return resp


def _held(request, body, tag):
    """A large body changing only with the feed. Revalidated on every use
    rather than kept for a while, so a renewed city is never read from a
    cache; the usual answer is a bodiless 304."""
    if request.headers.get("if-none-match") == tag:
        return Response(status_code=304, headers={"ETag": tag})
    return Response(body, media_type="application/json",
                    headers={"ETag": tag, "Cache-Control": "private, no-cache"})


async def catalog(request, session):
    """Routes and stops."""
    cat = request.app.state.svc.live.cat
    return _held(request, cat.body, cat.tag)


async def shapes(request, session):
    """Where every route physically goes, and which way; a separate request from
    the catalog because only some views need this half megabyte."""
    app = request.app.state
    return _held(request, app.shapes_json, app.shapes_tag)


async def traffic_streets(request, session):
    """Which piece of street each traffic number belongs to."""
    app = request.app.state
    return _held(request, app.traffic_json, app.traffic_tag)


async def traffic_now(request, session):
    """How each of those is running against its timetable, now."""
    app = request.app.state
    cache, now = app.traffic_cache, time.time()
    if not cache.fresh(now):
        # an epoch rewrites the model's arrays in a worker thread
        async with app.svc.lock:
            await asyncio.to_thread(cache.read, now)
    return Response(cache.read(now), media_type="application/json")


def _id(raw):
    """A small non-negative integer from a query parameter, or None."""
    if raw is None or not raw.isdecimal() or len(raw) > MAX_ID_DIGITS:
        return None
    return int(raw)


async def arrivals(request, session):
    """The timetable tab: what is coming to these stops, soonest first."""
    app = request.app.state
    want = request.query_params.get("stops", "")
    cat = app.svc.live.cat
    ids = [i for i in map(_id, want.split(",")[:hub.MAX_STOPS])
           if i is not None and i < len(cat.stops)]
    live = app.svc.live
    return JSONResponse(hub.due(live.arrivals, ids, live.positions))


async def vehicle(request, session):
    """One vehicle's predicted stops and times; an untracked id gets an empty
    list rather than a 404."""
    app = request.app.state
    veh = _id(request.query_params.get("veh"))
    if veh is None:
        return error("Veh must be a number")
    arr = app.svc.live.arrivals
    rows = arr.of(veh)
    return JSONResponse({"t": arr.t, "veh": veh,
                         **(app.svc.live.vehicle(veh) or {}), "stops": [
        {"stop": int(r["stop"]), "route": int(r["route"]), "t": int(r["t"]),
         **({"planned": True} if r["planned"] else {})}
        for r in rows]})


def _live_frame(app):
    """The epoch's snapshot body and tag, serialised once per epoch and then
    read as-is: the body depends only on the epoch, so every rider gets the
    same bytes. Single event loop, so no lock; two polls racing on a new
    epoch only serialise the same state twice."""
    live = app.svc.live
    epoch = int(live.arrivals.t)
    if not epoch:
        return None
    if app.live_epoch != epoch:
        body = snapshot.encode(epoch, live.cat.tag, live.positions,
                               live.arrivals)
        app.live_epoch, app.live_body = epoch, body
        app.live_etag = f'W/"{epoch}-{len(body)}"'
    return app.live_body, app.live_etag


async def live_snapshot(request, session):
    """The whole city in one binary body per epoch: every vehicle and, per
    stop, the soonest arrivals. No query - the body is the same for every
    rider - and nothing is held for a report."""
    if request.query_params:
        return error("Live takes no query")
    framed = _live_frame(request.app.state)
    if framed is None:
        return error("The live data is getting ready", 503)
    body, tag = framed
    headers = {"ETag": tag,
               "Cache-Control": "public, max-age=60, stale-while-revalidate=60"}
    if request.headers.get("if-none-match") == tag:
        return Response(status_code=304, headers=headers)
    return Response(body, media_type="application/octet-stream", headers=headers)


def _point(raw):
    """A "lat,lon" query parameter, or None; points outside the city's box are
    refused, since the footpath graph ends there."""
    parts = (raw or "").split(",")
    if len(parts) != 2:
        return None
    try:
        lat, lon = float(parts[0]), float(parts[1])
    except ValueError:
        return None
    if not geocode.inside(lat, lon):
        return None
    return lat, lon


def _origin(q):
    """Where a search starts: a point `from`, or on board vehicle `veh`, which
    keeps the traveller's own position off the request."""
    if q.get("veh") is None:
        return _point(q.get("from"))
    veh = _id(q.get("veh"))
    return None if veh is None else plan.Aboard(veh)


PLAN_AHEAD_DAYS = 30
PLAN_PAST_S = 3600.0    # s in the past an `at` may still be


def _departure(raw):
    """(unix seconds or None, complaint). The past cannot be planned for, and
    past a month the city has usually changed its timetable."""
    if not raw:
        return None, None
    try:
        at = float(raw)
    except ValueError:
        return None, "At must be a unix time in seconds"
    now = time.time()
    if at < now - PLAN_PAST_S or at > now + PLAN_AHEAD_DAYS * localtime.DAY_S:
        return None, f"At must be within the next {PLAN_AHEAD_DAYS} days"
    return at, None


WALK_KMH = (0.5, 8.0)   # walking speeds a search takes, on the level
# hurrying speeds it takes: a brisk run at most. Chosen, not derived
HURRY_KMH = (WALK_KMH[0], 12.0)
# what `gtfs.vehicle_type` names every route; `avoid=` takes any but all of them
VEHICLE_TYPES = frozenset({"bus", "tram", "trolleybus"})


def _kmh(raw, name, bounds):
    """(km/h or None, complaint)."""
    if not raw:
        return None, None
    try:
        kmh = float(raw)
    except ValueError:
        kmh = math.nan
    lo, hi = bounds
    if not lo <= kmh <= hi:
        return None, f"{name.capitalize()} must be between {lo:g} and {hi:g} km/h"
    return kmh, None


async def _planned(app, what, failed, work, *args):
    """`work(*args)` on a planning worker, and None; or, should it raise, None
    and the 500 saying `failed`. Answered as JSON on purpose: an unhandled
    exception leaves Starlette with a plain-text 500, which every client reads
    as a JSON.parse failure rather than as what went wrong."""
    try:
        async with app.planning:
            return await asyncio.to_thread(work, *args), None
    except Exception as exc:
        log(f"{what} failed:", brief(exc))
        return None, error(failed, 500)


def _no_planner(app):
    """Why there is no journey planner to ask, as the refusal to send."""
    if app.preparing:
        return error("The journey planner is getting ready; try again in "
                     "a few minutes", 503, preparing=True)
    return error("This service has no journey planner", status=503)


async def journey(request, session):
    """Door to door, ranked by arrival; each leg says whether it came from a
    tracked vehicle or from the timetable."""
    app = request.app.state
    if app.planner is None:
        return _no_planner(app)
    who = session["user_id"] if session is not None else app.guard.ip(request)
    if not app.guard.plan.take(who):
        return error("Slow down", 429)
    origin = _origin(request.query_params)
    dest = _point(request.query_params.get("to"))
    if origin is None or dest is None:
        return error("From and to must each be lat,lon inside Lviv, or veh a "
                     "vehicle in place of from")
    at, why = _departure(request.query_params.get("at"))
    if why:
        return error(why)
    if at is not None and isinstance(origin, plan.Aboard):
        return error("On board, a journey leaves now, so it takes no at")
    speed, why = _kmh(request.query_params.get("speed"), "speed", WALK_KMH)
    if why:
        return error(why)
    hurry, why = _kmh(request.query_params.get("hurry"), "hurry", HURRY_KMH)
    if why:
        return error(why)
    avoid, why = _avoid(request.query_params.get("avoid"))
    if why:
        return error(why)
    close = request.query_params.get("close") == "1"
    timetable = request.query_params.get("timetable") != "0"
    # refused rather than queued when every worker is busy: a queue of
    # second-long searches is a denial of service with a longer fuse
    if app.planning.locked():
        return error("The planner is busy; try that again", 503)
    planner, live = app.planner, app.svc.live
    if planner.cat is not live.cat:
        return error("The city is being renewed; try again in a moment", 503)
    arrivals, asked = live.arrivals, time.time()
    searched, failed = await _planned(app, "plan", "Could not plan that journey",
                                      planner.search, origin, dest, arrivals, at,
                                      speed, hurry, avoid, close, timetable)
    if failed is not None:
        return failed
    found, ways = searched
    if session is None:
        # a guest holds nothing to report or to draw a backup from
        return JSONResponse(found)
    rid = app.recent.hold(session["user_id"], {
        "from": origin, "to": dest, "t": found["t"], "asked": asked,
        "speed": speed, "hurry": hurry, "avoid": avoid, "close": close,
        "timetable": timetable,
        "arrivals": arrivals, "cat": live.cat,
        "answer": found, "journeys": ways})
    return JSONResponse({**found, "report": rid})


def _avoid(raw):
    """`avoid=tram,trolleybus`: the vehicle types no ride may be on, and why
    the value was refused, if it was."""
    asked = frozenset(t for t in (raw or "").split(",") if t)
    unknown = asked - VEHICLE_TYPES
    if unknown:
        return None, f"Avoid takes {', '.join(sorted(VEHICLE_TYPES))}"
    if asked == VEHICLE_TYPES:
        return None, "Avoid leaves no vehicle to ride"
    return asked, None


async def departures(request, session):
    """When a line leaves a stop today, by the timetable: the open line's
    hours and how often it runs. `route` and `stop` are catalog positions."""
    app = request.app.state
    q = request.query_params
    cat = app.svc.live.cat
    route, stop = _id(q.get("route")), _id(q.get("stop"))
    if route is None or stop is None or route >= len(cat.routes) \
            or stop >= len(cat.stops):
        return error("Route and stop must be catalog positions")
    planner = app.planner
    if planner is None:
        return _no_planner(app)
    if planner.cat is not cat:
        return error("The timetable is being renewed; try again in a moment", 503)
    now = time.time()
    return JSONResponse({"t": round(now), "dep": planner.departures(
        cat.routes[route], cat.stops[stop], now)})


async def offline(request, session):
    """The static city for offline use: timetable, transfers and the digests
    they were built from, versioned so the phone swaps it atomically. Wi-Fi
    fodder, fetched rarely: the ETag names the city, and a match is a
    bodiless 304."""
    app = request.app.state
    planner = app.planner
    if planner is None:
        return _no_planner(app)
    if planner.cat is not app.svc.live.cat:
        return error("The city is being renewed; try again in a moment", 503)
    # the tag is over the body without `built`, so a renewal of the trips, the
    # calendar, the format or the planner's constants changes it
    tag = planner.offline_tag
    gz = "gzip" in request.headers.get("accept-encoding", "")
    etag = tag[:-1] + '-gz\"' if gz else tag
    headers = {"ETag": etag, "Vary": "Accept-Encoding"}
    if request.headers.get("if-none-match") == etag:
        return Response(status_code=304, headers=headers)
    if gz:
        headers["Content-Encoding"] = "gzip"
        return Response(planner.offline_gzip, media_type="application/json",
                        headers=headers)
    return Response(planner.offline_body, media_type="application/json",
                    headers=headers)


async def pack(request, session):
    """The whole basemap in one file: every tile, style and sprite a private
    client draws with, so one download replaces every per-tile request.
    Built by `python -m commuterlviv pack` into `data/map-pack.bin`; absent
    until then. Revalidated on every use, never kept: the body is streamed
    off disk and a match is a bodiless 304."""
    try:
        found = map_pack.read(map_pack.PACK)
    except FileNotFoundError:
        return error("No map pack", 404)
    size = map_pack.PACK.stat().st_size
    tag = map_pack.etag(found, size)
    if request.headers.get("if-none-match") == tag:
        return Response(status_code=304, headers={"ETag": tag})
    return FileResponse(map_pack.PACK, media_type="application/octet-stream",
                        headers={"ETag": tag,
                                 "Cache-Control": "private, no-cache"})


async def backup(request, session):
    """One backup of a search still held, as a journey of its own with its
    walks and rides drawn: `report` names the search, `option` the journey in
    its answer, `leg` the ride and `backup` the way in that ride's list."""
    app = request.app.state
    q = request.query_params
    held = app.recent.get(session["user_id"], q.get("report"))
    if held is None:
        return error("That search is no longer held; search again", 404)
    try:
        option, leg, n = (int(q.get(k, "")) for k in ("option", "leg", "backup"))
    except ValueError:
        return error("Option, leg and backup must each be a whole number")
    planner = app.planner
    if planner is None or planner.cat is not held["cat"]:
        return error("The city has been renewed since; search again", 409)
    if not 0 <= option < len(held["journeys"]):
        return error("That search has no such backup", 404)
    if app.planning.locked():
        return error("The planner is busy; try that again", 503)
    found, failed = await _planned(
        app, "backup", "Could not draw that way", planner.backup, held["from"],
        held["to"], held["arrivals"], held["speed"], held["hurry"],
        held["journeys"][option], leg, n)
    if failed is not None:
        return failed
    if found is None:
        return error("That search has no such backup", 404)
    return JSONResponse(found)


async def report(request, session):
    """Keeps a search just made, with what it ran on, for a look later; see
    `reports`."""
    app = request.app.state
    data = await body(request)
    note = data.get("note") or ""
    if not isinstance(note, str) or len(note) > reports.NOTE:
        return error(f"A note is text of at most {reports.NOTE} characters")
    search = app.recent.take(session["user_id"], data.get("id"))
    if search is None:
        return error("That search is no longer held; search again and report "
                     "that one", 404)
    try:
        name = await asyncio.to_thread(reports.write, search, note.strip(),
                                       session["user_id"])
    except reports.Full:
        return error("Too many reports are waiting to be read", 507)
    log("search reported:", name)
    return JSONResponse({"ok": True})


async def places_near(request, session):
    """Addresses and places by name, from OpenStreetMap. One search at a time
    per caller, because each one leaves this machine."""
    app = request.app.state
    if not app.geocoder.ready():
        return error("This service has no place search", status=503)
    q = (request.query_params.get("q") or "").strip()
    shortest, longest = PLACE_QUERY
    if len(q) < shortest:
        return JSONResponse({"places": []})
    # a guest has no user id; the guard still binds them, by address
    if not app.guard.search.take(session["user_id"]
                                 if session is not None
                                 else app.guard.ip(request)):
        return error("Slow down", 429)
    try:
        found = await asyncio.to_thread(app.geocoder.find, q[:longest])
    except Exception as exc:
        log("geocode:", brief(exc))
        return error("Place search is unavailable", status=502)
    return JSONResponse({"places": found})


async def pins(request, session):
    """The stops someone watches, by feed id; the whole list is written on
    every change."""
    app = request.app.state
    uid = session["user_id"]
    if request.method == "GET":
        return JSONResponse({"pins": await prefs.pins(app.pool, uid)})
    data = await body(request)
    stops, why = prefs.clean_pins(data.get("pins"), app.svc.live.cat.stop_i)
    if why:
        return error(why)
    await prefs.set_pins(app.pool, uid, stops)
    return JSONResponse({"pins": stops})


async def places(request, session):
    """Saved places, as the journey planner's ends; written whole on every change."""
    app = request.app.state
    uid = session["user_id"]
    if request.method == "GET":
        return JSONResponse({"places": await prefs.places(app.pool, uid)})
    data = await body(request)
    saved, why = prefs.clean_places(data.get("places"))
    if why:
        return error(why)
    await prefs.set_places(app.pool, uid, saved)
    return JSONResponse({"places": saved})


def _set_fields(app, data):
    """A set's name and routes from a request body, checked; or None and why not."""
    return prefs.clean(data.get("name"), data.get("routes") or [],
                       app.svc.live.cat.route_i)


async def sets(request, session):
    app = request.app.state
    uid = session["user_id"]
    if request.method == "GET":
        return JSONResponse(await prefs.listing(app.pool, uid))
    fields, why = _set_fields(app, await body(request))
    if why:
        return error(why)
    row, why = await prefs.create(app.pool, uid, *fields)
    return error(why) if why else JSONResponse(row, status_code=201)


async def one_set(request, session):
    app = request.app.state
    uid, sid = session["user_id"], request.path_params["sid"]
    if request.method == "DELETE":
        return (JSONResponse({"ok": True}) if await prefs.delete(app.pool, sid, uid)
                else error(NO_SUCH_SET, 404))
    fields, why = _set_fields(app, await body(request))
    if why:
        return error(why)
    row, why = await prefs.update(app.pool, sid, uid, *fields)
    if why:
        return error(why)
    return JSONResponse(row) if row else error(NO_SUCH_SET, 404)


async def active(request, session):
    app = request.app.state
    data = await body(request)
    sid = data.get("id")
    try:
        sid = uuidlib.UUID(sid) if sid else None
    except (ValueError, AttributeError, TypeError):
        return error(NO_SUCH_SET, 404)
    if not await prefs.activate(app.pool, session["user_id"], sid):
        return error(NO_SUCH_SET, 404)
    return JSONResponse({"ok": True})


async def health(request):
    """Public and deliberately thin; `registration`, `tiles` and `accounts` are
    here because a client needs them before anyone is signed in."""
    app = request.app.state
    return JSONResponse({"ok": app.svc.live.epochs > 0 or app.svc.polls > 0,
                         "uptime": round(time.time() - app.started, 1),
                         "version": __version__,
                         "registration": app.settings.registration,
                         "accounts": app.settings.require_account,
                         "tiles": app.settings.self_tiles})


async def status(request, session):
    """Engine health, socket counts and the last night's skipped stops;
    operators only (`python -m commuterlviv admin operator <name>` grants it)."""
    if not session["operator"]:
        return error("Not found", 404)
    app = request.app.state
    return JSONResponse({**app.svc.health(), **app.hub.stats(),
                         "skipped": app.skipped})


async def socket(ws):
    """The live map. Same session cookie as everything else, plus an Origin
    check: a websocket handshake is not covered by the same-origin policy."""
    app = ws.app.state
    g = app.guard
    if not g.socket.take(g.ip(ws)):
        await ws.close(code=1013)
        return
    origin = ws.headers.get("origin")
    if origin not in app.settings.origins and not app.settings.dev:
        await ws.close(code=1008)
        return
    raw = ws.cookies.get(g.name(SESSION_COOKIE))
    session = await auth.load_session(
        app.pool, raw, app.settings.session_idle, app.settings.session_max)
    if session is None and app.settings.require_account:
        await ws.close(code=4401)
        return
    await ws.accept()
    if session is None:
        # nothing to recheck: the socket stays until the client goes
        with contextlib.suppress(WebSocketDisconnect):
            await app.hub.serve(ws, None, ip=g.ip(ws))
        return
    watch = asyncio.create_task(expire(ws, app, raw))
    try:
        with contextlib.suppress(WebSocketDisconnect):
            await app.hub.serve(ws, session["user_id"], ip=g.ip(ws))
    finally:
        watch.cancel()
        await asyncio.gather(watch, return_exceptions=True)


async def expire(ws, app, raw):
    """Close a socket whose session has ended: the handshake is the only place
    a websocket is authenticated. Read with `touch=False`, so an idle tab does
    not keep itself signed in."""
    while True:
        await asyncio.sleep(SESSION_RECHECK)
        alive = await auth.load_session(app.pool, raw, app.settings.session_idle,
                                        app.settings.session_max, touch=False)
        if alive is None:
            with contextlib.suppress(RuntimeError):
                await ws.close(code=4401)
            return


def routes():
    return [
        Route("/api/register", register, methods=["POST"]),
        Route("/api/register/{code}", register, methods=["POST"]),
        Route("/api/login", login, methods=["POST"]),
        Route("/api/logout", protected(logout), methods=["POST"]),
        Route("/api/password", protected(password), methods=["POST"]),
        Route("/api/me", protected(me), methods=["GET"]),
        Route("/api/catalog", city_data(catalog), methods=["GET"]),
        Route("/api/traffic", city_data(traffic_now, unsafe=False)),
        Route("/api/traffic/streets", city_data(traffic_streets, unsafe=False)),
        Route("/api/shapes", city_data(shapes), methods=["GET"]),
        Route("/api/arrivals", city_data(arrivals), methods=["GET"]),
        Route("/api/vehicle", city_data(vehicle), methods=["GET"]),
        Route("/api/live", city_data(live_snapshot), methods=["GET"]),
        Route("/api/plan", city_data(journey), methods=["GET"]),
        Route("/api/report", protected(report), methods=["POST"]),
        Route("/api/backup", protected(backup), methods=["GET"]),
        Route("/api/departures", city_data(departures), methods=["GET"]),
        Route("/api/offline", city_data(offline), methods=["GET"]),
        Route("/api/tiles/pack", city_data(pack), methods=["GET"]),
        Route("/api/pins", protected(pins), methods=["GET", "POST"]),
        Route("/api/places", protected(places), methods=["GET", "POST"]),
        Route("/api/search", city_data(places_near, unsafe=False)),
        Route("/api/sets", protected(sets), methods=["GET", "POST"]),
        Route("/api/sets/active", protected(active), methods=["POST"]),
        Route("/api/sets/{sid:uuid}", protected(one_set),
              methods=["PUT", "DELETE"]),
        Route("/api/status", protected(status), methods=["GET"]),
        Route("/api/health", health, methods=["GET"]),
        WebSocketRoute("/ws", socket),
    ]


def build(st=None, net=None):
    st = st or settings.load()

    @contextlib.asynccontextmanager
    async def lifespan(app):
        s = app.state
        s.settings = st
        s.started = time.time()
        s.guard = Guard(st)
        s.hasher = security.hasher(**st.argon2)
        s.pool = await db.connect(st.database_url)
        await db.migrate(s.pool, log)
        if net is None:
            refresh.feed_at_start(log)
        loaded = net if net is not None else network.load()
        s.source = network.source()
        s.svc = service.Service(st, loaded, log=log, persist=net is None)
        cat = s.svc.live.cat
        refresh.install(s, refresh.served(loaded, s.svc.live))
        s.planner = journeys.Planner.maybe(loaded, cat, log)
        s.preparing = False
        s.skipped = None        # until the first night's check
        # read each epoch, since a renew or `arrange` replaces the planner
        s.svc.timetable = lambda: s.planner and s.planner.tt
        s.geocoder = geocode.Geocoder(st.photon_url)
        s.hub = hub.Hub(s.svc.live)
        s.planning = asyncio.Semaphore(PLAN_WORKERS)
        s.recent = reports.Recent()
        s.live_epoch, s.live_body, s.live_etag = 0, b"", ""
        s.tasks = [*await s.svc.start(s.hub), asyncio.create_task(sweeper(s.pool))]
        if s.planner is None and st.build_planner:
            s.tasks.append(asyncio.create_task(
                journeys.arrange(s, loaded, cat, log)))
        # a network handed in is the caller's to keep
        if net is None:
            s.tasks.append(asyncio.create_task(refresh.nightly(s, log)))
            if st.places_url and not geocode.INDEX.exists():
                s.tasks.append(asyncio.create_task(refresh.places(s, log)))
        log(f"serving {st.variant} on {len(cat.routes)} routes, "
            f"{len(cat.stops)} stops")
        try:
            yield
        finally:
            for t in s.tasks:
                t.cancel()
            await asyncio.gather(*s.tasks, return_exceptions=True)
            if s.svc.persist:
                await s.svc.save()
            await s.pool.close()

    # gzip only ever sees complete HTTP responses; the websocket's packed bytes
    # are untouched
    return Starlette(routes=routes(), lifespan=lifespan,
                     middleware=[Middleware(GZipExcept,
                                            paths=("/api/tiles/pack",),
                                            minimum_size=1024)],
                     exception_handlers={BadBodyError: _bad_body})


class GZipExcept:
    """GZip for every HTTP response except the named paths. The map pack is
    already compressed vector tiles: gzipping it costs a 16 MB pass on the
    loop and drops the Content-Length a download needs for progress."""

    def __init__(self, app, *, paths=(), minimum_size=1024):
        self.plain = app
        self.gzip = GZipMiddleware(app, minimum_size=minimum_size)
        self.paths = frozenset(paths)

    async def __call__(self, scope, receive, send):
        if scope["type"] == "http" and scope.get("path") in self.paths:
            await self.plain(scope, receive, send)
        else:
            await self.gzip(scope, receive, send)


async def sweeper(pool, every=3600.0):
    while True:
        await asyncio.sleep(every)
        try:
            await auth.sweep(pool)
        except Exception as exc:
            log("sweep failed", brief(exc))
