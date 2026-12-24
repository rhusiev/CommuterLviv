"""The web app in a real browser against the real service: an account created
through the sign-in screen, a stop found by name, the bus on its board, a
pinned stop listed once in the Mine tab and an old Times link opening it, a route
watched from the stop's card and from what is due there, a line's stops each way
with its bus coming, an old line link opening the Lines tab, a journey planned
from on board the bus and followed, a place found by name planned to and a name
that matches nothing, what opens on an option only once it is picked, one
followed on foot that misses its bus searched again, a refused location, a
changed password and a cancelled one, one that cannot be cancelled while under
way, none offered where the service turns it off, and a shared link that opens
its stop or route.

Needs the built web app (`npm run build` in `web/`), Playwright for Python and a
Chromium. Skipped when any of them is missing."""
import contextlib
import datetime
import json
import math
import os
import re
import shutil
import socket
import subprocess
import threading
import time
import urllib.request
from pathlib import Path

import pytest
import uvicorn

from commuterlviv.live import app, journeys

from . import city, service, streets

playwright = pytest.importorskip("playwright.sync_api")

WEB = Path(__file__).resolve().parent.parent / "web"
HOST = "127.0.0.1"
CHROMIUM = ("chromium-browser", "chromium", "google-chrome")
START_S = 30.0
SEE_MS = 20_000          # the bus reaches the page a few feed polls after it set off
VIEWPORT = {"width": 1280, "height": 720}
PHONE = {"width": 393, "height": 852}
SM_PX = 640              # Tailwind's `sm`: narrower is laid out as a phone
TAP_PX = 44              # the smallest target WCAG 2.5.5 allows, in CSS pixels
DARK = 128               # a colour channel below this reads as dark on the map
# The whole line fits across the middle of the page, at about 6 m a pixel
ZOOM = 13.0
ALL_STOPS_ZOOM = 14      # the web's own: every stop is drawn and clicked from here
TILE_PX = 512            # maplibre's world is this many pixels across at zoom 0
# Clicks along the line from its start, this far apart - closer than the
# vehicle badge is wide - and no further than the bus gets in a minute
STEP_PX = 8
SCAN_PX = 120
CENTRE = city._point(city.LENGTH / 2)
# Slow enough that riding beats walking the whole line: the side street takes
# 360 s, in time for the bus's next lap, which the plan rides. Chosen
WALK_KMH = 3
END = city._point(city.LENGTH)
MISSED_S = 60            # the bus left this long before the page loaded
# Most starts, the service plans the door to the end on foot alone from about 2
# to 28 s in, so a ride is asked for until this long. 60 s is chosen
RIDE_S = 60.0
ASK_EVERY_MS = 1000
BLANK_STYLE = {"version": 8, "sources": {}, "layers": []}
SAME_DEG = 1e-4          # about 7 m of longitude here, against a line 2 km long


def _chromium():
    """A Chromium to drive: the one named in the environment, or the system's."""
    path = os.environ.get("COMMUTERLVIV_TEST_CHROMIUM")
    return path or next(filter(None, map(shutil.which, CHROMIUM)), None)


def _bound():
    """A listening socket on a port the system picked."""
    sock = socket.socket()
    sock.bind((HOST, 0))
    return sock


def _free_port():
    with _bound() as sock:
        return sock.getsockname()[1]


def _wait_for(url):
    deadline = time.monotonic() + START_S
    while True:
        try:
            urllib.request.urlopen(url, timeout=1.0)
            return
        except OSError:
            if time.monotonic() > deadline:
                raise
            time.sleep(0.2)


@contextlib.contextmanager
def _api(application):
    """The service in a thread of this process, so it sees the monkeypatched
    feed; its port."""
    sock = _bound()
    port = sock.getsockname()[1]
    server = uvicorn.Server(uvicorn.Config(application, log_level="warning"))
    thread = threading.Thread(target=server.run, kwargs={"sockets": [sock]},
                              daemon=True)
    thread.start()
    try:
        _wait_for(f"http://{HOST}:{port}/api/health")
        yield port
    finally:
        server.should_exit = True
        thread.join(START_S)
        sock.close()


@contextlib.contextmanager
def _preview(api_port, port):
    """The built web app served by `vite preview`, proxying to the service.
    Vite binds the port itself, so another process could take it first; then
    `--strictPort` fails the test rather than serving somewhere else."""
    env = dict(os.environ, COMMUTERLVIV_API=f"http://{HOST}:{api_port}")
    proc = subprocess.Popen(
        ["npx", "vite", "preview", "--host", HOST, "--port", str(port), "--strictPort"],
        cwd=WEB, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        _wait_for(f"http://{HOST}:{port}/")
        yield
    finally:
        proc.terminate()
        proc.wait(START_S)


@pytest.fixture
def site(monkeypatch, tmp_path, net, database):
    if not (WEB / "dist" / "index.html").exists():
        pytest.skip("the web app is not built - npm run build in web/")
    if shutil.which("npx") is None:
        pytest.skip("npx is not installed")
    web_port = _free_port()
    origin = f"http://{HOST}:{web_port}"
    service.isolate(monkeypatch, tmp_path)
    found = streets.load(net, tmp_path)
    monkeypatch.setattr(journeys.Planner, "maybe",
                        classmethod(lambda cls, net, cat, log: cls(*found, cat)))
    application = app.build(service.settings_for(database, origin), net)
    with _api(application) as api_port, _preview(api_port, web_port):
        yield origin


@pytest.fixture
def page(site):
    chromium = _chromium()
    if chromium is None:
        pytest.skip("no Chromium found - set COMMUTERLVIV_TEST_CHROMIUM")
    with playwright.sync_playwright() as p:
        browser = p.chromium.launch(executable_path=chromium)
        context = browser.new_context(
            locale="en-US", base_url=site, viewport=VIEWPORT,
            permissions=["geolocation"],
            geolocation={"latitude": city.LAT, "longitude": city.LON})
        view = {"lat": CENTRE[0], "lon": CENTRE[1], "zoom": ZOOM}
        context.add_init_script(
            f"localStorage.setItem('commuterlviv.view', {json.dumps(json.dumps(view))})")
        # map tiles and fonts are someone else's servers; the test needs none
        context.route("**/*", lambda route: route.continue_()
                      if route.request.url.startswith(site) else route.abort())
        yield context.new_page()
        browser.close()


def _register(page, name):
    """Creates an account named after `name`; the username it took."""
    username = service.username(name)
    page.goto("/")
    page.get_by_role("button", name="Create an account").click()
    page.get_by_label("Username").fill(username)
    page.get_by_label("Password").fill(service.PASSWORD)
    page.get_by_role("button", name="Create the account").click()
    return username


def test_a_new_user_finds_a_stop_and_sees_the_bus_coming(page):
    _register(page, "rider")

    page.get_by_placeholder("Stop or place").fill("Stop 4")
    expect = playwright.expect
    # the row names its routes by their badges, not by the feed's "А1"
    row = page.get_by_role("option", name="Stop 4 1", exact=True)
    expect(row).to_be_visible()
    expect(row).not_to_contain_text("А1")
    row.click()

    expect(page.get_by_role("heading", name="Stop 4")).to_be_visible()
    # its code as a name carries one, not as the feed's bare field
    expect(page.get_by_text("Stop code 104", exact=True)).to_be_visible()
    # a row per route: its badge, which shows the number without the bus's
    # letter, and a countdown
    expect(page.get_by_role("button", name="Bus 1", exact=True).first).to_be_visible(
        timeout=SEE_MS)
    expect(page.get_by_text(re.compile(r"^\d+ min$")).first).to_be_visible()


def test_a_pinned_stop_is_listed_once_in_the_mine_tab(page):
    _register(page, "pinner")
    page.get_by_placeholder("Stop or place").fill("Stop 4")
    page.get_by_role("option", name="Stop 4").first.click()
    page.get_by_role("button", name="Pin", exact=True).click()

    page.get_by_role("button", name="Mine", exact=True).click()

    expect = playwright.expect
    expect(page.get_by_role("button", name="Stops", exact=True, pressed=True)).to_be_visible()
    expect(page.get_by_role("button", name="Stop 4", exact=True)).to_have_count(1)
    expect(page.get_by_role("button", name="Account", exact=True)).to_have_count(0)


@pytest.mark.parametrize("size", [VIEWPORT, PHONE], ids=["desktop", "phone"])
def test_a_pin_says_where_the_stop_went_and_is_undone_from_there(page, size):
    page.set_viewport_size(size)
    _register(page, "undoer")
    if size is PHONE:
        # a phone's search is a pill that opens over the screen
        page.get_by_role("button", name="Stop or place").click()
    page.get_by_placeholder("Stop or place").fill("Stop 4")
    page.get_by_role("option", name="Stop 4").first.click()
    pin = page.get_by_role("button", name="Pin", exact=True)
    card = pin.bounding_box()
    pin.click()

    expect = playwright.expect
    toast = page.get_by_role("status").filter(has_text="Stop 4 pinned. Find it in Mine")
    expect(toast).to_be_visible()
    # it floats clear of the card and its pin
    box = toast.bounding_box()
    assert box["y"] + box["height"] <= card["y"] or card["y"] + card["height"] <= box["y"]
    undo = toast.get_by_role("button", name="Undo")
    assert undo.bounding_box()["height"] >= TAP_PX
    undo.click()

    expect(toast).to_have_count(0)
    expect(page.get_by_role("button", name="Pin", exact=True)).to_have_attribute(
        "aria-pressed", "false")
    page.get_by_role("button", name="Mine", exact=True).click()
    expect(page.get_by_role("button", name="Stop 4", exact=True)).to_have_count(0)


def test_an_old_times_link_opens_the_mine_tab(page):
    _register(page, "linker")
    playwright.expect(page.get_by_text("0 on the map", exact=True)).to_be_visible()

    page.goto("/?tab=times")

    playwright.expect(
        page.get_by_role("button", name="Stops", exact=True, pressed=True)).to_be_visible(
        timeout=SEE_MS)


def test_a_route_that_calls_at_a_stop_is_watched_from_its_card(page):
    _register(page, "caller")
    expect = playwright.expect
    expect(page.get_by_text("0 on the map", exact=True)).to_be_visible()
    page.get_by_placeholder("Stop or place").fill("Stop 4")
    page.get_by_role("option", name="Stop 4").first.click()
    expect(page.get_by_text("Every line here")).to_be_visible()
    # watching is the eye beside the badge; the body opens the line
    row = page.get_by_role("listitem")
    eye = row.get_by_role(
        "button", name=re.compile(r"^(Watch .+ on the map|Stop watching .+)$"))
    chip = row.get_by_role("button", name="Bus 1", exact=True)

    eye.click()
    expect(page.get_by_text("1 on the map", exact=True)).to_be_visible(timeout=SEE_MS)
    eye.click()
    expect(page.get_by_text("0 on the map", exact=True)).to_be_visible()

    # a right click is no way to the line either: the body takes a left click
    chip.click(button="right")
    expect(page.get_by_text("Stop 0 - Stop 4")).not_to_be_visible()
    chip.click()
    expect(page.get_by_text("Stop 0 - Stop 4")).to_be_visible()
    page.get_by_role("button", name="Back").click()
    expect(page.get_by_text("0 of 1 on the map")).to_be_visible()


def test_a_route_due_at_a_stop_is_watched_from_the_eye_beside_its_countdown(page):
    _register(page, "due")
    expect = playwright.expect
    expect(page.get_by_text("0 on the map", exact=True)).to_be_visible()
    page.get_by_placeholder("Stop or place").fill("Stop 4")
    page.get_by_role("option", name="Stop 4").first.click()
    expect(page.get_by_text(re.compile(r"^\d+ min$"))).to_be_visible(timeout=SEE_MS)
    # watching is the eye beside the countdown, not the countdown itself
    eye = page.get_by_role("listitem").get_by_role(
        "button", name=re.compile(r"^(Watch .+ on the map|Stop watching .+)$"))

    eye.click(timeout=SEE_MS)
    expect(page.get_by_text("1 on the map", exact=True)).to_be_visible(timeout=SEE_MS)
    expect(eye).to_have_attribute("aria-pressed", "true")


def _zoom_to(page, zoom):
    """Zooms in from the keyboard, a step at a time, about the centre."""
    page.locator(".maplibregl-canvas").focus()
    for z in range(int(ZOOM) + 1, zoom + 1):
        page.keyboard.press("Equal")
        page.wait_for_function(
            f"JSON.parse(localStorage.getItem('commuterlviv.view')).zoom > {z} - 0.01")


def test_a_stop_no_watched_route_calls_at_opens_from_close_in(page):
    _register(page, "stroller")
    expect = playwright.expect
    expect(page.get_by_text("0 on the map", exact=True)).to_be_visible()
    card = page.get_by_role("heading", name="Stop 2")
    at = (VIEWPORT["width"] / 2, VIEWPORT["height"] / 2)

    page.mouse.click(*at)
    expect(card).not_to_be_visible()

    _zoom_to(page, ALL_STOPS_ZOOM)
    page.mouse.click(*at)
    expect(card).to_be_visible()


def test_a_first_visit_opens_where_the_device_is_close_enough_for_the_stops(site):
    """Location granted before, no view kept: the opening map is centred on
    the device at the zoom every stop is drawn from, with no tap."""
    chromium = _chromium()
    if chromium is None:
        pytest.skip("no Chromium found - set COMMUTERLVIV_TEST_CHROMIUM")
    with playwright.sync_playwright() as p:
        browser = p.chromium.launch(executable_path=chromium)
        context = browser.new_context(
            locale="en-US", base_url=site, viewport=VIEWPORT,
            permissions=["geolocation"],
            geolocation={"latitude": city.LAT, "longitude": city.LON})
        context.route("**/*", lambda route: route.continue_()
                      if route.request.url.startswith(site) else route.abort())
        page = context.new_page()
        _register(page, "newcomer")
        # The map keeps each camera it settles on: the first is the device's
        page.wait_for_function(
            f"() => Math.abs((JSON.parse(localStorage.getItem('commuterlviv.view'))"
            f" || {{}}).lat - {city.LAT}) < {SAME_DEG}", timeout=SEE_MS)
        view = page.evaluate("JSON.parse(localStorage.getItem('commuterlviv.view'))")
        browser.close()
    assert view["zoom"] >= ALL_STOPS_ZOOM
    assert abs(view["lat"] - city.LAT) < SAME_DEG
    assert abs(view["lon"] - city.LON) < SAME_DEG


def test_a_line_lists_its_stops_each_way_with_the_bus_coming(page):
    _register(page, "rider")
    expect = playwright.expect
    page.get_by_role("button", name="Lines", exact=True).click()
    page.get_by_role("button", name="Bus 1", exact=True).click()
    way = page.get_by_title("The other direction")
    stops = page.get_by_role("listitem").filter(has_text=re.compile(r"^Stop \d"))

    expect(way).to_have_text(f"Towards Stop {city.STOPS - 1}")
    expect(stops.first).to_contain_text("Stop 0")
    expect(stops).to_have_count(city.STOPS)
    expect(page.get_by_label("A vehicle heading here")).to_have_count(1, timeout=SEE_MS)
    expect(page.get_by_role("list").get_by_text(re.compile(r"^(Now|\d+ min)$")).first).to_be_visible()

    way.click()

    expect(way).to_have_text("Towards Stop 0")
    expect(stops.first).to_contain_text(f"Stop {city.STOPS - 1}")


@contextlib.contextmanager
def _saving(page):
    """Waits for the save itself, not only its request: the row and the menu
    read the service's answer, so a read straight after the click would race
    it."""
    with page.expect_response(
            lambda r: r.url.endswith("/api/places")
            and r.request.method == "POST") as saved:
        yield
    assert saved.value.ok


def test_a_saved_place_is_offered_above_the_stops_it_matches(page):
    _register(page, "saver")
    search = page.get_by_placeholder("Stop or place")
    search.fill("Stop 4")
    with _saving(page):
        _save_stop_4_from_journey(page)

    page.get_by_role("button", name="Map", exact=True).click()
    search.fill("stop 4")
    rows = page.locator("ul li")
    expect = playwright.expect
    expect(rows.first).to_contain_text("Saved places")
    expect(rows.first).to_contain_text("Stop 4")
    expect(rows.first.get_by_title("Save this place")).to_have_count(0)
    expect(rows.nth(1)).to_contain_text("Stops")


def _hold(page, x=VIEWPORT["width"] / 2, y=VIEWPORT["height"] / 2):
    """Right-clicks the map at `x`, `y` - by default its middle, CENTRE - once
    it is up; the menu it opens."""
    page.locator(".maplibregl-canvas").wait_for()
    page.mouse.click(x, y, button="right")
    menu = page.get_by_role("dialog", name="This place")
    playwright.expect(menu).to_be_visible()
    return menu


def test_a_place_held_on_the_map_is_named_in_its_menu(page):
    _register(page, "namer")
    page.on("dialog", lambda dialog: pytest.fail(f"asked in a {dialog.type}"))
    menu = _hold(page)
    menu.get_by_role("button", name="Save this place...").click()
    menu.get_by_label("Name this place").fill("Corner")
    with _saving(page):
        menu.get_by_role("button", name="Save").click()

    expect = playwright.expect
    expect(menu).not_to_be_visible()
    page.get_by_placeholder("Stop or place").fill("Corner")
    # starred: a saved place, not a stop or a found one
    expect(page.locator("ul li").first).to_have_text("Corner")
    expect(page.locator("ul li").first.get_by_title("Saved", exact=True)).to_be_visible()


def _save_held(page, name, x=VIEWPORT["width"] / 2, y=VIEWPORT["height"] / 2):
    """Saves the point held at `x`, `y` under `name` from its menu"""
    menu = _hold(page, x, y)
    menu.get_by_role("button", name="Save this place...").click()
    menu.get_by_label("Name this place").fill(name)
    with _saving(page):
        menu.get_by_role("button", name="Save").click()
    playwright.expect(menu).not_to_be_visible()


def _open_places(page):
    page.get_by_role("button", name="Mine", exact=True).click()
    page.get_by_role("button", name="Places", exact=True).click()


def _saved_names(page):
    """The names in the Mine tab's saved places, in their order"""
    rows = page.get_by_title("Show on the map")
    playwright.expect(rows.first).to_be_visible()
    return rows.all_inner_texts()


def test_a_place_is_not_renamed_onto_another_ones_name_and_keeps_its_row(page):
    _register(page, "renamer")
    for i, name in enumerate(["Home", "Work", "Gym"]):
        _save_held(page, name, VIEWPORT["width"] / 2 + 100 * i)
    _open_places(page)
    assert _saved_names(page) == ["Home", "Work", "Gym"]
    sent = []
    page.on("request", lambda r: sent.append(r) if r.url.endswith("/api/places") else None)

    rename = page.get_by_role("button", name="Rename", exact=True)
    rename.nth(1).click()
    field = page.locator("li form input")
    field.fill(" Home ")
    field.press("Enter")
    expect = playwright.expect
    expect(page.get_by_text("A place with that name is already saved")).to_be_visible()
    expect(field).to_be_visible()
    assert sent == []

    field.fill("Office")
    with _saving(page):
        field.press("Enter")
    expect(page.get_by_title("Show on the map").nth(1)).to_have_text("Office")
    assert _saved_names(page) == ["Home", "Office", "Gym"]


def test_saving_under_a_name_in_use_elsewhere_says_it_replaces_that_place(page):
    _register(page, "replacer")
    _save_held(page, "Home")
    menu = _hold(page, VIEWPORT["width"] / 2 + 100)
    menu.get_by_role("button", name="Save this place...").click()
    menu.get_by_label("Name this place").fill("Home")

    playwright.expect(menu.get_by_text("A place with that name is already saved")).to_be_visible()
    with _saving(page):
        menu.get_by_role("button", name="Replace").click()
    _open_places(page)
    assert _saved_names(page) == ["Home"]


def _edit_ends(page):
    """Reopens the ends, which fold into a line once the options are found"""
    page.locator("aside").get_by_title("Edit", exact=True).click()


def _save_stop_4_from_journey(page):
    """Saves Stop 4 where it stands, from the journey field: picked as the
    From end, then saved under its own name. A search row's star does not
    save a stop - in a field's search a stop's row is only picked."""
    page.get_by_role("button", name="Journey").click()
    panel = page.locator("aside")
    panel.get_by_role("button", name="Stop or place").first.click()
    panel.get_by_placeholder("Stop or place").fill("Stop 4")
    # The stop's row, named with its route's badge, not a saved place of the
    # same name. The rows float over the page, outside the panel
    page.get_by_role("option", name="Stop 4 1", exact=True).click()
    panel.get_by_role("button", name="From: Stop 4", exact=True).click()
    page.get_by_role("button", name="Save this place").click()
    asked = page.get_by_role("dialog", name="Name this place")
    asked.get_by_role("textbox", name="Name this place").fill("Stop 4")
    asked.get_by_role("button", name="Save", exact=True).click()


def _places_kept(page):
    """Where the service keeps the places saved, by name"""
    kept = page.evaluate("fetch('/api/places').then(r => r.json())")["places"]
    return {p["name"]: (p["lat"], p["lon"]) for p in kept}


def test_a_save_from_the_search_over_a_name_in_use_elsewhere_is_asked_and_cancelled(page):
    _register(page, "hesitant")
    page.on("dialog", lambda dialog: pytest.fail(f"asked in a {dialog.type}"))
    _save_held(page, "Stop 4")
    sent = []
    page.on("request", lambda r: sent.append(r) if r.url.endswith("/api/places") else None)

    _save_stop_4_from_journey(page)
    asked = page.get_by_role("alertdialog", name="A place with that name is already saved")
    expect = playwright.expect
    expect(asked.get_by_role("button", name="Cancel")).to_be_focused()
    page.keyboard.press("Escape")
    expect(asked).not_to_be_visible()
    page.locator("aside").get_by_role("button", name="From: Stop 4", exact=True).click()
    page.get_by_role("button", name="Save this place").click()
    prompt = page.get_by_role("dialog", name="Name this place")
    prompt.get_by_role("textbox", name="Name this place").fill("Stop 4")
    prompt.get_by_role("button", name="Save", exact=True).click()
    asked.get_by_role("button", name="Cancel").click()
    expect(asked).not_to_be_visible()

    assert sent == []
    assert _places_kept(page) == {"Stop 4": pytest.approx(CENTRE, abs=1e-3)}
    _open_places(page)
    assert _saved_names(page) == ["Stop 4"]


def test_a_save_from_the_search_over_a_name_in_use_elsewhere_replaces_it_once_confirmed(page):
    _register(page, "decisive")
    _save_held(page, "Stop 4")

    _save_stop_4_from_journey(page)
    with _saving(page):
        page.get_by_role("alertdialog").get_by_role("button", name="Replace").click()

    playwright.expect(page.get_by_role("alertdialog")).not_to_be_visible()
    assert _places_kept(page) == {"Stop 4": pytest.approx(END, abs=1e-3)}


def test_saving_a_place_again_where_it_stands_is_not_asked(page):
    _register(page, "repeater")
    page.on("dialog", lambda dialog: pytest.fail(f"asked in a {dialog.type}"))
    with _saving(page):
        _save_stop_4_from_journey(page)

    # A stop already saved where it stands is offered as a saved place with
    # no save button on its row: nothing is left to ask about
    page.get_by_role("button", name="Map", exact=True).click()
    page.get_by_placeholder("Stop or place").fill("Stop 4")
    playwright.expect(page.get_by_title("Save this place")).to_have_count(0)
    playwright.expect(page.get_by_role("alertdialog")).to_have_count(0)
    assert _places_kept(page) == {"Stop 4": pytest.approx(END, abs=1e-3)}


def test_a_point_held_on_the_map_is_called_by_its_stop_not_its_coordinates(page):
    _register(page, "labeller")
    menu = _hold(page)
    coordinates = re.compile(r"\d+\.\d+, \d+\.\d+")
    expect = playwright.expect
    expect(menu.get_by_text("Stop 2", exact=True)).to_be_visible()
    expect(menu.get_by_text(coordinates)).to_have_count(0)

    menu.get_by_role("button", name="Journey to here").click()

    panel = page.locator("aside")
    expect(panel.get_by_text("Stop 2", exact=True)).to_be_visible()
    expect(panel.get_by_text(coordinates)).to_have_count(0)


def test_the_way_to_a_place_held_on_the_map_is_planned_from_its_menu(page):
    _register(page, "wayfarer")
    with page.expect_request(lambda r: "/api/plan?from=" in r.url) as asked:
        _hold(page).get_by_role("button", name="Journey to here").click()

    ends = dict(part.split("=") for part in asked.value.url.split("?")[1].split("&"))
    assert tuple(map(float, ends["to"].split(","))) == pytest.approx(CENTRE, abs=1e-3)


def test_a_finger_held_on_the_map_opens_its_menu_without_a_contextmenu(page):
    # as on iOS Safari, which raises no `contextmenu` for a long press
    page.add_init_script(
        "addEventListener('contextmenu', e => e.stopImmediatePropagation(), true)")
    _register(page, "presser")
    page.locator(".maplibregl-canvas").wait_for()
    touch = page.context.new_cdp_session(page)
    touch.send("Emulation.setTouchEmulationEnabled", {"enabled": True})
    middle = {"x": VIEWPORT["width"] / 2, "y": VIEWPORT["height"] / 2}

    touch.send("Input.dispatchTouchEvent", {"type": "touchStart", "touchPoints": [middle]})
    menu = page.get_by_role("dialog", name="This place")
    playwright.expect(menu).to_be_visible()
    # lifting the finger is no tap on the backdrop that opened under it
    touch.send("Input.dispatchTouchEvent", {"type": "touchEnd", "touchPoints": []})
    with page.expect_request(lambda r: "/api/plan?from=" in r.url) as asked:
        menu.get_by_role("button", name="Journey to here").click()

    ends = dict(part.split("=") for part in asked.value.url.split("?")[1].split("&"))
    assert tuple(map(float, ends["to"].split(","))) == pytest.approx(CENTRE, abs=1e-3)


def test_the_stops_near_a_place_held_on_the_map_are_listed_from_its_menu(page):
    _register(page, "browser")
    _hold(page).get_by_role("button", name="Stops near here").click()

    first = page.locator("ul li").first
    playwright.expect(first).to_contain_text("Stop 2")
    playwright.expect(first).to_contain_text(re.compile(r"\d+ m"))


def test_a_place_held_far_from_every_stop_is_said_to_have_none_near(page):
    _register(page, "wanderer")
    # a corner of the map is some 12 km out at ZOOM; the city is 2 km long
    _hold(page, 10, VIEWPORT["height"] - 100).get_by_role(
        "button", name="Stops near here").click()

    playwright.expect(page.get_by_text("No stop within 2 km of this place")).to_be_visible()


def test_a_name_nothing_matches_is_said_to_match_nothing(page):
    _register(page, "seeker")
    page.route("**/api/search?**", lambda route: route.fulfill(json={"places": []}))
    page.get_by_placeholder("Stop or place").fill("Nowhere at all")

    playwright.expect(page.get_by_text("No stop or place by that name")).to_be_visible()


def test_a_place_found_by_name_is_shown_and_the_way_there_planned(page):
    _register(page, "visitor")
    found = {"name": "Town hall", "where": "Market square",
             "lat": END[0], "lon": END[1], "kind": None}
    # the geocoder is OpenStreetMap's, which the test does not reach
    page.route("**/api/search?**", lambda route: route.fulfill(json={"places": [found]}))
    page.get_by_placeholder("Stop or place").fill("Town hall")
    page.get_by_role("option", name=re.compile(r"^Town hall")).click()

    expect = playwright.expect
    expect(page.get_by_role("heading", name="Town hall")).to_be_visible()
    expect(page.get_by_text("Market square")).to_be_visible()
    with page.expect_request(lambda r: "/api/plan?from=" in r.url) as asked:
        page.get_by_role("button", name="Journey to here").click()

    ends = dict(part.split("=") for part in asked.value.url.split("?")[1].split("&"))
    assert tuple(map(float, ends["from"].split(","))) == pytest.approx((city.LAT, city.LON))
    assert tuple(map(float, ends["to"].split(","))) == pytest.approx(END)
    expect(page.get_by_text("Town hall", exact=True)).to_be_visible()


def _plan_to_town_hall(page):
    """Opens the planner from the place card of a place found by name at END,
    from where the browser is"""
    found = {"name": "Town hall", "where": "", "lat": END[0], "lon": END[1], "kind": None}
    page.route("**/api/search?**", lambda route: route.fulfill(json={"places": [found]}))
    if page.viewport_size["width"] < SM_PX:
        # on a phone the search is a pill that opens over the whole screen
        page.get_by_role("button", name="Stop or place").click()
    page.get_by_placeholder("Stop or place").fill("Town hall")
    page.get_by_role("option", name=re.compile(r"^Town hall")).click()
    page.get_by_role("button", name="Journey to here").click()


def test_a_start_where_i_am_says_when_it_was_taken_rather_than_its_coordinates(page):
    _register(page, "here")
    _plan_to_town_hall(page)

    panel = page.locator("aside")
    expect = playwright.expect
    expect(panel.get_by_text(re.compile(r"^My location at \d\d:\d\d$"))).to_be_visible()
    expect(panel.get_by_text(re.compile(r"^[\d.]+, [\d.]+$"))).to_have_count(0)


def _boxes(page):
    """Where every control of the planner stands"""
    return page.locator("aside button, aside input").evaluate_all(
        "all => all.map(e => { const b = e.getBoundingClientRect();"
        " return [b.x, b.y, b.width, b.height] })")


@pytest.mark.parametrize("size", [VIEWPORT, PHONE], ids=["desktop", "phone"])
def test_the_options_of_a_journey_float_over_a_planner_that_stays_put(page, size):
    page.set_viewport_size(size)
    _register(page, "chooser")
    page.get_by_role("button", name="Journey", exact=True).click()
    expect = playwright.expect
    button = page.get_by_role("button", name=re.compile("^Journey options: "))
    expect(button).to_have_accessible_name("Journey options: Fastest")
    before = _boxes(page)

    button.click()
    options = page.get_by_role("dialog", name="Journey options")
    expect(options).to_be_visible()
    box = options.bounding_box()
    assert box["x"] >= 0 and box["x"] + box["width"] <= size["width"]
    assert box["y"] >= 0 and box["y"] + box["height"] <= size["height"]
    assert _boxes(page) == before
    options.get_by_role("radio", name="Less walking").click()
    options.get_by_role("checkbox", name="Trams").click()
    options.get_by_role("checkbox", name="Buses", exact=True).click()
    # the last type ridden stays, and says why
    options.get_by_role("checkbox", name="Trolleybuses").click()
    expect(page.get_by_text(re.compile("^At least one type stays on"))).to_be_visible()
    expect(options.get_by_role("checkbox", name="Trolleybuses")).to_be_checked()
    page.keyboard.press("Escape")

    expect(options).to_have_count(0)
    expect(button).to_have_accessible_name("Journey options: Less walking. Trolleybuses only")
    expect(button).to_be_focused()


def test_a_pace_set_for_a_journey_leaves_the_usual_one_alone(page):
    _register(page, "pacer")
    _plan_a_ride(page, "live")
    page.get_by_role("button", name=re.compile("^Journey options: ")).click()
    options = page.get_by_role("dialog", name="Journey options")
    with page.expect_request(lambda r: "/api/plan?from=" in r.url) as asked:
        options.get_by_role("button", name="Faster").click()
    assert "speed=5&" in asked.value.url + "&"
    playwright.expect(options.get_by_text("5.0 km/h")).to_be_visible()
    playwright.expect(
        options.get_by_role("button", name="Back to your usual 4.5 km/h")).to_be_visible()
    page.keyboard.press("Escape")
    # the trigger names the pace changed in words, not by a dot
    playwright.expect(
        page.get_by_role("button", name=re.compile("^Journey options: "))).to_contain_text("5.0 km/h")

    _open_account(page)
    playwright.expect(page.get_by_text("4.5 km/h", exact=True)).to_be_visible()
    # and a look at another tab keeps this journey's own
    page.get_by_role("button", name="Journey", exact=True).click()
    page.get_by_role("button", name=re.compile("^Journey options: ")).click()
    playwright.expect(options.get_by_text("5.0 km/h")).to_be_visible()


def test_options_to_leave_now_are_found_again_after_a_minute_under_another_tab(page):
    page.clock.install()
    _register(page, "returner")
    _plan_a_ride(page, "live")
    page.get_by_role("button", name="Map", exact=True).click()

    page.clock.fast_forward("01:01")
    with page.expect_request(lambda r: "/api/plan?from=" in r.url) as asked:
        page.get_by_role("button", name="Journey", exact=True).click()

    assert "&at=" not in asked.value.url


def test_options_found_again_reopen_the_one_open_and_hide_old_times_meanwhile(page):
    page.clock.install()
    _register(page, "reopener")
    card, length = _plan_a_ride(page, "live")
    length.click()
    expect = playwright.expect
    expect(card.get_by_role("button", expanded=True)).to_be_visible()
    page.get_by_role("button", name="Map", exact=True).click()
    held = []
    page.route("**/api/plan?**", lambda route: held.append(route))

    page.clock.fast_forward("01:01")
    page.get_by_role("button", name="Journey", exact=True).click()
    for _ in range(50):
        if held:
            break
        page.wait_for_timeout(100)
    assert held, "no search again on the return"
    # the times found a minute ago are not shown while the new ones come
    expect(card).not_to_be_visible()
    held[0].fallback()

    # the answer rides the same, so the option open opens again
    expect(card.get_by_role("button", expanded=True)).to_be_visible()


def test_options_a_journey_is_followed_from_stay_after_a_minute_under_another_tab(page):
    page.clock.install()
    _register(page, "keeper")
    _, length = _plan_a_ride(page, "live", line=([49.84, 24.0], [49.84, 24.01]))
    length.click()
    page.locator("aside").get_by_role("button", name="Follow it").click()
    page.get_by_role("button", name="Map", exact=True).click()
    asked = []
    page.on("request", lambda r: asked.append(r) if "/api/plan?" in r.url else None)

    page.clock.fast_forward("01:01")
    page.get_by_role("button", name="Journey", exact=True).click()
    playwright.expect(page.locator("aside").get_by_text(re.compile(r"^\d+ min$")).first).to_be_visible()
    page.wait_for_timeout(1000)

    assert asked == []


def test_the_option_followed_is_marked_in_the_journey_list(page):
    _register(page, "marker")
    _, length = _plan_a_ride(page, "live", line=([49.84, 24.0], [49.84, 24.01]))
    length.click()
    page.locator("aside").get_by_role("button", name="Follow it").click()
    page.get_by_role("button", name="Map", exact=True).click()

    page.get_by_role("button", name="Journey", exact=True).click()

    aside = page.locator("aside")
    expect = playwright.expect
    expect(aside.get_by_text("Following", exact=True)).to_be_visible()
    expect(aside.get_by_role("button", name="Follow it")).to_have_count(0)


def test_the_timetable_turned_off_for_a_journey_stays_on_in_the_settings(page):
    _register(page, "scheduler")
    _plan_a_ride(page, "live")
    page.get_by_role("button", name=re.compile("^Journey options: ")).click()
    options = page.get_by_role("dialog", name="Journey options")
    with page.expect_request(lambda r: "/api/plan?from=" in r.url) as asked:
        options.get_by_role("switch", name="Use the timetable").click()
    assert "timetable=0" in asked.value.url
    page.keyboard.press("Escape")

    _open_account(page)
    playwright.expect(page.get_by_role("switch", name="Use the timetable")).to_be_checked()


def test_lines_differing_from_the_set_shown_are_saved_over_it_by_name(page):
    _register(page, "updater")
    _pick_route(page)
    page.get_by_role("button", name="Save as a set").click()
    page.get_by_role("dialog").get_by_role("textbox").fill("Commute")
    page.keyboard.press("Enter")
    # Saving makes the set the active one, and the trigger says so
    playwright.expect(page.get_by_role("button", name="Commute")).to_be_visible()
    # and a toast, as the pill's name alone was missed
    playwright.expect(page.get_by_role("status").filter(has_text="Commute saved")).to_be_visible()

    page.get_by_role("checkbox", name="Watch none").click()
    # nothing watched: the sheet it opens says what to watch first, and
    # offers nothing to save, over the set or anew
    page.get_by_role("button", name="Save as a set").click()
    dialog = page.get_by_role("dialog")
    playwright.expect(dialog.get_by_text("Tap the eye beside a line to watch it, then save")).to_be_visible()
    playwright.expect(dialog.get_by_role("button", name="Save", exact=True)).to_be_disabled()


def _answer_a_walk(page):
    """Answers every search with the walk alone."""
    page.route("**/api/plan?**", lambda route: route.fulfill(json={
        "t": 0, "options": [{"dep": 60, "arr": 3120, "rides": 0, "live": False,
                             "confidence": "live", "backup": 0, "legs": [
                                 {"kind": "walk", "dep": 60, "arr": 3120, "a": -1,
                                  "b": -1, "pts": []}]}]}))


def _leave_field(page):
    """The planner's time to leave: a field on the 24 h clock, empty for now"""
    return page.locator("aside").get_by_role("textbox", name="Time to leave, 24 h")


def _leave_tomorrow(page):
    """Sets the planner's time to leave to this time tomorrow; its field."""
    panel = page.locator("aside")
    find = panel.get_by_role("button", name="Find a journey")
    playwright.expect(find).to_be_enabled()
    # the ends fold only once a search has answered with an option
    walk = panel.get_by_text("Walk all the way")
    playwright.expect(walk.or_(panel.get_by_text("No journey")).first).to_be_visible()
    if walk.count():
        panel.get_by_title("Edit", exact=True).click()
    then = time.localtime(time.time() + 86400)
    panel.get_by_role("button", name="Tomorrow", exact=True).click()
    hour = _leave_field(page)
    hour.fill(time.strftime("%H:%M", then))
    return hour


def test_a_leave_time_is_not_remembered_by_a_reload(page):
    _register(page, "planner")
    _plan_to_town_hall(page)
    playwright.expect(_leave_tomorrow(page)).not_to_have_value("")

    page.reload()

    playwright.expect(_leave_field(page)).to_have_value("")
    playwright.expect(page.locator("aside").get_by_role("button", name="Today", exact=True)) \
        .to_have_attribute("aria-pressed", "true")


def test_a_leave_time_is_now_again_after_long_out_of_sight(page):
    _register(page, "sleeper")
    _answer_a_walk(page)
    _plan_to_town_hall(page)
    leave = _leave_tomorrow(page)
    page.get_by_role("button", name="Find a journey").click()
    found = page.get_by_text("Walk all the way")
    playwright.expect(found).to_be_visible()
    look = """(hidden) => {
        Object.defineProperty(document, "hidden", { value: hidden, configurable: true });
        document.dispatchEvent(new Event("visibilitychange"));
    }"""
    page.evaluate(look, True)
    page.evaluate(look, False)
    playwright.expect(page.get_by_text(re.compile(r"^Tomorrow \d\d:\d\d$"))).to_be_visible()
    playwright.expect(found).to_be_visible()

    page.evaluate(look, True)
    page.evaluate("() => { const now = Date.now; Date.now = () => now() + 3600e3; }")
    page.evaluate(look, False)

    playwright.expect(leave).to_have_value("")
    playwright.expect(page.locator("aside").get_by_role("button", name="Today", exact=True)) \
        .to_have_attribute("aria-pressed", "true")
    # what was found was for the old time
    playwright.expect(found).to_have_count(0)


def test_an_answer_with_nothing_to_ride_warns_that_the_timetable_is_off(page):
    _register(page, "stroller")
    _answer_a_walk(page)
    page.evaluate("localStorage.setItem('commuterlviv.timetable', '0')")
    with page.expect_request(lambda r: "/api/plan?" in r.url) as asked:
        _plan_to_town_hall(page)
    assert "timetable=0" in asked.value.url
    warning = page.get_by_text("The timetable is off")
    playwright.expect(warning).to_have_text(re.compile("^No tracked ride found"))

    with page.expect_request(lambda r: "/api/plan?" in r.url) as asked:
        page.get_by_role("button", name="Use the timetable", exact=True).click()

    assert "timetable=0" not in asked.value.url
    playwright.expect(warning).to_have_count(0)
    # the timetable has no ride either: said where the focus is kept
    said = page.locator("aside [role=status]")
    playwright.expect(said).to_have_text("No ride on the timetable either")
    playwright.expect(said).to_be_focused()
    # a search again with it still on still says so
    with page.expect_request(lambda r: "/api/plan?" in r.url):
        page.get_by_role("button", name="Find a journey").click()
    playwright.expect(said).to_have_text("No ride on the timetable either")


def test_a_walk_alone_with_the_timetable_on_says_there_is_no_ride_above_it(page):
    _register(page, "walker")
    _answer_a_walk(page)
    _plan_to_town_hall(page)
    said = page.locator("aside [role=status]")
    playwright.expect(said).to_have_text("No ride at this time")
    walk = page.locator("aside").get_by_text("Walk all the way")
    assert said.bounding_box()["y"] < walk.bounding_box()["y"]


def test_a_search_running_says_nothing_of_what_it_finds(page):
    _register(page, "waiter")
    page.evaluate("localStorage.setItem('commuterlviv.timetable', '0')")
    held = []
    page.route("**/api/plan?**", lambda route: held.append(route)
               if held or "timetable=0" not in route.request.url
               else route.fulfill(json={"t": 0, "options": []}))
    _plan_to_town_hall(page)
    said = page.locator("aside [role=status]")
    playwright.expect(said).to_contain_text("The timetable is off")

    room = said.bounding_box()["height"]
    page.get_by_role("button", name="Use the timetable", exact=True).click()
    playwright.expect(page.get_by_role("button", name="Looking for a")).to_be_visible()
    # hidden, with its room kept: what is below moves once, by the answer
    playwright.expect(page.get_by_text("The timetable is off")).not_to_be_visible()
    assert said.bounding_box()["height"] == room

    held[0].fulfill(json={"t": 0, "options": []})
    playwright.expect(said).to_have_text("No ride on the timetable either")


def test_a_search_repeated_moves_no_option_under_the_warning(page):
    _register(page, "repeater")
    page.evaluate("localStorage.setItem('commuterlviv.timetable', '0')")
    _answer_a_walk(page)
    _plan_to_town_hall(page)
    warning = page.get_by_text("The timetable is off")
    playwright.expect(warning).to_be_visible()
    walk = page.get_by_text("Walk all the way")
    before = walk.bounding_box()
    page.route("**/api/plan?**", lambda route: None)

    page.get_by_role("button", name="Find a journey").click()

    playwright.expect(warning).not_to_be_visible()
    assert walk.bounding_box() == before


def test_a_leave_time_that_passed_meanwhile_is_searched_as_now(page):
    _register(page, "late")
    _answer_a_walk(page)
    _plan_to_town_hall(page)
    _leave_tomorrow(page)
    page.evaluate("() => { const now = Date.now; Date.now = () => now() + 2 * 86400e3; }")

    with page.expect_request(lambda r: "/api/plan?" in r.url) as asked:
        page.get_by_role("button", name="Find a journey").click()

    assert "&at=" not in asked.value.url
    playwright.expect(page.get_by_text("Walk all the way")).to_be_visible()
    # the folded ends name a time only while one is set
    playwright.expect(page.get_by_text(re.compile(r"^(Today|Tomorrow) \d\d:\d\d$"))).to_have_count(0)


def test_a_warning_for_tomorrow_says_it_is_too_early_to_track(page):
    _register(page, "early")
    _answer_a_walk(page)
    page.evaluate("localStorage.setItem('commuterlviv.timetable', '0')")
    _plan_to_town_hall(page)
    _leave_tomorrow(page)
    page.get_by_role("button", name="Find a journey").click()

    playwright.expect(page.get_by_text(re.compile(r"tracked only about 45\smin ahead"))).to_be_visible()


def _tomorrow_at(hour, minute):
    """Unix seconds of tomorrow at this local time"""
    then = time.localtime(time.time() + 86400)
    return int(time.mktime((then.tm_year, then.tm_mon, then.tm_mday, hour, minute, 0, 0, 0, -1)))


@pytest.mark.parametrize("size", [PHONE, VIEWPORT], ids=["phone", "desktop"])
def test_tomorrow_at_nine_is_a_tap_a_time_typed_and_find(page, size):
    page.set_viewport_size(size)
    _register(page, "nine")
    _answer_a_walk(page)
    _plan_to_town_hall(page)
    expect = playwright.expect
    panel = page.locator("aside")
    expect(panel.get_by_text("Walk all the way")).to_be_visible()
    _edit_ends(page)
    popups = []
    page.on("dialog", lambda d: popups.append(d))

    panel.get_by_role("button", name="Tomorrow", exact=True).click()
    field = _leave_field(page)
    field.click()
    field.press_sequentially("0900")
    with page.expect_request(lambda r: "/api/plan?" in r.url) as asked:
        panel.get_by_role("button", name="Find a journey").click()

    assert f"&at={_tomorrow_at(9, 0)}" in asked.value.url
    said = page.get_by_text("Tomorrow 09:00", exact=True)
    expect(said).to_be_visible()
    # no "Leave:" and not amber: amber is the timetable's and warnings'
    expect(page.get_by_text("Leave:")).to_have_count(0)
    assert "amber" not in said.evaluate("e => e.parentElement.className + e.className")
    # nothing of the browser's own: no date or time input, no popup
    expect(page.locator("input[type=date], input[type=time]")).to_have_count(0)
    assert popups == []


def test_leaving_is_a_day_and_a_time_each_kept_when_the_other_changes(page):
    _register(page, "leaver")
    page.get_by_role("button", name="Journey", exact=True).click()
    expect = playwright.expect
    panel = page.locator("aside")
    today = panel.get_by_role("button", name="Today", exact=True)
    tomorrow = panel.get_by_role("button", name="Tomorrow", exact=True)
    field = _leave_field(page)
    expect(today).to_have_attribute("aria-pressed", "true")
    expect(field).to_have_value("")
    expect(field).to_have_attribute("placeholder", "Now")
    expect(panel.get_by_role("button", name="Clear the time")).to_have_count(0)

    # a day picked brings no time with it, and asks for one
    tomorrow.click()
    expect(tomorrow).to_have_attribute("aria-pressed", "true")
    expect(field).to_have_value("")
    # it goes on to the time, whose field shows the format while typed in,
    # and asks for a time once left
    expect(field).to_have_attribute("placeholder", "07:30")
    field.blur()
    expect(field).to_have_attribute("placeholder", "Set a time")
    expect(field).to_have_attribute("aria-invalid", "true")

    field.fill("21:30")
    field.press("Enter")
    expect(field).to_have_value("21:30")
    expect(field).to_have_attribute("aria-invalid", "false")
    # the time is on the 24 h clock in English too
    expect(panel).not_to_contain_text(re.compile(r"\b(AM|PM)\b"))

    # a time cleared keeps its day
    panel.get_by_role("button", name="Clear the time").click()
    expect(field).to_have_value("")
    expect(tomorrow).to_have_attribute("aria-pressed", "true")

    field.fill("23:59")
    today.click()
    expect(field).to_have_value("23:59")
    panel.get_by_role("button", name="Clear the time").click()
    expect(field).to_have_value("")
    expect(today).to_have_attribute("aria-pressed", "true")


def test_a_later_day_waits_for_its_time_and_find_says_so(page):
    _register(page, "waiter2")
    _answer_a_walk(page)
    _plan_to_town_hall(page)
    expect = playwright.expect
    panel = page.locator("aside")
    find = panel.get_by_role("button", name="Find a journey")
    expect(panel.get_by_text("Walk all the way")).to_be_visible()
    _edit_ends(page)
    before = find.bounding_box()

    panel.get_by_role("button", name="Other day…").click()
    days = page.get_by_role("dialog", name="Other day")
    # a titled grid of the days after tomorrow, a week a row, beside its chip
    expect(days.get_by_role("heading", name="Other day")).to_be_visible()
    day = re.compile(r"^\w{3} \d+ \w{3}$")
    expect(days.get_by_role("button", name=day)).to_have_count(28)
    cells = [b.bounding_box() for b in days.get_by_role("button", name=day).all()]
    assert len({round(b["y"]) for b in cells}) <= 5
    chip = panel.get_by_role("button", name="Other day…").bounding_box()
    grid = days.bounding_box()
    assert grid["y"] + grid["height"] <= chip["y"] or grid["y"] >= chip["y"] + chip["height"]
    assert min(abs(grid["y"] + grid["height"] - chip["y"]), abs(grid["y"] - chip["y"] - chip["height"])) <= 16
    days.get_by_role("button", name=day).nth(1).click()
    other = panel.get_by_role("button", name=re.compile(r"^\w{3} \d+ \w{3}, Other day…$"))
    expect(other).to_have_attribute("aria-pressed", "true")
    # the day picked with no time goes on to its time
    expect(_leave_field(page)).to_be_focused()

    expect(find).to_be_disabled()
    expect(panel.get_by_text("Set a time to leave first")).to_be_visible()
    expect(find).to_have_accessible_description("Set a time to leave first")
    # typed in, the field shows the format; the need is said under Find
    expect(_leave_field(page)).to_have_attribute("placeholder", "07:30")
    assert find.bounding_box() == before

    _leave_field(page).fill("10:15")
    expect(find).to_be_enabled()
    assert find.bounding_box() == before


def test_a_time_passed_says_so_before_the_ends_are_set(page):
    _register(page, "passer")
    page.get_by_role("button", name="Journey", exact=True).click()
    panel = page.locator("aside")
    # at noon, so an hour ago is today whenever the suite runs
    noon = datetime.datetime.now().replace(hour=12, minute=0, second=0, microsecond=0)
    page.clock.set_system_time(noon)
    _leave_field(page).fill("11:00")
    _leave_field(page).blur()
    playwright.expect(panel.get_by_text("That time has passed today")).to_be_visible()


def test_the_leave_time_steps_by_quarters_from_the_keyboard(page):
    _register(page, "stepper")
    page.get_by_role("button", name="Journey", exact=True).click()
    expect = playwright.expect
    panel = page.locator("aside")
    panel.get_by_role("button", name="Tomorrow", exact=True).click()
    field = _leave_field(page)
    field.fill("09:00")
    field.press("ArrowUp")
    expect(field).to_have_value("09:15")
    panel.get_by_role("button", name="15 min earlier").click()
    panel.get_by_role("button", name="15 min earlier").click()
    expect(field).to_have_value("08:45")
    # every control of it is reached by Tab in the order it is read, each
    # with its ring drawn
    panel.get_by_role("button", name="15 min earlier").focus()
    page.keyboard.press("Tab")
    expect(field).to_be_focused()
    assert field.evaluate("e => getComputedStyle(e).boxShadow") != "none"
    for name in ["Clear the time", "15 min later", "Today", "Tomorrow", "Other day…"]:
        page.keyboard.press("Tab")
        focused = panel.get_by_role("button", name=name, exact=True)
        expect(focused).to_be_focused()
        assert focused.evaluate("e => getComputedStyle(e).boxShadow") != "none", name


@pytest.mark.parametrize("size", [PHONE, VIEWPORT], ids=["phone", "desktop"])
def test_the_leave_rows_keep_their_place_in_every_state(page, size):
    page.set_viewport_size(size)
    _register(page, "still")
    page.get_by_role("button", name="Journey", exact=True).click()
    panel = page.locator("aside")
    today = panel.get_by_role("button", name="Today", exact=True)
    field = _leave_field(page)
    find = panel.get_by_role("button", name="Find a journey")
    boxes = lambda: [today.bounding_box(), field.bounding_box(), find.bounding_box()]
    before = boxes()
    for b in before:
        assert b["height"] >= TAP_PX

    panel.get_by_role("button", name="Tomorrow", exact=True).click()
    # A day with no time goes on to its time; with the keyboard gone the rows
    # stand where they stood
    playwright.expect(field).to_be_focused()
    field.blur()
    playwright.expect(page.locator("nav")).to_be_visible()
    assert boxes() == before
    field.fill("09:00")
    field.blur()
    # On a phone the tab bar steps aside while a field has the keyboard, as
    # for every field, and is back once it has none
    playwright.expect(page.locator("nav")).to_be_visible()
    assert boxes() == before
    panel.get_by_role("button", name="Other day…").click()
    page.get_by_role("dialog", name="Other day").get_by_role("button").last.click()
    assert boxes() == before
    panel.get_by_role("button", name="Clear the time").click()
    assert boxes() == before
    # the day row fits the panel: no chip cut off
    for chip in panel.get_by_role("group", name="Leave").get_by_role("button").all():
        assert chip.evaluate("e => [...e.querySelectorAll('span')].every(s => s.scrollWidth <= s.clientWidth + 1)")


def test_the_answers_of_an_end_float_and_move_nothing(page):
    _register(page, "tapper")
    page.get_by_role("button", name="Journey", exact=True).click()
    expect = playwright.expect
    panel = page.locator("aside")
    to = panel.get_by_role("button", name="Stop or place").last
    find = panel.get_by_role("button", name="Find a journey")
    before = to.bounding_box(), find.bounding_box()

    panel.get_by_role("button", name="Stop or place").first.click()
    field = panel.get_by_placeholder("Stop or place")
    field.fill("Stop")
    expect(page.locator("li", has_text="Stop 4").first).to_be_visible()
    assert (to.bounding_box(), find.bounding_box()) == before

    field.press("Escape")
    expect(page.locator("li")).to_have_count(0)
    to.click()
    panel.get_by_placeholder("Stop or place").fill("Stop 4")
    page.locator("li", has_text="Stop 4").first.get_by_role("option").click()
    expect(panel.get_by_role("button", name="To: Stop 4", exact=True)).to_be_visible()


def test_editing_the_ends_hides_the_options_until_it_is_done(page):
    _register(page, "editor")
    card, _ = _plan_a_ride(page, "live")
    expect = playwright.expect
    panel = page.locator("aside")

    _edit_ends(page)
    expect(card).to_have_count(0)
    expect(_leave_field(page)).to_be_visible()

    panel.get_by_role("button", name="Done").click()
    expect(card).to_be_visible()
    expect(_leave_field(page)).to_have_count(0)


def test_a_phone_searches_and_plans_from_the_foot_of_the_screen(page):
    page.set_viewport_size(PHONE)
    _register(page, "thumb")
    expect = playwright.expect
    pill = page.get_by_role("button", name="Stop or place")
    tabs = page.locator("nav")
    expect(pill).to_be_visible()
    # they step aside for the keyboard of the sign-in fields
    expect(tabs).to_be_visible()
    low = PHONE["height"] / 2
    assert low < pill.bounding_box()["y"] < tabs.bounding_box()["y"]

    pill.click()
    field = page.get_by_placeholder("Stop or place")
    expect(field).to_be_focused()
    expect(page.get_by_role("dialog").get_by_role("button", name="Stops near me")).to_be_visible()
    field.fill("Stop 4")
    row = page.locator("li", has_text="Stop 4").first
    expect(row).to_be_visible()
    # the answers stand on the field, not under it
    assert low < row.bounding_box()["y"] < field.bounding_box()["y"]
    page.get_by_role("button", name="Back", exact=True).click()
    expect(field).to_have_count(0)
    expect(pill).to_be_focused()

    # as the panels do: each ends above the tabs, its frequent controls low
    for tab, control in (("Journey", page.get_by_role("button", name="Find a journey")),
                         ("Lines", page.get_by_label("Filter lines")),
                         ("Mine", page.get_by_role("button", name="Stops", exact=True))):
        page.get_by_role("button", name=tab, exact=True).click()
        expect(control).to_be_visible()
        expect(pill.and_(page.locator(".field-bar"))).to_have_count(0)
        box = control.bounding_box()
        assert low < box["y"] < box["y"] + box["height"] <= tabs.bounding_box()["y"]


def test_a_phones_search_keeps_the_map_in_sight_with_its_answers_by_the_field(page):
    page.set_viewport_size(PHONE)
    _register(page, "veiled")
    page.get_by_role("button", name="Stop or place").click()
    dialog = page.get_by_role("dialog", name="Stop or place")
    field = page.get_by_placeholder("Stop or place")
    expect = playwright.expect
    expect(field).to_be_focused()

    # the map shows through: the page is see-through, its veil only dims
    assert dialog.evaluate("e => getComputedStyle(e).backgroundColor") == "rgba(0, 0, 0, 0)"
    veil = dialog.locator("[data-veil]")
    assert re.search(r"[,/] ?0\.65\)$", veil.evaluate("e => getComputedStyle(e).backgroundColor"))
    # the veil is no control: hidden from a screen reader, out of the tab
    # order, Back the one way out it offers
    assert veil.get_attribute("aria-hidden") == "true"
    assert veil.get_attribute("tabindex") is None
    expect(dialog.get_by_role("button", name="Back", exact=True)).to_have_count(1)
    # the answers' panel is as tall as what it holds, standing on the field
    panel = dialog.locator(".panel")
    box, at = panel.bounding_box(), field.bounding_box()
    assert 0 <= at["y"] - (box["y"] + box["height"]) <= 16
    assert box["height"] < PHONE["height"] / 4
    # the toggles stand next to the field
    for name in ("Saved", "Recent", "Stops near me"):
        expect(dialog.get_by_role("button", name=name, exact=True)).to_have_attribute(
            "aria-pressed", "false")

    page.mouse.click(PHONE["width"] / 2, 40)
    expect(field).to_have_count(0)


def test_a_phones_best_answer_stands_nearest_the_field(page):
    page.set_viewport_size(PHONE)
    _register(page, "upward")
    gate = {"name": "Stop 4 gate", "where": "", "lat": END[0], "lon": END[1], "kind": None}
    page.route("**/api/search?**", lambda route: route.fulfill(json={"places": [gate]}))
    page.get_by_role("button", name="Stop or place").click()
    page.get_by_placeholder("Stop or place").fill("Stop 4")

    stop = page.locator("[data-hit='Stop 4']")
    place = page.locator("[data-hit='Stop 4 gate']")
    playwright.expect(place).to_be_visible()
    # stops before places, read upward from the field under them
    assert place.bounding_box()["y"] < stop.bounding_box()["y"]


def test_a_failed_place_search_under_stops_found_is_a_quiet_row_naming_its_cause(page):
    _register(page, "unplaced")
    page.route("**/api/search?**", lambda route: route.fulfill(status=502))
    page.get_by_placeholder("Stop or place").fill("Stop 4")

    expect = playwright.expect
    expect(page.locator("[data-hit='Stop 4']")).to_be_visible()
    quiet = page.get_by_text("Place search is unavailable", exact=True)
    expect(quiet).to_be_visible()
    expect(page.get_by_text("No stop by that name")).to_have_count(0)
    assert quiet.bounding_box()["y"] > page.locator("[data-hit='Stop 4']").bounding_box()["y"]


@pytest.mark.parametrize("size", [VIEWPORT, PHONE], ids=["desktop", "phone"])
def test_the_saved_toggle_lists_every_saved_place_for_the_text_to_narrow(page, size):
    _register(page, "keeper")
    names = ["Home", "Work", "Gym", "Club"]
    for i, name in enumerate(names):
        _save_held(page, name, VIEWPORT["width"] / 2 + 100 * i)
    page.set_viewport_size(size)
    if size is PHONE:
        page.get_by_role("button", name="Stop or place").click()
    field = page.get_by_placeholder("Stop or place")
    field.click()

    expect = playwright.expect
    # a few stand by the field before anything is typed
    pills = page.get_by_role("group", name="Saved places")
    for name in names[:3]:
        expect(pills.get_by_role("button", name=name, exact=True)).to_be_visible()
    expect(page.get_by_role("button", name="Club", exact=True)).to_have_count(0)

    toggle = page.get_by_role("button", name="Saved", exact=True)
    toggle.click()
    expect(toggle).to_have_attribute("aria-pressed", "true")
    field = page.get_by_placeholder("Search saved places")
    for name in names:
        expect(page.locator(f"[data-hit='{name}']")).to_be_visible()
    field.fill("gy")
    expect(page.locator("[data-hit='Gym']")).to_be_visible()
    expect(page.locator("[data-hit]")).to_have_count(1)
    field.fill("zzz")
    expect(page.get_by_text("No saved place by that name")).to_be_visible()

    toggle.click()
    expect(toggle).to_have_attribute("aria-pressed", "false")
    expect(page.get_by_placeholder("Stop or place")).to_have_value("zzz")


def test_with_nothing_saved_the_saved_toggle_says_how_to_save_one(page):
    _register(page, "empty")
    page.get_by_placeholder("Stop or place").click()
    page.get_by_role("button", name="Saved", exact=True).click()

    expect = playwright.expect
    expect(page.get_by_text("No saved place yet")).to_be_visible()
    expect(page.get_by_text("Hold a point on the map, or use Save this place")).to_be_visible()


def test_the_recent_toggle_lists_every_pick_past_the_three_offered(page):
    _register(page, "returner")
    field = page.get_by_placeholder("Stop or place")
    for n in range(4):
        field.fill(f"Stop {n}")
        page.locator(f"[data-hit='Stop {n}']").click()
        playwright.expect(page.get_by_role("heading", name=f"Stop {n}")).to_be_visible()

    field.click()
    expect = playwright.expect
    for n in (3, 2, 1):
        expect(page.locator(f"[data-hit='Stop {n}']")).to_be_visible()
    expect(page.locator("[data-hit='Stop 0']")).to_have_count(0)

    toggle = page.get_by_role("button", name="Recent", exact=True)
    toggle.click()
    expect(toggle).to_have_attribute("aria-pressed", "true")
    expect(page.locator("[data-hit]")).to_have_count(4)
    page.get_by_placeholder("Search recent picks").fill("stop 0")
    expect(page.locator("[data-hit]")).to_have_count(1)
    expect(page.locator("[data-hit='Stop 0']")).to_be_visible()


def test_with_nothing_picked_the_recent_toggle_says_what_fills_it(page):
    _register(page, "newcomer")
    page.get_by_placeholder("Stop or place").click()
    page.get_by_role("button", name="Recent", exact=True).click()

    playwright.expect(page.get_by_text("Nothing picked yet")).to_be_visible()


def test_a_journey_ends_search_offers_no_pin_on_a_stop(page):
    _register(page, "picker")
    page.get_by_role("button", name="Journey", exact=True).click()
    panel = page.locator("aside")
    panel.get_by_role("button", name="Stop or place").first.click()
    panel.get_by_placeholder("Stop or place").fill("Stop 4")

    expect = playwright.expect
    expect(page.locator("[data-hit='Stop 4']")).to_be_visible()
    expect(page.get_by_role("button", name="Pin", exact=True)).to_have_count(0)
    expect(page.get_by_role("button", name="Save this place", exact=True)).to_have_count(0)


def test_a_phone_keeps_the_foot_edit_in_sight_under_a_long_list(page):
    page.set_viewport_size(PHONE)
    _register(page, "editor")
    walks = [{"dep": 60 + i * 600, "arr": 3120 + i * 600, "rides": 0, "live": False,
              "confidence": "live", "backup": 0, "legs": [
                  {"kind": "walk", "dep": 60 + i * 600, "arr": 3120 + i * 600,
                   "a": -1, "b": -1, "pts": []}]} for i in range(8)]
    page.route("**/api/plan?**", lambda route: route.fulfill(json={"t": 0, "options": walks}))
    _plan_to_town_hall(page)
    panel = page.locator("aside")
    edit = panel.get_by_role("button", name="Edit", exact=True)
    find = panel.get_by_role("button", name="Find a journey")
    playwright.expect(edit).to_be_visible()
    playwright.expect(edit).to_be_in_viewport(ratio=1)
    # under the list, over the options and Find: no scroll reaches it
    assert edit.bounding_box()["y"] < find.bounding_box()["y"]


def test_every_panel_of_a_wide_page_stands_in_one_place(page):
    _register(page, "aligner")
    corners = set()
    for tab in ("Lines", "Journey", "Mine"):
        page.get_by_role("button", name=tab, exact=True).click()
        # The journey's panel stays in the page, hidden, under other tabs
        box = page.locator("aside:visible, section.panel:visible").first.bounding_box()
        corners.add((box["x"], box["y"], box["width"]))

    assert len(corners) == 1
    page.get_by_role("button", name="Map", exact=True).click()
    bar = page.get_by_placeholder("Stop or place").bounding_box()
    assert (bar["x"], bar["y"], bar["width"]) in corners

    # a stop's card joins that column, under the search, not the page's foot
    page.get_by_placeholder("Stop or place").fill("Stop 4")
    page.get_by_role("option", name="Stop 4 1", exact=True).click()
    card = page.locator(".panel", has=page.get_by_role("heading", name="Stop 4")).bounding_box()
    assert (card["x"], card["width"]) == (bar["x"], bar["width"])
    assert bar["y"] + bar["height"] < card["y"] < page.viewport_size["height"] / 2


def test_naming_a_set_floats_and_moves_nothing(page):
    _register(page, "setter")
    _pick_route(page)
    before = page.get_by_label("Filter lines").bounding_box()

    page.get_by_role("button", name="Save as a set").click()
    name = page.get_by_role("dialog").get_by_role("textbox")
    playwright.expect(name).to_be_focused()
    assert page.get_by_label("Filter lines").bounding_box() == before
    name.fill("Commute")
    name.press("Enter")

    playwright.expect(page.get_by_role("dialog")).to_have_count(0)
    # Saving makes the set the active one, and the trigger says so
    page.get_by_role("button", name="Commute", exact=True).first.click()
    playwright.expect(page.get_by_role("menuitemradio", name="Commute")).to_be_visible()
    # a click beside the list closes it, and does nothing else
    page.mouse.click(VIEWPORT["width"] - 300, VIEWPORT["height"] / 2)
    playwright.expect(page.get_by_role("menu")).to_have_count(0)


def test_an_end_of_the_way_is_saved_under_a_name_asked_in_the_page(page):
    _register(page, "keeper")
    page.on("dialog", lambda dialog: pytest.fail(f"asked in a {dialog.type}"))
    _plan_to_town_hall(page)
    _edit_ends(page)
    page.locator("aside").get_by_role("button", name="Town hall").click()
    page.get_by_role("button", name="Save this place").click()

    asked = page.get_by_role("dialog", name="Name this place")
    field = asked.get_by_role("textbox", name="Name this place")
    playwright.expect(field).to_be_focused()
    # the name it was picked as is proposed, selected to type over
    playwright.expect(field).to_have_value("Town hall")
    field.fill(" Hall ")
    with _saving(page):
        asked.get_by_role("button", name="Save").click()

    playwright.expect(asked).not_to_be_visible()
    assert _places_kept(page) == {"Hall": pytest.approx(END, abs=1e-3)}


def _plan_a_ride(page, confidence, hurry=False, backup=0, line=()):
    """Plans the way to END, answered with one option that rides the city's
    route on what `confidence` names, caught only by hurrying if `hurry` says
    so, with `backup` backups, each leg drawn along `line` (none: it cannot be
    followed), and leaves that option unpicked. Its card, and the length on
    it, which picks and folds it."""
    now = int(time.time())
    ride = {"kind": "ride", "dep": now + 60, "arr": now + 600, "a": 0, "b": city.STOPS - 1,
            "route": 0, "live": False, "confidence": confidence, "backups": [],
            **({"pts": list(line)} if line else {})}
    walk = {"kind": "walk", "dep": now, "arr": now + 60, "a": -1, "b": 0, "pts": list(line)}
    home = {"kind": "walk", "dep": now + 600, "arr": now + 660, "a": city.STOPS - 1,
            "b": -1, "pts": list(line)}
    option = {"dep": now, "arr": now + 660, "rides": 1, "live": False, "hurry": hurry,
              "confidence": confidence, "backup": backup, "legs": [walk, ride, home]}
    page.route("**/api/plan?**", lambda route: route.fulfill(
        json={"t": now, "report": "r1", "options": [option]}))
    _plan_to_town_hall(page)
    minutes = re.compile(r"^\d+ min$")
    card = page.locator("aside .inset-panel").filter(has=page.get_by_text(minutes))
    # the first of them; the walks say theirs too, once it is picked
    length = card.get_by_text(minutes).first
    playwright.expect(length).to_be_visible()
    return card, length


@pytest.mark.parametrize("word", ["Line unseen", "Hurry", "1 backup"])
def test_everything_on_an_unpicked_option_picks_it(page, word):
    _register(page, "picker")
    card, _ = _plan_a_ride(page, "quiet", hurry=True, backup=1)
    expect = playwright.expect
    expect(card.get_by_role("button")).to_have_count(1)

    card.get_by_text(re.compile(f"^{word}")).click()

    expect(card.get_by_role("button", expanded=True)).to_be_visible()


def test_swapping_the_ends_of_found_options_searches_the_reversed_journey(page):
    _register(page, "swapper")
    asked = []
    page.on("request", lambda r: "/api/plan?" in r.url and asked.append(r.url))
    _plan_a_ride(page, "quiet")
    before = len(asked)
    swap = page.get_by_role("button", name="Swap", exact=False)
    if not swap.first.is_visible():
        page.get_by_role("button", name=re.compile("→")).first.click()
    swap.first.click()

    playwright.expect(page.get_by_text(re.compile(r"^\d+ min$")).first).to_be_visible()
    assert len(asked) == before + 1


@pytest.mark.parametrize("size", [VIEWPORT, PHONE], ids=["desktop", "phone"])
def test_backups_float_by_their_button_with_nothing_dimmed_and_no_ok(page, size):
    page.set_viewport_size(size)
    _register(page, "backer")
    card, length = _plan_a_ride(page, "quiet", backup=1)
    expect = playwright.expect
    length.click()
    trigger = card.get_by_role("button", name="1 backup")
    trigger.click()

    sheet = page.get_by_role("dialog", name="Backups")
    expect(sheet).to_be_visible()
    expect(sheet.get_by_role("button", name="OK")).to_have_count(0)
    expect(sheet.get_by_text("Later journeys")).to_have_count(0)
    expect(page.locator(".bg-black\\/50")).to_have_count(0)
    # the planned way, the one row here, is tall enough to tap
    rows = sheet.get_by_role("button", name=re.compile(r"^\d\d:\d\d")).all()
    assert rows
    for row in rows:
        assert row.bounding_box()["height"] >= 48
    sheet.get_by_role("button", name="Backups").click()
    expect(page.get_by_role("tooltip")).to_contain_text("your plan")
    expect(page.get_by_role("tooltip")).not_to_contain_text("outlined")

    page.keyboard.press("Escape")
    expect(sheet).to_have_count(0)


@pytest.mark.parametrize("size", [VIEWPORT, PHONE], ids=["desktop", "phone"])
def test_a_picked_option_is_framed_on_the_map_clear_of_the_planner(page, size):
    # maplibre's camera does not move until a style has loaded, and the
    # basemap's is someone else's server
    page.route("**/style.json", lambda route: route.fulfill(json=BLANK_STYLE))
    page.set_viewport_size(size)
    _register(page, "framer")
    _, length = _plan_a_ride(page, "live")
    view = "JSON.parse(localStorage.getItem('commuterlviv.view'))"
    # the options found are framed first, away from the town hall flown to
    page.wait_for_function(f"Math.abs({view}.lon - {END[1]}) > {SAME_DEG}")
    page.evaluate("localStorage.removeItem('commuterlviv.view')")

    length.click()

    # the view is kept once the camera stops: past the fit's 800 ms
    page.wait_for_function(f"{view} !== null")
    page.wait_for_timeout(1000)
    framed = page.evaluate(view)
    panel = page.locator("aside").bounding_box()
    for end in (city._point(0), END):
        x, y = _on_page(*end, framed, size)
        assert 0 < x < size["width"] and 0 < y < size["height"]
        assert not (panel["x"] < x < panel["x"] + panel["width"]
                    and panel["y"] < y < panel["y"] + panel["height"])


@pytest.mark.parametrize("size", [VIEWPORT, PHONE], ids=["desktop", "phone"])
def test_the_options_found_are_framed_on_the_map_clear_of_the_planner(page, size):
    page.route("**/style.json", lambda route: route.fulfill(json=BLANK_STYLE))
    page.set_viewport_size(size)
    _register(page, "overview")
    view = "JSON.parse(localStorage.getItem('commuterlviv.view'))"

    _plan_a_ride(page, "live")

    # framed with nothing picked: the camera leaves the town hall it flew to
    page.wait_for_function(f"Math.abs({view}.lon - {END[1]}) > {SAME_DEG}")
    page.wait_for_timeout(1000)
    framed = page.evaluate(view)
    panel = page.locator("aside").bounding_box()
    for end in (city._point(0), END):
        x, y = _on_page(*end, framed, size)
        assert 0 < x < size["width"] and 0 < y < size["height"]
        assert not (panel["x"] < x < panel["x"] + panel["width"]
                    and panel["y"] < y < panel["y"] + panel["height"])


def test_a_picked_option_folds_again_from_its_summary(page):
    _register(page, "folder")
    card, length = _plan_a_ride(page, "live")
    expect = playwright.expect
    stop = card.get_by_role("button", name=f"Stop {city.STOPS - 1}")
    length.click()
    expect(stop).to_be_visible()

    length.click()

    expect(card.get_by_role("button", expanded=False)).to_be_visible()
    expect(stop).to_have_count(0)


def test_a_picked_option_says_its_notes_and_hurry_on_a_tap_over_the_card(page):
    _register(page, "curious")
    card, length = _plan_a_ride(page, "terminus", hurry=True)
    expect = playwright.expect
    why = page.get_by_role("tooltip", name=re.compile("^The vehicle has not set off"))
    hint = page.get_by_role("tooltip", name=re.compile("^Only hurrying to the first stop"))
    length.click()
    stop = card.get_by_role("button", name=f"Stop {city.STOPS - 1}")
    below = stop.bounding_box()
    expect(why).to_have_count(0)
    expect(hint).to_have_count(0)

    card.get_by_role("button", name=re.compile("^Next trip")).click()
    expect(why).to_be_visible()
    # it floats: the rows under it stay where they were
    assert stop.bounding_box() == below
    page.keyboard.press("Escape")
    expect(why).to_have_count(0)

    card.get_by_role("button", name=re.compile("^Hurry")).click()
    expect(hint).to_be_visible()


def test_a_search_is_reported_with_a_note_asked_in_the_page(page):
    _register(page, "reporter")
    page.on("dialog", lambda dialog: pytest.fail(f"asked in a {dialog.type}"))
    _plan_a_ride(page, "live")
    page.route("**/api/report", lambda route: route.fulfill(status=204))
    page.get_by_role("button", name="Send the results and live data to the developers").click()

    asked = page.get_by_role("dialog", name=re.compile("^What looks wrong"))
    asked.get_by_role("textbox").fill("The bus never came")
    with page.expect_request(lambda r: r.url.endswith("/api/report")) as sent:
        asked.get_by_role("button", name="Send").click()

    assert sent.value.post_data_json == {"id": "r1", "note": "The bus never came"}
    playwright.expect(page.get_by_text("Reported, thank you")).to_be_visible()


def test_every_target_on_a_picked_option_is_big_enough_to_tap(page):
    _register(page, "tapper")
    card, length = _plan_a_ride(page, "terminus", hurry=True, backup=1)
    length.click()
    targets = card.get_by_role("button")
    # the summary, the hurry and the ride's note, the two stops, the line and
    # the backups; with no footpaths to follow it by, the option offers no
    # following
    playwright.expect(targets.nth(6)).to_be_visible()

    small = [(targets.nth(i).inner_text(), box) for i in range(targets.count())
             if min((box := targets.nth(i).bounding_box())["width"], box["height"]) < TAP_PX]

    assert small == []
    assert targets.count() == 7


def test_a_line_opens_from_its_badge_marked_with_a_map(page):
    _register(page, "liner")
    card, length = _plan_a_ride(page, "live")
    expect = playwright.expect
    line = page.get_by_text("Stop 0 - Stop 4")
    badge = card.get_by_title("Show this line")
    length.click()
    # its vehicle's, and the map
    expect(badge.locator("svg")).to_have_count(2)
    expect(line).to_have_count(0)

    badge.click()

    expect(line).to_be_visible()


def test_a_stop_opens_from_its_row_marked_with_a_chevron(page):
    _register(page, "stopper")
    card, length = _plan_a_ride(page, "live")
    expect = playwright.expect
    heading = page.get_by_role("heading", name=f"Stop {city.STOPS - 1}")
    row = card.get_by_role("button", name=f"Stop {city.STOPS - 1}")
    length.click()
    # the time the ride gets there, and the chevron
    expect(row.first).to_contain_text(re.compile(r"^\d\d:\d\d"))
    expect(row.first.locator("svg")).to_have_count(1)
    expect(heading).to_have_count(0)

    row.click()

    expect(heading).to_be_visible()


def test_an_option_says_its_length_on_one_line_on_a_phone(page):
    _register(page, "narrow")
    page.set_viewport_size(PHONE)
    _, length = _plan_a_ride(page, "quiet", hurry=True, backup=1)

    tops = length.evaluate(
        "el => { const r = document.createRange(); r.selectNodeContents(el);"
        " return new Set([...r.getClientRects()].map((c) => Math.round(c.top))).size }")

    assert tops == 1


def _pick_route(page):
    """Watches the city's one route from the Lines tab, by its eye."""
    page.get_by_role("button", name="Lines", exact=True).click()
    page.get_by_role("button", name=re.compile(r"^Watch .+ on the map$")).click()


def test_picking_the_route_puts_its_bus_on_the_map(page):
    _register(page, "watcher")
    expect = playwright.expect
    expect(page.get_by_text("0 on the map", exact=True)).to_be_visible()

    _pick_route(page)

    expect(page.get_by_text("1 of 1 on the map")).to_be_visible()
    expect(page.get_by_text("1 on the map", exact=True)).to_be_visible(timeout=SEE_MS)


def test_a_route_picked_by_hand_is_still_watched_when_the_site_is_opened_again(page):
    _register(page, "keeper")
    expect = playwright.expect
    expect(page.get_by_text("0 on the map", exact=True)).to_be_visible()
    _pick_route(page)
    expect(page.get_by_text("1 of 1 on the map")).to_be_visible()

    # opened afresh, not reloaded: a reload keeps the routes the address names
    page.goto("/")

    expect(page.get_by_text("1 on the map", exact=True)).to_be_visible(timeout=SEE_MS)
    page.get_by_role("button", name="Lines", exact=True).click()
    expect(page.get_by_text("1 of 1 on the map")).to_be_visible()


def _on_page(lat, lon, view=None, size=VIEWPORT):
    """Where on a page of `size` the map draws `lat`, `lon`: web Mercator about
    `view`, by default the one the page starts at, which is centred."""
    view = view or {"lat": CENTRE[0], "lon": CENTRE[1], "zoom": ZOOM}
    world = TILE_PX * 2 ** view["zoom"]

    def x(lo):
        return lo / 360 * world

    def y(la):
        return -math.log(math.tan(math.pi / 4 + math.radians(la) / 2)) / (2 * math.pi) * world

    return (size["width"] / 2 + x(lon) - x(view["lon"]),
            size["height"] / 2 + y(lat) - y(view["lat"]))


def _board_the_bus(page):
    """Clicks along the line from its start until the bus's card opens."""
    expect = playwright.expect
    x0, y0 = _on_page(city.LAT, city.LON)
    card = page.get_by_role("heading", name="Stops ahead")
    for dx in range(0, SCAN_PX, STEP_PX):
        page.mouse.click(x0 + dx, y0)
        if card.is_visible():
            break
    expect(card).to_be_visible()
    page.get_by_role("button", name="I'm on it").click()


def test_a_journey_planned_on_board_is_followed_from_the_ride(page):
    _register(page, "aboard")
    expect = playwright.expect
    _pick_route(page)
    expect(page.get_by_text("1 on the map", exact=True)).to_be_visible(timeout=SEE_MS)
    page.get_by_role("button", name="Map", exact=True).click()

    _board_the_bus(page)
    panel = page.locator("aside")
    expect(panel.get_by_role("button", name=re.compile("On board"))).to_be_visible()
    panel.get_by_role("button", name="Stop or place").click()
    page.get_by_role("button", name="Choose on the map").click()
    page.mouse.click(*_on_page(*streets.DOOR))
    panel.get_by_role("button", name="Find a journey").click()
    panel.get_by_text(re.compile(r"^\d+ min$")).first.click()
    panel.get_by_role("button", name="Follow it").click()
    page.get_by_title("Show every step of the journey").click()

    steps = page.locator("ol li")
    expect(steps.first).to_contain_text(re.compile(r"\d\d:\d\d - \d\d:\d\d.*Stop \d → Stop 2"))
    expect(steps.last).to_contain_text("Walk to the destination")
    expect(page.locator("li[aria-current=step]")).to_contain_text("→")


def _a_ride_from_the_door(page):
    """A journey planned from the door to the end of the line that rides the
    bus, as the service plans it, with the catalog it belongs to."""
    tag = page.evaluate("fetch('/api/catalog').then(r => r.headers.get('ETag'))")
    lat, lon = streets.DOOR
    deadline = time.monotonic() + RIDE_S
    while True:
        plan = page.evaluate(
            f"fetch('/api/plan?from={lat},{lon}&to={END[0]},{END[1]}"
            f"&speed={WALK_KMH}').then(r => r.json())")
        journey = next((o for o in plan["options"]
                        if any(leg["kind"] == "ride" for leg in o["legs"])), None)
        if journey is not None or time.monotonic() > deadline:
            break
        page.wait_for_timeout(ASK_EVERY_MS)
    assert journey is not None, plan
    return journey, tag


def test_a_missed_bus_is_searched_again_from_the_last_fix(page):
    _register(page, "late")
    expect = playwright.expect
    _pick_route(page)
    expect(page.get_by_text("1 on the map", exact=True)).to_be_visible(timeout=SEE_MS)
    page.get_by_role("button", name="Map", exact=True).click()
    journey, tag = _a_ride_from_the_door(page)
    ride = next(leg for leg in journey["legs"] if leg["kind"] == "ride")
    ride["dep"] = time.time() - MISSED_S
    ride.pop("veh", None)
    held = {"journey": journey, "to": {"lat": END[0], "lon": END[1]}, "tag": tag}
    page.evaluate("v => localStorage.setItem('commuterlviv.following', v)",
                  json.dumps(held))
    page.context.set_geolocation(
        {"latitude": streets.DOOR[0], "longitude": streets.DOOR[1]})
    plans_seen = []
    page.on("request",
            lambda r: plans_seen.append(r.url) if "/api/plan" in r.url else None)
    # The keep-awake switch is offered only where screens lock by default:
    # touch emulation is what makes the pointer coarse in this Chromium
    page.context.new_cdp_session(page).send(
        "Emulation.setTouchEmulationEnabled",
        {"enabled": True, "configuration": "mobile"})
    page.reload()

    again = page.get_by_role("button", name="Search again")
    expect(again).to_be_visible(timeout=SEE_MS)
    # Off, the setting searches nothing of itself. Long enough for the first
    # fix, which the refresh needs before it would ask
    page.wait_for_timeout(5000)
    assert plans_seen == []
    # keeping the screen on is a setting, offered as a switch
    awake = page.get_by_role("switch", name="Keep screen on")
    expect(awake).to_have_attribute("aria-checked", "false")
    awake.click()
    expect(awake).to_have_attribute("aria-checked", "true")
    # The map and the follower watch the position already; asked again, the
    # browser would not answer until it moved
    with page.expect_request(lambda r: "/api/plan?from=" in r.url) as asked:
        again.click()
    lat, lon = asked.value.url.split("from=")[1].split("&")[0].split(",")
    assert (float(lat), float(lon)) == pytest.approx(streets.DOOR)


def test_a_missed_ride_is_searched_again_with_the_setting_on(page):
    _register(page, "renewed")
    expect = playwright.expect
    _pick_route(page)
    expect(page.get_by_text("1 on the map", exact=True)).to_be_visible(timeout=SEE_MS)
    page.get_by_role("button", name="Map", exact=True).click()
    journey, tag = _a_ride_from_the_door(page)
    ride = next(leg for leg in journey["legs"] if leg["kind"] == "ride")
    ride["dep"] = time.time() - MISSED_S
    ride.pop("veh", None)
    held = {"journey": journey, "to": {"lat": END[0], "lon": END[1]}, "tag": tag}
    page.evaluate("v => localStorage.setItem('commuterlviv.following', v)",
                  json.dumps(held))
    page.evaluate("localStorage.setItem('commuterlviv.refresh', '1')")
    page.context.set_geolocation(
        {"latitude": streets.DOOR[0], "longitude": streets.DOOR[1]})

    # No tap: the card's word that the ride is missed asks the search itself
    with page.expect_request(lambda r: "/api/plan?from=" in r.url) as asked:
        page.reload()
    lat, lon = asked.value.url.split("from=")[1].split("&")[0].split(",")
    assert (float(lat), float(lon)) == pytest.approx(streets.DOOR)
    expect(page.get_by_text("Journey updated")).to_be_visible(timeout=SEE_MS)


def test_the_followed_way_is_searched_again_with_the_setting_on(page):
    _register(page, "timed")
    expect = playwright.expect
    # The account is made on the previous page; wait for the map it opens
    expect(page.get_by_placeholder("Stop or place")).to_be_visible(
        timeout=SEE_MS)
    tag = page.evaluate("fetch('/api/catalog').then(r => r.headers.get('ETag'))")
    now = time.time()
    journey = {
        "dep": now,
        "arr": now + 1800,
        "rides": 0,
        "live": False,
        "confidence": "live",
        "backup": 0,
        "legs": [{
            "kind": "walk", "dep": now, "arr": now + 1200,
            "a": -1, "b": -1,
            "pts": [list(streets.DOOR), list(END)],
        }],
    }
    held = {"journey": journey, "to": {"lat": END[0], "lon": END[1]}, "tag": tag}
    page.evaluate("v => localStorage.setItem('commuterlviv.following', v)",
                  json.dumps(held))
    page.evaluate("localStorage.setItem('commuterlviv.refresh', '1')")
    page.context.set_geolocation(
        {"latitude": streets.DOOR[0], "longitude": streets.DOOR[1]})
    # The tick starts with the following, so the wait is measured from the load
    started = time.monotonic()
    page.reload()
    expect(page.get_by_text("Walk to the destination")).to_be_visible(timeout=SEE_MS)

    # No ride is missed, so only the 30 s tick can ask
    with page.expect_request(lambda r: "/api/plan?from=" in r.url,
                             timeout=40_000):
        pass
    waited = time.monotonic() - started

    assert 25 <= waited < 45


def test_the_step_followed_on_a_phone_is_not_cut_short_by_its_buttons(page):
    _register(page, "reader")
    expect = playwright.expect
    _pick_route(page)
    expect(page.get_by_text("1 on the map", exact=True)).to_be_visible(timeout=SEE_MS)
    page.get_by_role("button", name="Map", exact=True).click()
    journey, tag = _a_ride_from_the_door(page)
    held = {"journey": journey, "to": {"lat": END[0], "lon": END[1]}, "tag": tag}
    page.evaluate("v => localStorage.setItem('commuterlviv.following', v)",
                  json.dumps(held))
    page.evaluate("localStorage.setItem('commuterlviv.lang', 'uk')")
    page.context.set_geolocation(
        {"latitude": streets.DOOR[0], "longitude": streets.DOOR[1]})
    page.set_viewport_size(PHONE)
    page.reload()

    head = page.get_by_text(re.compile("^Ідіть до"))
    expect(head).to_be_visible(timeout=SEE_MS)
    clipped = head.evaluate("e => e.scrollWidth > e.clientWidth"
                            " || e.scrollHeight > e.clientHeight")
    assert not clipped


def test_a_stop_near_me_is_the_same_row_as_a_typed_one(page):
    _register(page, "neighbour")

    page.get_by_role("button", name="Stops near me").click()

    # its distance, then the badges of its routes, as a typed result's row
    row = page.locator("[data-hit]").first
    playwright.expect(row).to_contain_text(re.compile(r"\d+(\.\d)? k?m"), timeout=SEE_MS)
    playwright.expect(row.get_by_text("1", exact=True)).to_be_visible()


def test_a_refused_location_says_how_to_allow_it(page):
    _register(page, "hidden")
    page.context.clear_permissions()

    page.get_by_role("button", name="Stops near me").click()

    playwright.expect(page.get_by_text(
        "Location is blocked for this page")).to_be_visible(timeout=SEE_MS)


def _open_account(page, tab="Mine", row="Settings"):
    """The settings are a button beside the Mine tab's switch, named
    "Settings - <username>"
    """
    page.get_by_role("button", name=tab, exact=True).click()
    page.get_by_role("button", name=re.compile(f"^{row}")).click()


def test_a_changed_password_is_the_one_that_signs_in(page):
    username = _register(page, "changer")
    renewed = service.PASSWORD + "-renewed"

    _open_account(page)
    page.get_by_role("button", name="Change password").click()
    page.get_by_label("Current password").fill(service.PASSWORD)
    page.get_by_label("New password").fill(renewed)
    page.get_by_role("button", name="Change password").click()
    playwright.expect(page.get_by_text("Password changed")).to_be_visible(timeout=SEE_MS)
    page.get_by_role("button", name="Sign out").click()
    page.get_by_label("Username").fill(username)
    page.get_by_label("Password").fill(renewed)
    page.get_by_role("button", name="Sign in").click()

    playwright.expect(page.locator("nav")).to_be_visible(
        timeout=SEE_MS)


def test_a_cancelled_password_change_forgets_what_was_typed(page):
    _register(page, "canceller")
    _open_account(page)
    page.get_by_role("button", name="Change password").click()
    page.get_by_label("Current password").fill(service.PASSWORD)
    page.get_by_label("New password").fill(service.PASSWORD + "-unsent")
    page.get_by_role("button", name="Cancel", exact=True).click()

    page.get_by_role("button", name="Change password").click()

    playwright.expect(page.get_by_label("Current password")).to_have_value("")
    playwright.expect(page.get_by_label("New password")).to_have_value("")


def test_a_password_change_under_way_cannot_be_cancelled(page):
    _register(page, "patient")
    held = []
    page.route("**/api/password", lambda route: held.append(route))
    _open_account(page)
    page.get_by_role("button", name="Change password").click()
    page.get_by_label("Current password").fill(service.PASSWORD)
    page.get_by_label("New password").fill(service.PASSWORD + "-renewed")
    page.get_by_role("button", name="Change password").click()

    playwright.expect(page.get_by_role("button", name="Cancel", exact=True)).to_be_disabled()
    held[0].continue_()
    playwright.expect(page.get_by_text("Password changed")).to_be_visible(timeout=SEE_MS)


def test_changing_the_password_is_not_offered_where_the_service_turns_it_off(page):
    def turned_off(route):
        got = route.fetch()
        route.fulfill(response=got, json={**got.json(), "password_change": False})

    page.route("**/api/me", turned_off)
    _register(page, "unoffered")
    _open_account(page)

    expect = playwright.expect
    expect(page.get_by_role("button", name="Sign out")).to_be_visible()
    expect(page.get_by_role("button", name="Change password")).to_have_count(0)

def test_the_walking_speed_reads_on_one_line_in_ukrainian(page):
    _register(page, "walker")
    # signed in once the map is up
    playwright.expect(page.get_by_text("0 on the map", exact=True)).to_be_visible()
    page.evaluate("localStorage.setItem('commuterlviv.lang', 'uk')")
    page.reload()
    _open_account(page, tab="Моє", row="Налаштування")

    speed = page.get_by_text("4,5 км/год", exact=True)
    playwright.expect(speed).to_be_visible()
    lines = speed.evaluate("e => { const r = document.createRange();"
                           " r.selectNodeContents(e); return r.getClientRects().length }")
    assert lines == 1


@pytest.mark.parametrize("size", [PHONE, None], ids=["phone", "wide"])
def test_the_map_buttons_stand_in_one_stack_in_the_apps_order(page, size):
    if size:
        page.set_viewport_size(size)
    _register(page, "stacked")
    names = ("Layers", "Where I am", "Zoom in", "Zoom out")
    boxes = []
    for name in names:
        button = page.get_by_role("button", name=name, exact=True)
        playwright.expect(button).to_be_visible()
        boxes.append(button.bounding_box())
    # one column at the right edge, top to bottom in the app's order
    assert len({round(b["x"] + b["width"]) for b in boxes}) == 1
    assert all(a["y"] + a["height"] <= b["y"] for a, b in zip(boxes, boxes[1:]))
    if size:
        # a phone's stands at the middle, as the app's
        middle = (boxes[0]["y"] + boxes[-1]["y"] + boxes[-1]["height"]) / 2
        assert abs(middle - size["height"] / 2) < boxes[0]["height"]


def test_the_maps_own_buttons_speak_ukrainian(page):
    _register(page, "localised")
    playwright.expect(page.get_by_text("0 on the map", exact=True)).to_be_visible()
    page.evaluate("localStorage.setItem('commuterlviv.lang', 'uk')")
    page.reload()

    expect = playwright.expect
    expect(page.get_by_role("button", name="Наблизити")).to_be_visible()
    expect(page.get_by_role("button", name="Віддалити")).to_be_visible()
    expect(page.locator(".maplibregl-ctrl-attrib-button")).to_have_attribute(
        "title", "Показати чи сховати авторство")
    expect(page.locator(".maplibregl-canvas")).to_have_attribute("aria-label", "Мапа")


def test_the_zoom_buttons_are_not_a_white_square_on_the_dark_map(page):
    _register(page, "zoomer")
    zoom = page.get_by_role("button", name="Zoom in")
    playwright.expect(zoom).to_be_visible()

    assert zoom.evaluate("e => getComputedStyle(e).backgroundColor") != "rgb(255, 255, 255)"


def test_the_attribution_is_not_a_white_pill_on_the_dark_map(page):
    _register(page, "credited")
    credit = page.locator(".maplibregl-ctrl-attrib")
    # hidden here, as the test's blocked tiles credit no one
    playwright.expect(credit).to_be_attached()

    # painted over white, the worst a basemap can show through it, by a canvas
    # that reads any CSS colour, oklab included
    red, green, blue = credit.evaluate("""e => {
        const c = document.createElement("canvas").getContext("2d");
        c.fillStyle = "white";
        c.fillRect(0, 0, 1, 1);
        c.fillStyle = getComputedStyle(e).backgroundColor;
        c.fillRect(0, 0, 1, 1);
        return [...c.getImageData(0, 0, 1, 1).data.slice(0, 3)];
    }""")
    assert max(red, green, blue) < DARK


def test_the_attribution_takes_the_apps_focus_ring_not_an_inverted_one(page):
    credited = {
        "version": 8,
        "sources": {"credit": {"type": "geojson", "attribution": "© Someone",
                               "data": {"type": "FeatureCollection", "features": []}}},
        "layers": [{"id": "credit", "type": "circle", "source": "credit"}],
    }
    page.route("**/style.json", lambda route: route.fulfill(json=credited))
    _register(page, "focused")
    credit = page.locator(".maplibregl-ctrl-attrib")
    button = credit.locator(".maplibregl-ctrl-attrib-button")
    shadow = "e => getComputedStyle(e).boxShadow"

    button.click()
    # its own ring, blue in maplibre's sheet, would be drawn inverted
    assert button.evaluate(shadow) == "none"
    unfocused = credit.evaluate(shadow)
    page.keyboard.press("Shift+Tab")
    page.keyboard.press("Tab")
    playwright.expect(button).to_be_focused()
    assert credit.evaluate(shadow) != unfocused


def test_a_shared_link_opens_its_stop_or_route(page):
    _register(page, "linked")
    expect = playwright.expect
    # signed in once the map is up
    expect(page.get_by_text("0 on the map", exact=True)).to_be_visible()

    page.goto("/?stop=s4")
    expect(page.get_by_role("heading", name="Stop 4")).to_be_visible()

    page.goto(f"/?route={city.ROUTE}&tab=lines")
    expect(page.get_by_text("Stop 0 - Stop 4")).to_be_visible()


def test_an_old_line_link_opens_the_line_in_the_lines_tab(page):
    _register(page, "oldliner")
    expect = playwright.expect
    expect(page.get_by_text("0 on the map", exact=True)).to_be_visible()

    page.goto(f"/?route={city.ROUTE}&tab=route")
    expect(page.get_by_title("The other direction")).to_be_visible(timeout=SEE_MS)

    page.goto("/?tab=route")
    box = page.get_by_role("checkbox", name=re.compile("^Watch (every line|none)$"))
    expect(box).to_be_visible(timeout=SEE_MS)


def test_clearing_the_line_filter_keeps_typing_in_it(page):
    _register(page, "filterer")
    expect = playwright.expect
    expect(page.get_by_text("0 on the map", exact=True)).to_be_visible()
    page.goto("/?tab=route")
    field = page.get_by_label("Filter lines")
    field.fill("zz")

    page.get_by_role("button", name="Clear", exact=True).click()

    expect(field).to_have_value("")
    expect(field).to_be_focused()


def _layer(page):
    """The depth of the history entry the page stands on, as `useBackCloses`
    marks it: 0 with no sheet or card holding one"""
    return page.evaluate("(history.state && history.state.layer) || 0")


def test_back_on_a_phone_closes_the_search_then_the_card_not_the_site(page):
    page.set_viewport_size(PHONE)
    _register(page, "backer")
    expect = playwright.expect
    pill = page.get_by_role("button", name="Stop or place")
    dialog = page.get_by_role("dialog", name="Stop or place")

    pill.click()
    expect(dialog).to_be_visible()
    page.go_back()
    expect(dialog).to_have_count(0)
    expect(pill).to_be_visible()

    # closed by its own Back button, it leaves no entry for a later Back
    pill.click()
    dialog.get_by_role("button", name="Back", exact=True).click()
    expect(dialog).to_have_count(0)
    page.wait_for_function("!(history.state && history.state.layer)")

    pill.click()
    page.get_by_placeholder("Stop or place").fill("Stop 4")
    page.locator("[data-hit='Stop 4']").click()
    card = page.get_by_role("heading", name="Stop 4")
    expect(card).to_be_visible()
    assert _layer(page) == 1
    page.go_back()
    expect(card).to_have_count(0)
    expect(pill).to_be_visible()

    # a reload keeps working: the next sheet still closes on Back
    page.reload()
    pill.click()
    expect(dialog).to_be_visible()
    page.go_back()
    expect(dialog).to_have_count(0)
    expect(pill).to_be_visible()


def test_where_i_am_with_the_location_refused_says_how_to_allow_it_in_words(page):
    page.set_viewport_size(PHONE)
    _register(page, "unlocated")
    page.context.clear_permissions()

    page.get_by_role("button", name="Where I am", exact=True).click()

    # said where a touch user reads it, not only in the button's name
    playwright.expect(page.get_by_text(
        "Location is blocked for this page")).to_be_visible(timeout=SEE_MS)


def test_escape_closes_a_stop_card_on_a_wide_page(page):
    _register(page, "escaper")
    page.get_by_placeholder("Stop or place").fill("Stop 4")
    page.locator("[data-hit='Stop 4']").click()
    card = page.get_by_role("heading", name="Stop 4")
    playwright.expect(card).to_be_visible()

    page.locator("body").press("Escape")

    playwright.expect(card).to_have_count(0)


def test_a_place_saved_from_the_map_held_says_where_it_went(page):
    _register(page, "toaster")
    _save_held(page, "Corner")

    playwright.expect(page.get_by_text("Corner saved. Find it in Mine")).to_be_visible()


def _open_from(page):
    page.get_by_role("button", name="Journey", exact=True).click()
    page.locator("aside").get_by_role("button", name="Stop or place").first.click()


def test_an_ends_search_lists_the_stops_near_me_and_keeps_the_text_typed(page):
    page.set_viewport_size(PHONE)
    _register(page, "nearby")
    _open_from(page)
    field = page.get_by_placeholder("Stop or place")
    field.fill("zq")

    page.get_by_role("button", name="Stops near me", exact=True).click()

    expect = playwright.expect
    expect(page.locator("[data-hit]").first).to_contain_text(re.compile(r"\d+(\.\d)? k?m"), timeout=SEE_MS)
    expect(field).to_have_value("zq")
    expect(field).to_be_focused()
    expect(page.get_by_role("button", name="Pin", exact=True)).to_have_count(0)


def test_nothing_found_in_an_end_offers_choose_on_the_map(page):
    _register(page, "lost")
    _open_from(page)
    page.locator("aside").get_by_placeholder("Stop or place").fill("zzzz")

    choose = page.get_by_role("button", name="Choose on the map", exact=True)
    playwright.expect(choose).to_be_visible(timeout=SEE_MS)
    choose.click()

    playwright.expect(page.get_by_text("Tap the map")).to_be_visible()


def test_back_on_a_phone_leaves_choosing_on_the_map_not_the_site(page):
    page.set_viewport_size(PHONE)
    _register(page, "chooser")
    _open_from(page)
    page.get_by_role("button", name="Choose on the map", exact=True).click()
    expect = playwright.expect
    tap = page.get_by_text("Tap the map")
    expect(tap).to_be_visible()
    # the bar's cross says what it does
    cancel = page.get_by_role("button", name="Cancel", exact=True)
    expect(cancel).to_be_visible()

    page.go_back()
    expect(tap).to_have_count(0)
    expect(page.locator("aside").get_by_role("button", name="From: Stop or place")).to_be_visible()

    page.get_by_role("button", name="From: Stop or place").click()
    page.get_by_role("button", name="Choose on the map", exact=True).click()
    cancel.click()
    expect(tap).to_have_count(0)
    page.wait_for_function("!(history.state && history.state.layer)")


def test_two_layers_closing_at_once_step_back_once_within_the_site(page):
    page.set_viewport_size(PHONE)
    _register(page, "twofold")
    site = page.url
    _, length = _plan_a_ride(page, "live")
    length.click()
    assert _layer(page) == 1
    panel = page.locator("aside")
    panel.get_by_role("button", name="Edit", exact=True).click()
    panel.get_by_role("button", name=re.compile("^From: ")).click()
    page.get_by_role("button", name="Choose on the map", exact=True).click()
    playwright.expect(page.get_by_text("Tap the map")).to_be_visible()

    # the point picked closes the choice and the option shown, in one render
    page.mouse.click(PHONE["width"] / 2, 200)
    playwright.expect(page.get_by_text("Tap the map")).to_have_count(0)
    page.wait_for_function("!(history.state && history.state.layer)")
    page.wait_for_timeout(500)
    assert page.url.startswith(site.split("?")[0].rstrip("/")), page.url
    assert _layer(page) == 0


def test_an_option_kept_under_another_tab_holds_no_back(page):
    page.set_viewport_size(PHONE)
    _register(page, "hidden")
    _, length = _plan_a_ride(page, "live")
    length.click()
    assert _layer(page) == 1
    page.get_by_role("button", name="Map", exact=True).click()
    page.wait_for_function("!(history.state && history.state.layer)")
    page.get_by_role("button", name="Journey", exact=True).click()
    page.wait_for_function("history.state && history.state.layer === 1")


def test_a_phones_end_search_hides_the_journey_panel_under_it(page):
    page.set_viewport_size(PHONE)
    _register(page, "underneath")
    _open_from(page)
    dialog = page.get_by_role("dialog")
    playwright.expect(dialog).to_be_visible()
    # the answers' panel is opaque, so the planner's words do not read through
    panel = dialog.locator(".panel").first
    colour = panel.evaluate("e => getComputedStyle(e).backgroundColor")
    assert not re.search(r"[,/] ?0?\.\d+\)$", colour), colour


@pytest.mark.parametrize("size", [VIEWPORT, PHONE], ids=["desktop", "phone"])
def test_a_filled_end_reopened_says_what_it_holds_and_names_it_as_proposed(page, size):
    page.set_viewport_size(size)
    _register(page, "holder")
    _open_from(page)
    page.get_by_placeholder("Stop or place").fill("Stop 4")
    page.locator("[data-hit='Stop 4']").click()

    page.locator("aside").get_by_role("button", name="From: Stop 4", exact=True).click()
    expect = playwright.expect
    expect(page.get_by_placeholder("Stop 4", exact=True)).to_be_visible()

    page.on("dialog", lambda dialog: pytest.fail(f"asked in a {dialog.type}"))
    page.get_by_role("button", name="Save this place").click()
    asked = page.get_by_role("dialog", name="Name this place")
    name = asked.get_by_role("textbox", name="Name this place")
    expect(name).to_have_value("Stop 4")
    expect(asked.get_by_role("button", name="Cancel")).to_have_count(0)
    save = asked.get_by_role("button", name="Save", exact=True)
    # the field and a filled Save on one row
    assert abs(save.bounding_box()["y"] - name.bounding_box()["y"]) < 8
    if size is PHONE:
        box = asked.bounding_box()
        assert PHONE["height"] - (box["y"] + box["height"]) < 24
    with _saving(page):
        save.click()
    expect(page.get_by_text("Stop 4 saved. Find it in Mine")).to_be_visible()


def test_a_phones_search_field_stands_on_an_opaque_strip(page):
    page.set_viewport_size(PHONE)
    _register(page, "opaque")
    page.get_by_role("button", name="Stop or place").click()

    row = page.locator("[data-field-row]")
    colour = row.evaluate("e => getComputedStyle(e).backgroundColor")
    assert not re.search(r"[,/] ?0?\.\d+\)$", colour), colour
    box = row.bounding_box()
    assert box["x"] == 0 and box["width"] == PHONE["width"]


def test_a_wide_pages_answers_are_a_listbox_its_field_names_the_one_enter_picks(page):
    _register(page, "listener")
    field = page.get_by_role("combobox", name="Stop or place")
    expect = playwright.expect
    expect(field).to_have_attribute("aria-expanded", "false")

    field.fill("Stop")
    listbox = page.get_by_role("listbox")
    expect(listbox).to_be_visible()
    expect(field).to_have_attribute("aria-expanded", "true")
    assert field.get_attribute("aria-controls") == listbox.get_attribute("id")

    for _ in range(2):
        field.press("ArrowDown")
        chosen = listbox.get_by_role("option", selected=True)
        expect(chosen).to_have_count(1)
        expect(field).to_have_attribute("aria-activedescendant", chosen.get_attribute("id"))
    name = chosen.get_attribute("data-hit")
    field.press("Enter")
    expect(page.get_by_role("heading", name=name)).to_be_visible()


def test_a_phones_search_for_an_end_says_which_end_it_edits(page):
    page.set_viewport_size(PHONE)
    _register(page, "whichend")
    page.get_by_role("button", name="Journey", exact=True).click()
    panel = page.locator("aside")
    expect = playwright.expect
    expect(panel.get_by_role("button", name="From: Stop or place")).to_have_count(1)

    panel.get_by_role("button", name="To: Stop or place").click()
    dialog = page.get_by_role("dialog")
    expect(dialog.get_by_role("combobox", name="To: Stop or place")).to_be_focused()
    expect(dialog.locator("label", has_text="To")).to_be_visible()


def test_a_phones_map_attribution_stands_clear_of_the_search_and_the_tabs(page):
    attributed = {**BLANK_STYLE, "sources": {"base": {
        "type": "geojson", "data": {"type": "FeatureCollection", "features": []},
        "attribution": "© OpenStreetMap"}},
        # credited only once a layer draws from it
        "layers": [{"id": "base", "type": "line", "source": "base"}]}
    page.route("**/style.json", lambda route: route.fulfill(json=attributed))
    page.set_viewport_size(PHONE)
    _register(page, "credited")
    info = page.locator(".maplibregl-ctrl-attrib")
    playwright.expect(info).to_be_visible(timeout=SEE_MS)

    box = info.bounding_box()
    for chrome in (page.locator(".field-bar:visible").first, page.locator("nav")):
        playwright.expect(chrome).to_be_visible()
        other = chrome.bounding_box()
        assert (box["y"] + box["height"] <= other["y"] or other["y"] + other["height"] <= box["y"]
                or box["x"] + box["width"] <= other["x"] or other["x"] + other["width"] <= box["x"])
