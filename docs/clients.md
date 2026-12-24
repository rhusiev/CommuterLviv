# The clients

## The web app

`web/` is what you look at: React 19 and Vite, a canvas of vehicles over a
MapLibre basemap.

```sh
cd web && npm install
npm run dev      # http://localhost:5173, proxying /api and /ws to the service
npm run build    # dist/, 69 kB gzipped, static, plus a lazy 265 kB of MapLibre
npm run preview  # http://localhost:5174, the built files with the same proxy
```

Lviv itself is MapLibre GL JS drawing VersaTiles OpenStreetMap vector tiles -
no key and no account - in one of eight styles picked in the layers panel:
colorful, natural, muted and gray, each light and dark (`THEMES` in
`web/src/lib/theme.ts`, `mapThemes` in `mobile/lib/src/map_theme.dart`), named
in the language's strings (`themeNames`). They
come from the deployment's own `/tiles` when `/api/health` says it has them,
and from `tiles.versatiles.org` otherwise - see
[the basemap](deployment.md#the-basemap). A style saved under one of the names
VersaTiles retired - shadow, eclipse, graybeard, neutrino - is read as its
successor.

Vehicles are coloured circles carrying their route number, with a wedge on the
rim pointing where they are going - solid while the vehicle is under way, an
outline while it stands, so a marker always says which way it faces without
claiming it is moving. Stops are circles of 5 px radius with a 2 px edge,
drawn for the routes you have picked; an open line's stops are drawn at every
zoom, so the line framed whole shows where it stops. From zoom 14 (`ALL_STOPS_ZOOM`, 15 in the app's tiles) every other stop
is drawn too, at 70 % strength, and opens its card like the rest, so a stop can be looked
up without watching a route first. Both maps open at 14.3 (`START`,
`startZoom`), past it: three first-time riders found the opening map empty
and did not know a stop could be tapped (2026-12-23). They open around where
the device already is, when it holds a fix taken in the last 10 minutes
(`OPENING_FIX_AGE_MS`, `openingFixAge`) and location is already granted:
the web asks the browser only once its permission reads "granted", the app
reads the fix the phone holds (`Here.known`). Neither asks for a permission,
starts a watch or draws the dot, which stay with "Where I am"; a camera moved
before the fix comes stays where it was. Without one, both open on Rynok
Square. The web keeps the view last left on the device and opens a return
visit there, as the rider left it; the app keeps none.
The stops are drawn under the map's buttons, which float over the map: they
are everywhere at this zoom, so no framing keeps them clear (A3). The routes to pick are in the Lines tab,
grouped under buses, trams and trolleybuses, because tram 1 and bus 1 are
different lines. A route is drawn as the same split chip wherever it shows -
the Lines tab, a stop's card, the Mine tab's pinned stops, a vehicle's card: a
click on its body opens its line, and the eye beside it watches it or stops
watching it. A chip hides nothing behind a right click or a long press. On the map
itself a right click, or a long press on a phone, opens a menu for that point:
save it under a name typed into the menu, plan the way there or from there, or
list the stops within 2 km of it in the search, as Stops near me does for where you are.
A place is known by its name, so a name another saved place goes by is said to
replace that place: in the menu under the name typed, and before a save from the
search, a card or the planner in a dialog that saves only on "Replace". Saving a
place again where it stands asks nothing.
Clicking a stop opens its card: the next departure of each route due there, and
under "Every line here" every route through it. A row that ends a vehicle's trip at
the stop is no departure (`ends`, docs/service.md): a stop with only such rows
says the line ends there, here and under a pinned stop. Pinning it
puts it in the Mine tab, and a toast says so for 6 s (`TOAST_MS`, `toastFor`,
chosen): "Stop 4 pinned. Find it in Mine", with Undo. It floats under the
search on a phone and over the tab bar on a wider page, clear of the card; in
the app it stands over the open sheet, which a SnackBar would stand under
(`toast.dart`). Clicking a vehicle
asks the opposite question: `GET /api/vehicle?veh=<id>` answers with every stop
that vehicle is predicted to reach and when, out to the model's 45-minute
horizon, read off the same predictions the stop card shows - so the two cannot
disagree. The Journey tab plans a journey: tap where you are and where you are
going, and it answers with ways to get there, ranked by arrival - walk to a
stop, ride, maybe change, walk to the door. An end put where you are reads
"My location at 08:31" in its field rather than its coordinates: it is where
the fix was taken and does not follow you, which "Where I am" made it sound
like. The time says so in both languages; a past-tense "Where I was" needs a
gendered verb in Ukrainian. A long name wraps onto a second line and is never
cut, its time kept whole (B-3). A point nothing named,
in its field and at the top of the map's menu, is called by the stop within
300 m nearest to it ("Near Stop 4"), past that by how far the nearest stop
within 2 km is ("650 m from Stop 3"), and only past that "Point on the map";
the app does the same, and also under Mine (A-11: the code said "Point on the
map" where this said coordinates). Already on a vehicle, "I'm on it"
on its card plans from on board it: the From field shows it, there is no time
to leave at, and only its id is sent (docs/service.md). It lasts only while
the planner is open: leaving the planner, or following a journey, drops it, as
the vehicle goes on without the planner. Named sets of routes -
one for work, one for home - live on the server, so they follow the account
rather than the browser. Serve `dist/` with a history fallback: every path has to
return `index.html`, or `/join/<code>` is a 404 and the invite link is dead.

An option the planner lists is one click target until it is drawn on the map: a
click anywhere on it draws it and opens it, and nothing on it opens anything
else. Folded, it says in words what is worth knowing - the hurry pill, its
weakest ride's note on how sure its time is, and how many backups it has, in
the green of the backups button it opens into. Its strip of legs gives a walk
its minutes and a ride the minutes waited for it, by a clock, then its badge and
the minutes ridden; opened, the strip gives way to its rows, where a wait of a minute or more (`WAIT_MIN_S`, the
follow card's) is a row of its own before the ride, and a ride stands on a rail
in its line's colour. Its
summary row stays the one target that folds it again and never turns into
anything else. Opened, every control below it is drawn as one and is at least
44 px tall: a stop's row has a chevron and opens the stop's card, a route's
badge sits in a ring with a map and opens its line, "N backups ›" lists the
backups, and Follow follows it. A note, an outlined pill, and the hurry pill say
why in a bubble over the card on a tap, which moves nothing. The app does the same
(`mobile/README.md`). Drawing an option also frames the map on it - its
walks, its rides and the stops they meet - and rings the vehicles its rides are
planned on (`riddenBy`, from each ride's `veh`) in the colour of the location
dot. Before one is drawn, the options found are framed all together with
both ends, as soon as a search answers, so a start off the map is in view. The
framing, and a line's from the
Lines tab, keeps clear of the panel open over the map. The app keeps it above
its bottom panel. The web uses the widest strip the panel leaves free, measured as
the fit is made, or the whole map when no strip is 120 px wide past its
padding (`lib/padding.ts`).

An option can be followed. Follow on it moves to the map, turns on the dot
where you are and puts a card at the bottom that says what to do now: walk to
the stop, wait there, with when the vehicle is due, get off at the next, or that
you went past it or off the way. The map keeps the dot in the middle with each
fix, through a zoom too. A pan by hand lets go of it, so the way ahead can be
looked at, and the locate button takes it back. The map draws only what is
left (`underWay` in `lib/legs`): the legs already done are dropped once you
wait or ride, and while you walk, the walk under way is drawn from the dot
along what is left of its line, so the start moves with you; off the line
the walk is left as planned, which the card says. Off the way, the card offers
Show other journeys: one tap opens the planner searched from where you are,
and the rider picks the journey to follow; the followed journey is kept
until another is picked.

The card's times are not the plan's frozen ones. Every step still to come is
worked out on the device from the live predictions at the stops each ride is
boarded and left at and from the metres left on the walk under way (`liveRows`
in `lib/legs.ts`, ported to `mobile/lib/src/legs.dart`): a walk under way ends
when its remaining metres take it at the pace it was planned at, a ride keeps
its boarding time and takes its arrival from the vehicle's prediction, and the
walk and the arrival after it move with it. With a prediction for its stop, a
step therefore never claims to end at a time already gone by. When the next
ride to board leaves `LATER_S` (120 s, chosen) or more after the plan's time,
the card says so in amber, "Leaves 11:08, later than planned", until it is boarded.

The plan itself is searched again when you ask, and, with "Keep the journey
updated" on under the account, at once when a ride is missed and every 30 s as
well. That search starts from the fix, or from on board the vehicle ridden when
one is known, and is what sends a position; while it is off, the follower sends
nothing and a fix leaves the device only when you ask for a search. The result
is followed when the plan broke (a ride missed, the stop carried past, or a
fix off the walked way) and is still broken when the search returns - a jump
of the GPS that has cleared by then moves nobody - or reaches the door
`BETTER_S` (120 s, chosen) sooner than the live plan does; otherwise the plan
stays, so a jumping prediction does not move the rider. The card says
"Journey updated" for 15 s after it changes.
`betterPlan` and `samePlan` in both ports hold that rule.

`Follower` in `web/src/lib/follow.ts`, ported line for line to
`mobile/lib/src/follow.dart`, works it out from the device's own fixes and the
vehicles as the map draws them, on the device: it sends nothing, and where you
are leaves the device only when a search is asked for. Boarding is told from
the fixes, not from a vehicle coming near. You must have gone `BOARD_M` (100 m) along the ride's line, away
from the stop, faster than `WALK_MAX_MPS` (2.5 m/s), over at least
`BOARD_FIXES` (3) fixes. Only then is the vehicle you are on picked, as one of
the route's that kept pace with you - seen beside you for half the fixes and
moving at least half as far - and the planned one wins whenever it did. A tram
standing at the stop as you ride away is passed over, and so is a vehicle on
another route. A ride whose vehicle is not found yet still counts as a ride,
and the vehicle is looked for again: the map draws the one you boarded standing
for some 10-20 s after it leaves, because a fix reaches the server about 10 s
after the vehicle took it at the median and 19 s at the 90th percentile, and
the server holds a vehicle still until a fix shows it moving (`_moving` in
`commuterlviv/live/state.py`). The vehicle found is kept only while it stays
beside you on the leg's route, and is looked for again after `LOST_FIXES` (5)
fixes without it. That also covers its id coming back on another vehicle: the
server frees the id of a vehicle quiet for 300 s (`GAP_RESET`) and hands freed
ids out again oldest first. The card says to get ready to get off once the ride
is past the last stop before yours, from the stops the server sends with each
ride (docs/service.md), and right from boarding on a ride of one stop. A ride
without them - from a reported journey, say, or an older server - gets ready
`SOON_M` (400 m) before the stop instead.

Fixes are not all told true. After the screen locks the GPS reacquires by
wandering hundreds of metres for some seconds, and both position sources
interleave and hand over a last-known fix on a resumed listen. A fix no
travel explains - further from the last kept fix than `MAX_PLAUSIBLE_MPS`
(25 m/s) over the time between them, beyond what both reported errors
explain - is dropped; the last-known a resumed listen hands over is fresh
(60 s) and in taken order on Android and iOS, and the phone holds nothing
older than the fix it holds. What is left is medianed over the last three
fixes before metres left or off the line is said, a past-stop word needs
three fixes in a row past the stop, and a walk arrives at its end on two
fixes in a row within `ARRIVE_M`. On a ride whose vehicle keeps pace with
the fixes the rider is where it is, however far a straying fix lands.

A tap on the card lists every step of the journey with its start and end:
each walk, each wait of a minute or more (`WAIT_MIN_S`) at a stop, and each
ride with its route and its two stops, the step under way marked. A walk that
starts where it ends and that the plan gives no time, from a stop or to a door
beside it, has nothing to do and
is not listed, here or as an opened option's last row; on one, the step it
leads into is marked. The rows are built by `rows()` in `web/src/lib/legs.ts`, ported to `mobile/lib/src/legs.dart`.

The card also watches the next ride to board. `Follower.reach` times when you
get to its stop: on foot, from the metres left at the pace the journey was
planned at (the usual walking speed unless it was changed for it) and
at the hurrying one (the usual, if hurrying is off); on a ride, from when the
vehicle ridden is predicted at the stop to get off at, plus the walks to the
next ride. `judge` sets that against the vehicle's predicted arrival, or the
timetable when it is not tracked: caught at the usual pace, caught only by
hurrying - or, for a tracked vehicle, within `GRACE_S` (10 s) of it, as the
planner does - or missed. Predictions jump, so `Watch` says a worse word only
once it has held for 10 s, or at once within 120 s of leaving; a better word is
said at once. It judges again with each fix, each word of arrivals and every
second, so a held word is not left waiting for the next fix. Hurrying is urged
only on foot, with an amber pill giving the pace that gets to the stop with time
to spare, from the metres left (`needKmh`). The time to spare is half
(`MARGIN_SHARE`, chosen, not derived) of the slack the planner keeps for a
change that far ahead (`CHANGE_AHEAD`/`CHANGE_SLACK`, copied from
`commuterlviv/plan/scan.py`), as a vehicle comes early as well as late. When that
pace is over 12 km/h (`HURRY_KMH`), the pill gives the one that gets there as
the vehicle leaves; either is rounded up to 0.5 km/h. A hurry option in the
planner carries the same pill for its walk to the first stop (`plannedKmh`).
On the follow card its ⓘ says why under it; an opened option says it from the
start.
The pace is only said: whether the ride is caught is judged at the hurrying
speed set, as above. On a ride the card warns ahead that the change will need it, with
"Find another way". A missed ride says the journey no longer works, with
"Search again". Either search asks for the same destination from on board the
vehicle ridden, sending only its id, or else from where you are, sent only on
that tap. It runs on its own, and the journey stays followed until another
option is followed. Waiting at the stop, where the vehicle is in sight, nothing
new is said - a ride already missed stays missed, the one there being a later
one. Nor is anything said while the vehicle ridden is not known.

A followed journey is kept on the device, with the destination, how far along
it was and the catalog's ETag, and is picked up again after a reload or a
restart (`web/src/lib/followed.ts`, `mobile/lib/src/followed.dart`). It goes
when it is ended, arrived or replaced, on another catalog, whose stop and route
positions it would misread, and 2 h past its arrival (chosen, not derived). On
the phone, a catalog renewed while the app runs drops it too.

By default it follows only while the app is on screen. The app has a setting,
off until turned on, to go on with the screen off: on Android a foreground
service keeps the location updates running behind an ongoing notification that
repeats the card, on iOS the location updates run in the background, and both
sound an alert once when it is time to get off, when the stop is passed, when
the next ride is caught only by hurrying or will be missed, and on arrival. On
Android that alert is a notification of its own, which the next update takes
out of the shade again: the ongoing one says the same and keeps it current, so
the copy would only go stale beside it. Neither asks for background location: the updates were started while
the app was open, which the while-in-use grant covers. A browser cannot locate
with the page hidden, so the web card offers only to keep the screen on
(the Screen Wake Lock API) for as long as the journey is followed. The web
map's dot, the follower and every ask for where you are share one position
watch (`web/src/lib/position.ts`). A browser already watching may not answer a
second watch or ask until the device moves, so whoever comes later is handed
the last fix - as the app's one `Here` does.

One palette, two clients. `web/src/app.css` declares five colours, two radii and
one shadow in a Tailwind `@theme` block, and `mobile/lib/src/theme.dart` repeats
the same values; two of the colours, the near-black plate and the sky accent,
are the two colours in `web/public/icon.svg`, so both apps are the colour of
their own icon. Above that sit the utilities everything is built from - `panel`,
`bar`, `fab`, `inset-panel`, `btn`, `btn-quiet`, `field`, `field-bar` - and each
is translucent, blurred, a hairline ring and a soft shadow rather than a border,
because the map underneath is the context. The app's `Floating` is the same 80%
panel over a blur of the map behind it. Its blurs are grouped
(`BackdropFilter.grouped` under the home screen's `BackdropGroup`), so on
Impeller every surface shares one read of the map behind it instead of each
taking its own on every frame; on Skia, and outside the home screen, each still
blurs on its own. A dialog dims the page and, on the web,
blurs it. "Blur behind panels" in the layers panel turns all of it off, for a
phone that stutters under it, and the surfaces that blurred are then solid
(`no-blur` on the web's `<html>`, `Blurring` in the app). Nothing outside `app.css` names a `slate-*` shade for a surface.
Whatever looks like one control is one target to its edge: a bar's inset is its
buttons' own padding, with the highlight on a span inside (the tab bar), and a
bare icon gets padding taken back by a negative margin (`-m-2 p-2`) rather than
a hit area the size of its glyph. Everything that folds says so the same way:
its chevron points where the content will go. A card opens downwards, so it
shows ▼ closed and ▲ open. The panels fold to the edge they stand on - the top
of a wide page, the foot of a phone's and of the app - so an open panel shows ▲
on a wide page and ▼ on a phone, and a folded one the other. A folded panel opens
from its title as well as from its chevron. A pill holding two targets, the route chip,
is a split button - two shapes a hair apart - since one pill with a divider lit
only the half pressed and read as a pill that does not all respond.

Nothing is docked to an edge. The map is the whole window in both clients and
every piece of chrome floats over it: the search, which stands only over the
Map tab, the panel of the tab open, the
tab pill at the bottom where a thumb is, round buttons for layers, locate and
zoom in that order in one stack - at the middle right on a phone, in both
clients, and under the header on a wider page - and cards that rise off the
bottom rather than out of it, over that stack. That is why the
web layout is one `relative` box of absolutely positioned pieces instead of a
column, and why the phone's `Scaffold` has neither an `appBar` nor a
`bottomNavigationBar`: `floatingTop` and `floatingBottom` in `theme.dart` are
what anything scrollable uses to clear the two floating bars.

A phone's page is laid out as the app is: what is read at the top, what is
pressed at the foot, over the tab bar. Each panel ends there with its frequent
controls last, and the search is a pill that opens with its field at the
foot, on the keyboard, the map dimmed behind a veil a tap on which closes it,
and the answers in a panel standing on the field, as tall as they are
(`StopSearch`, `stop_search.dart`). The panel reads upward from the field:
the Saved and Recent toggles (and Stops near me over the map), a field's own
actions, three saved places as pills, the last three picks, then in the app
the three stops nearest a located phone; once typed, the best match lowest. The tab bar steps aside while a field has
the keyboard. From the `sm` width up every tab's panel, and the search, stand in
one place at the top left, and the cards under the search there. `lib/screen.ts` holds what the two layouts are told
apart by. The rules behind this are in docs/design/language.md.

The planner's ends fold into one line once there are options, and opening them
again hides the options until they are done with. When to leave is a time
and a day, the app's own controls in both clients, never the device's pickers
(`Leave.tsx`, `leave_picker.dart`). The time is a field on the 24 h clock in
either language, typed ("9", "0900", "730", "9:30", "7:5") or stepped by
exactly 15 min with its − and + (and the arrow keys on the web), with a ✕ that
empties it.
Left, a time typed reads on the clock, "07:05". Anything else stays as typed,
ringed in red, and Find says "Use 24 h, like 07:30" under it until it is
mended: dropped, a typo went unseen. Under it, the
day is three chips: Today, Tomorrow and "Other day…", which opens the days the
server still plans for, up to 29 days ahead, and then names the one picked.
They open titled "Other day", with a close button, as a grid a week a row from
Monday, so the next seven read first: on the web a popover beside the chip,
in the app a floating sheet at the foot, where its panel stands. A later day
picked with no time puts the cursor in the time field, ringed in the accent
as what to set next. The
two are kept apart (`Leaving` in `lib/leave.ts` and `leave.dart`): a day picked
brings no time with it, and a time emptied keeps its day. Today with no time is
now, which stays the present; a time today well past (5 min, as the current
minute may pass before Find) is not moved to tomorrow but holds Find back, as a
later day with no time does, whose field asks for one. Find then says why
under it, as it does for the ends: a time passed or mistyped first, ringed in
amber or red, as it was just set, then the ends. The empty ends read "Stop or
place" muted, as "Now" does, not white as a value; an end's clock time, "My
location at 14:27", stays whole when its name is cut short. One button beside Find holds every other choice, in a panel
that floats: the order, the types ridden, the timetable and the pace. The pace is
this journey's alone. It starts at the usual one of the settings, never writes to
it, and goes with the journey when it is followed.

What goes where is decided by what a control does, not by how often it is
wanted. Which routes are tracked is the Lines tab's. Layers change
what the map draws - the route lines, the traffic, the basemap - and live in one
sheet behind a layers button, whose icon is lit while anything in it is on.
Everything belonging to the account rather than to the map is one tab, Mine. A
switch, at its foot on a phone, shows one list at a time, so none hides another below it:
Stops, the pinned stops with what is due at each - one chip a line, the app's
with that line's next three calls in it - dragged by a grip to reorder;
Places, the saved places; and Sets, the route sets (a tap makes one the watched
selection). In the app a row of any of them is renamed or removed from a menu on
a long press - a pinned stop is only unpinned, as it wears the stop's name; the
web gives each row its own buttons, a set's Rename among them. A set is renamed
in the sheet it was first named in. Saved under a name a set already has, the
lines watched update that set: its Save reads "Update" with the name. The tab keeps the list it was left on.
Beside the switch, a button named with the username opens the account itself,
in the same groups and order in both clients: who is signed in (or the guest's
sign-in), the language, Journeys (pace and timetable, keeping the journey
updated, following with the app closed), Privacy (private mode and what it
holds), Server and account (the server, the password), and signing out below
a rule so it is never the tap next to anything else. Under the
speeds, "Show close options", off until turned on and kept on the device, asks
every search for ways another beats only narrowly as well (`&close=1`,
docs/service.md); they are listed among the others, by arrival. Beside it,
"Use the timetable", on unless turned off and kept on the device too, may be
changed for one journey in the planner's options, as the pace is, which leaves
the setting as it was (`&timetable=0`): off, no ride rests on the timetable
alone, only on vehicles being tracked, which reach some 45 minutes ahead. It is
never turned on unasked: an answer with nothing to ride warns that it is off,
with a button to turn it on for this journey - and, leaving later than that,
that it is too early to track any. The time to leave is never stored
(`HeldLeave` in `leave.dart` and `heldLeave.ts`): it is now again after a
restart, once the planner has been out of sight for an hour, or when the planner
is opened past it. Out of sight means another tab or the app in the background:
the planner stays open under another tab, so its options found, the option
open and this journey's pace and timetable choice are still there on return,
and go back to the usual ones with the leave time after that hour. Options
found to leave now are searched again on a return after a minute or more out
of sight, as their waits no longer hold, unless a journey is followed. While
that search runs the old options keep their room but are not shown, and once
it answers, an option riding the same as the one that was open - the same
routes boarded at the same stops (`sameRides` in both) - opens in its place. While a journey is followed, its option in the
list reads "Following" where Follow stood, and its times, the wait at the stop
included, are the live ones the follow card says (`listedAs` in both). A ride on timetable times is said in amber ("Timetable",
"Next trip"), a line nothing has been seen on in red ("Line unseen"), and a
journey on tracked vehicles is always listed beside a faster timetable one. "Keep the journey
updated", off until turned on and kept on the device too, searches a followed
journey again every 30 s (the follow card above). In the
app that is a sheet; on the web it takes the lists' place until it is pressed
again. A pinned stop is listed there once, with its arrivals.
Nothing that is a toggle and nothing that signs you out sits loose on the map.
That is `LayersSheet` and `AccountSheet` in `mobile/lib/src/sheets.dart` and
`mine_tab.dart`, and `LayersPanel.tsx`, `MinePanel.tsx` and
`AccountSettings.tsx` on the web. A server that needs no account lets the app
in as a guest, and so does an offline phone with a cached catalogue: the
account sheet says nothing is synced and offers a way to sign in, and every
list is kept on the device. A "Private mode" switch beside it plans on the
device from the downloaded city instead of asking the server, so no location,
destination or saved data ever leaves the phone; the map draws from its
downloaded pack, offered in the account sheet and over the map until it is
held, and the route-update switch hides. Flipping the switch restarts the
home screen in the new mode - socket, planner and saved data with it.

The four tabs are Map, Lines, Journey and Mine - in Ukrainian Мапа, Лінії,
Поїздка and Моє, since "Маршрут" for a journey read as one of the "Маршрути", the
routes. The Lines tab is a panel over the map, as the planner's is, in both
clients. It keeps apart what the map watches and the list of routes. What the
map watches is one toolbar row, at the panel's foot on a phone, within a
thumb's reach, and at its top on a wider page: a box that, as a mail client's select-all,
watches every route when none is and none when any is (empty, part-ticked or
ticked as the routes watched), the count watched out of the catalog's, a picker
of the saved sets once there are any, a button that saves the ticks as a new set
under a name asked in a floating field, and, once they differ from the set
watched, Update, which saves them into it. The picker keeps that set's name,
marked edited by a pencil, and its menu offers "Update <name>" first; lines
watched that are exactly a set's show that set, chosen or not (`shownSet` in
both). Either end of the
box leaves no set active. What the map watches is kept on the device
(`commuterlviv.watched`) on every change and is what it watches at the next
start, a set or not; the account's active set decides only on a device that
has kept nothing yet, and on the web a link's `?routes=` wins over both. Apart
from it are the filter field and two filters that
narrow only the list - Near me, keeping its icon whether on or off (the
routes of the stops within 500 m of the device's fix, asked for only when
turned on; 500 m is chosen, not derived) and Watched only - then the last five
lines opened (kept on the device) as a row of the same route chips, then the
grid of route chips, whose body opens its line and whose eye ticks a route.
Renaming and deleting a set is in Mine. An open line uncovers the map and draws
only that route, over a followed or planned journey, beside a panel with a back
button, a toggle between its two ways named by the last stop, and its stops
in order. Above the way, three plain chips say when the line runs and how often:
its first and last departure today from the way's first stop and, around now,
the typical gap between departures (`lineHours`: the median gap of those within
30 min either side, chosen, not derived), from `/api/departures`
(docs/service.md). A gap is left out where fewer than two leave in that window,
and all three before the departures are known. Its chevron folds it to its title,
leaving the map to the line, and a line opened next starts unfolded. Each stop shows when this route is
next due to leave there, skipping a row that ends a trip, and says the line
ends at a stop with only such rows. The time is greyed and marked by a clock
while the vehicle is still finishing its previous trip, so it comes from the
timetable, and a vehicle is marked by its type's icon at the stop it reaches
soonest; the list's "?" hint says what both marks mean, in both clients. The order is the
server's: each shape line carries the stops of the longest trip on it
(docs/service.md). That way's stops are watched after the pins, the open stop
and a followed journey's, up to the server's cap of 64. That is `LinesPanel.tsx`
and `lib/lines.ts` on the web, `lines_tab.dart` and `lines.dart` on the phone.
The tab bar is one design in both clients: each tab an icon and its label,
the label beside the icon while every label fits so and under it on every tab
otherwise (`TabBar.tsx`, `_Tabs` in `home.dart`). The web's `?tab=` names the open tab - `map`,
`lines`, `plan` or `mine` - and `?route=` the open line. A link from before,
`?tab=times` or `?tab=saved`, opens Mine, and `?tab=route` the Lines tab, on
the line when the link names one.

Changing the password is offered only where the service says it allows it
(`password_change` in `/api/me`), which it does not by default. Where offered, it
asks for the current one and the new one, and keeps the
form open with the service's reason while it refuses. Once taken, every other
device is signed out and so is this one's remember-me, so this device too signs
in again once its session lapses. That is `PasswordForm.tsx` on the web and
`mobile/lib/src/password_dialog.dart` in the app.

A route is named the same way everywhere: the kind of vehicle as a glyph, then
the number. The city writes the kind as the letter in front of the number - `А25`
is a bus, `Т07` a tram, `Тр33` a trolleybus - which only helps a reader who knows
that and reads Cyrillic, so `routeNumber` in `web/src/lib/sprites.ts` and
`mobile/lib/src/map_theme.dart` strips it and `RouteBadge` draws it instead. The
glyphs are three line drawings in `RouteBadge.tsx` and `route_badge.dart`, the
same 24-unit box in both, because no icon set carries a trolleybus. On the map
there is no room for a glyph in a 26 px circle, so the badge is the number alone
and the hue carries the kind - which it already did.

`tool/icons.sh` draws every icon of all three clients from that one SVG,
including the `maskable` PNG the manifest points at, which is framed like the
Android adaptive icon because a browser crops it.

It installs. `web/public/manifest.webmanifest` and `web/public/sw.js` make it a
progressive web app: an icon on the home screen, no browser chrome, and a shell
that opens without the network. The worker caches only what it has already
served - hashed assets under `/assets/` for good, the document network-first -
and never `/api` or `/ws`, because a minute-old arrival time is worse than none
and a cached session would lie about who is signed in. Offline it opens and says
the service is not answering, which is the truth: the times come from the socket.
In private mode the clients instead poll `GET /api/live` every 60 s, at once
and on resume, and open no socket: the snapshot is one public body, identical
for every rider, so there is nothing per user to hold on the server
(docs/service.md). A 304 keeps the snapshot held; a failed poll keeps it too,
says offline and tries again at the next tick. It feeds the map, the stop
cards and the follow card, and a "Live as of hh:mm" line says how live it is -
under the private chip on the phone, in the header on the web. It carries no
user input and holds nothing for a report.

When the service says the vehicles have gone quiet - too few reporting for the
trips the timetable has under way, see
[the service](service.md#when-the-vehicles-go-quiet) - an amber banner with a
siren over the map is titled "Possibly an air raid alert", and below the title
says that few vehicles are reporting, so positions and arrival times may be
missing or off. It says "possibly":
a failing feed looks the same. Closing it hides it until the vehicles report
again and go quiet anew, and it is never shown while the socket is down, when
the service cannot say either way.

The language is Ukrainian, with English for a browser that asks for it;
`web/src/lib/i18n.ts` holds both dictionaries, MapLibre's own button labels
included, and the picker is in the account menu. Changing it reloads the page;
the phone app, which shares the same keys, switches without a restart.

A guest uses the app without signing in. Where the service takes accounts as
optional a 401 is a guest, with nothing synced, and where the network is dead
but a catalog is held the held catalog starts one: the account area reads
"Guest - nothing is synced" with a sign-in. Sets, pins and places then live on
the device, in the server's shapes, under `commuterlviv.local.sets` - the
guest's key; an account adds its encoded name as a suffix, so two riders on one
browser keep separate lists. Signing out drops that account's key, not the
guest's.

Private mode plans on the device and sends no location or destination. The
switch sits in the account sheet and in the layers menu, and reads that
switching reloads the page: the reload rebuilds the socket and the planner.
While it is on a chip reads "Private" on a phone-sized screen and
"Private - planned on this device" above it, no socket
opens, and no `/api/sets`, `/api/pins` or `/api/places` call leaves
- the account's lists are the device's own, and the account area says sync is
off. A private search carries no report id, so it cannot be reported: under
its options the panel says reporting is off, and the account sheet says
reports are off, with how to switch back online to report one. The planner is a `LocalPlanner` built from the offline bundle, which
`GET /api/offline` answers with an ETag and the page keeps in IndexedDB
(database `commuterlviv`, store `offline`), parsed and wired once per city and
kept in memory - an online page never opens the database. The catalog is asked
for fresh, falling back to the held one with a note, and a failure with
nothing held says no city is held yet. Without a bundle the server planner stays, the allowlist refuses the
search, and the panel says the city is not downloaded. The basemap is one
download too: `GET /api/tiles/pack` answers the whole map in one 16 MB file -
every vector tile the styles draw in the held bbox, the eight style JSONs, the
one sprite set and the glyph ranges MapLibre renders labels from - with an
ETag, and the page keeps it in IndexedDB (database `commuterlviv-mappack`,
store `pack`), parsed once and read per entry. The map tab downloads it on a
tap, with its progress in the button, and only in private mode; an online page
never opens the database. Once held, MapLibre draws every zoom from it: each
source's tiles are rewritten to `pack://`, the sprite to `pack://sprites/base`
and the glyphs to `packglyphs://`, answered by two protocols from the pack's
entries, so no tile, style, sprite or glyph request leaves the device. The
account sheet says whether the map is downloaded, with its size. The browser
may clear IndexedDB; the pack then downloads again when the rider asks, online.
Switching themes stays local: every theme's style rides in the pack.
(`commuterlviv.searchMode` says
which mode, `commuterlviv.lastUser` names who last signed in).

Smoothness is the reason for the shape of the code. Positions arrive every five
seconds, and between them each vehicle is interpolated towards where the server
last put it, eased over 1.2 s, with the heading taking the short way round.
Nothing about a position passes through React: the socket writes into a plain
`Map`, the animation loop reads it, and React only ever hears about the
connection, the arrivals and the vehicle count. Route badges are rendered once
into offscreen canvases, so drawing four hundred vehicles is four hundred blits
rather than four hundred text layouts. The overlay draws inside MapLibre's own
render pass and projects points with the same Web Mercator formula the basemap
uses, so panning moves the city and the vehicles in the same frame. It asks
MapLibre for the next frame only while a vehicle still eases to its last report
(`Live.easingUntil`, 1.2 s after each five-second frame); otherwise a camera
move, a new report, a fix or a change of what is shown asks. Asking every frame
kept the whole map rendering at the display's rate with nothing moving: idle on
the map, headless Chromium's main thread went from always busy to idle, and
with every route watched to busy 30% of the time (2026-10-28).

## One product

The app and the web do the same task with the same layout, controls and words.
Where the two differed, one design was picked and applied to both (2026-12-23,
from critique rows A-08 to A-33, B-05 and B-40):

- Tab bar: the app's, an icon and a label on every tab. Material's and iOS's
  tab bars both label every tab; a bare label pill left the web without the
  glyphs the app's riders learn
- Map buttons: one stack in one order, layers, where I am, zoom in, zoom out,
  centred at the middle right on a phone in both clients (the owner's
  exception to the thumb rule). The web phone gains the zoom buttons the app
  has, as its own fabs rather than MapLibre's control. A card goes over the
  stack, and the stack over the card only while the layers are open
- Lines: the web's, a panel over the map as Journey is, in place of the app's
  opaque page. On a phone the routes are read at the top, and the filter, then
  select-all, the set picker and Save stand at the foot within a thumb's
  reach; a wider page keeps the toolbar at the top, where its other panels
  start
- Settings: the app's groups in the app's order on both, signing out last as
  the web had it. A row one client cannot have says so where the other lists
  it: the web lists "Follow with the app closed" with "In the phone app".
  Both are one page, the web's, control for control (2026-12-23, B34, A40):
  the language chosen in its rows, then under "Journeys" the walking speed's
  stepper, hurrying, close options, the timetable switch, the journey update
  and following with the app closed, all in their rows. The app had the
  language and the speeds behind rows that opened sheets over the settings,
  a step the web does not ask for; back now closes the settings. On both a setting is a short label, its control at the row's
  right end and its explanation behind an ⓘ (`HintedLabel`, `Why`), never a
  sentence under the row; a row that sends data, private mode, keeps its
  line. The gear is named "Settings - <account>" on both. Ukrainian says
  "поруч" for near everywhere: "Зупинки поруч", "Поруч із зупинкою …"
  The server, GPS only and the city download have no web row: a page talks to
  the server it came from, a browser picks no location provider, and the web
  fetches the city on its own in private mode
- Cards on a wider page: a stop's, a vehicle's, a place's and the follow card
  stand in the panels' column at the top left, under the search, where every
  other panel of a wider page stands, not at the foot's middle
- The ends folded into one line read "From → To" on both: the web's chevron
  read as a breadcrumb
- Distances to a stop: one rounding on both, metres to 10 under 1 km and
  kilometres to 0.1 past it, "500 m", "1 km", "1.5 km", rather than "1002 m":
  the two clients measure a metre or two apart, and "501 m" beside "500 m"
  read as two answers (2026-12-23, C20261223e A48). A Ukrainian count takes
  its noun's form, "1 запасний", "2 запасні", "5 запасних", never "Запасних:
  2" (A63)
- A stop's row in a search is one row everywhere, typed, recent or near:
  its name, its distance when it has one, then its routes' badges
- A stop card's Due next: the web's count, one chip a route at its next
  departure (`nextPerRoute` in both). The app listed up to eight calls, a
  route twice; a route's later calls stay under a pinned stop in Mine
- Chips that choose or filter: the web options' style on both, an outline
  in white at 15%, lit while chosen by an accent fill at 15%, an accent ring
  and accent text (`chipTheme` in `theme.dart`, `Choice` and `Narrow` on the
  web). The language marks a choice by an outline; the app's grey fill read
  as a button, and the web's Lines filters lit their ring alone
- From and To fields: the language's field on both, a raised fill at 70%,
  a hairline and the search glyph, in place of the app's accent-outlined
  button. A field opens a search; an outline in the accent read as an action
- Pinning a stop: the pushpin on both, in the search's rows and as an icon
  toggle beside the stop card's close button, and the empty list of pinned stops names the
  pushpin. The web's search pinned with a star, which elsewhere saves a place
- Reporting a search: one button on both, "Send the results and live data
  to the developers" with a flag, saying what it sends and to whom beside the
  control, as the language asks. The web's was underlined bare text that
  said neither
- A stop's card: the web's (2026-12-23, C20261223e A17-A24, A44, B1, B12,
  B31). A card over the foot of the map, above the tab bar and with no
  scrim, in place of the app's modal sheet: the tab bar and the map stay in
  reach, a tap on the map away from a stop closes it, and back closes it
  first. On a phone it keeps below the map's buttons, so Zoom out stays clear,
  and what does not fit scrolls under its name. The title is the name and the
  code as a secondary tag; pin and close are icon buttons of one size, so a
  tap on pin moves nothing. "Journey from here" and "Journey to here" are
  quiet pills, from before to, and the hold menu offers them in the same
  order. A watched route's chip wears a check on both. Close and the drag
  handle are icons from the set, not glyphs
- Mine: the web's (2026-12-23, C20261223e A31, A32, A40, A42, B22, B32). A
  panel over the map at the foot, as tall as what it holds, the list on top
  and the sections and the gear at its foot, in place of the app's
  full-screen page. The empty places list says the same in both. Pinning a
  stop or saving a place says so in a toast with Undo, "Home saved. Find it
  in Mine", which drops "Find it in Mine" while the Mine tab is up; saving a
  place again where it stands says nothing. A saved place's row in the app
  names the stop it is at or near, and past 300 m how far the nearest stop
  is, "650 m from Opera", never only "Point on the map"
- A set's rename and delete: the web's (2026-12-23, C20261223e A41, B13,
  B33). A pencil and a cross on the set's row, each named for the set, and
  delete asked on the row itself, "Delete this set" or Cancel, in place of the
  app's menu of two and its dialog. The app renames in a sheet titled
  "Rename set “Work”" with its field on the keyboard, as a phone field
  stands; the web renames in the row, its field's ring drawn inside so the
  list's edge does not clip it. The sheet that names a new set is titled
  "Save as a set". On a phone the set menu and the save popover open upward,
  clear of the tab bar; with nothing watched the save note closes on the
  first tap elsewhere and that tap still acts, so the first eye tapped
  watches its line
- A search's answers: the web's rules on both (2026-12-23, C20261223e
  A22, A28, B36, U4-1). A section is named only once the list holds more than
  one kind of thing. A failed place search is said under "No stop found"
  with nothing found, and with stops found as a quiet row after them. Nothing found offers
  "Stops near me" as the next step, and a Lines filter nothing passes offers
  "Clear filter", which empties the field and turns Near me and Watched only
  off
- The search sheet (2026-12-23, the owner's "A" with "two separate buttons
  that toggle the list to show all Recents and all saved places (with
  search)"; C20261223f A-5, A-10, A-14, A-15, A-18, A-19, A-20, B-9, B-11,
  B-12). The web phone's layout on both, and the app's own tests at 1.3 text.
  Saved and Recent are choice chips, lit while on, each listing all of its
  kind (20 picks kept on the device, three offered) for the typed text to
  narrow, with a field hint naming it; an empty list says how it fills. A
  failed place search under stops found is a quiet row naming its cause,
  "Places need a connection" or "Place search is unavailable". A field's
  search offers no pin on a stop: it picks an end. A stop's code is a muted
  tag only where another stop has its name. Names wrap, never cut. Icons
  from the set: a star for saved, a turned-back clock for recent. A wide
  page keeps Stops near me as the target in the field and the toggles at
  the top of the answers under it
- Map chrome and the Lines tab (2026-12-23, C20261223e A16, A56, A58, A64,
  B10, B11, U5-3). The app hides the map's buttons while a panel spans the
  map, as the web's phone does, rather than leaving them half under it. A
  route chip's name is the route as a rider says it, "Bus 1", "Автобус 1",
  without the city's letter, and its eye says "Watch Bus 1 on the map". The
  web's top pill counts what the map draws, "3 on the map", "3 на мапі", the
  same meaning in both languages. The tab already open, tapped again, goes
  back from a line to the list. The app's locate button shows a spinner while
  it waits for the first fix
- Swapping the ends while options stand searches the reversed journey at
  once, on both. It cleared the options and waited for Find (2026-12-23,
  C20261223e U4-16)
- Backups: a sheet floating by their button with nothing dimmed and no OK,
  rows 48 high, the why behind a ⓘ naming the outline only where one is
  drawn, on both (2026-12-23, C20261223e A12-A14, B7, B30)
- Save as a set with nothing watched: its reason reaches a screen reader as a
  description, as Find's does, and the button keeps its name (B-05)
- The folded ends' leave time: "Tomorrow 08:00" by a clock, in the muted
  grey, on both. "Leave:" repeated the panel's own label, and amber is the
  timetable's and warnings' colour (2026-12-23, C20261223e A8, B24)
- A ride's note, Next trip or Timetable: the app's pill on both, a fill at
  15% and an outline at 50% in the note's colour, as the hurry pill is. A
  ride's minutes are "7 min" beside its badge on both (A54, B38)
- Find once options stand: the quiet act on both, the raised fill with white
  text and a search glyph. The web's grey text read as disabled, and the
  app's secondary colour differed from it (A65)
- A phone's list of options, three or more or one open, has an Edit button
  under it too, within a thumb's reach: the head's Edit was out of it (B16)
- The last walk names the end, "Stop 4", not "To the destination" (A66). In
  the app a time pill on a pinned stop stands above the stop's ring (A60)
- Journey options: one trigger, a quiet button of its own over Find, on
  both. It names the order, the types ridden by their icons, and a pace off
  the usual and "No timetable" as short tags in words; beside Find the order
  was cut ("Більше запасн…") and a dot said only that something changed
  (A53, B23, B5). In the sheet a choice chosen is filled and checked (A52);
  "Walk" heads the pace as "Ride" heads what is ridden (B19); back to the
  usual pace is one undo button at the pace's row end (A51); "5.5 km/h"
  stays on one line (B27); only the timetable's switch and label turn it
  (B29); its "Use the timetable" after nothing to ride is a button (B40),
  and its note stays on a search again with the timetable on (B41)
- Retest round (2026-12-23, C20261223e retest), the web phone layout the
  reference unless named:
  - Mine > Sets marks the set Lines names as Lines does: "Active", or an
    edit mark and "edited" once the lines watched differ from it (R6-2)
  - The set menu opens upward from its pill, clear of it and the tab bar, on
    both; its Update, greyed with nothing watched, says why under its name
    (A62, U5-8, R6-8). A set saved says so in a toast without Undo, on both
    (U6-10, U7-12)
  - The watch-all box is named by what a tap does now, "Watch every line" or
    "Watch none": the app's form, as a ticked box called "Watch every line"
    read as not yet done (B38)
  - A walk alone found with the timetable on says "No ride at this time"
    above it; no first departure is named, as the plan does not give one
    (B41, R6-11)
  - The leave time shows its format, "07:30", while typed in and empty. A
    mistyped time is said in a bubble right under its field, which moves
    nothing, and four digits read as a clock, "25:99" (R6-14, A47)
  - The foot's Edit stands under the list of options, not at its end, so an
    open option never scrolls it out of sight (B16, R6-10)
  - The app's backups sheet ends above the tab bar (R6-12). Its Ride chips
    draw the check before the type's icon (R6-3), and the timetable's label
    takes its row's free width (R6-4). A hint under another's bubble opens
    in one tap (A37)
- Search round 2 (2026-12-24, the Cg critique A-1 to A-18 and the
  first-user pass U8), the web phone layout the reference unless named:
  - Back closes the topmost sheet or card on the web as in the app: the
    search, a stop's, a vehicle's or a place's card, an option open, and the
    "Name this place" form each hold one history entry while open
    (`useBackCloses`); closed by their own control, they drop it. Escape
    closes a card on a wider page (A-1, A-16)
  - Where I am on the map with the location refused says why in the same
    toast a journey's Where I am uses (A-2)
  - Saving a place: the empty Saved list and Mine > Places name only the
    ways that exist, holding a point on the map and Save this place in From
    or To. A stop card offers no save: a stop is pinned, a place is saved,
    and a star beside the pin read as the same act (docs: pinned stops and
    saved places stay apart). Saving from the map held says so in the toast
    with Undo every other save gives (U8-1, A-17, U8-2)
  - The phone search's field stands on an opaque strip from its panel to the
    foot, so the tab bar and the panel under the veil do not show through
    it (A-3)
  - An end's search has the Stops near me toggle, as the map's has; the app
    also lists the three nearest once located, as its map search does. The
    stops near listed keep the text typed and the field's keyboard (A-4,
    A-9). Nothing matched in an end offers Choose on the map, and on a wider
    page Stops near me (A-8)
  - Both ends one place: Find waits and says "From and To are the same
    place" where "Set both ends first" stands (A-5)
  - A filled end opened for a change shows what it holds as the field's
    hint (A-6)
  - "Name this place": one form on both, its title, then the field and a
    filled Save on one row, the name picked or the stop's at that point
    proposed and selected; on a phone at the foot over the keyboard, on a
    wider page under the field, in the map's hold menu inside it, nothing
    dimmed and no Cancel (Back, Escape or a tap elsewhere closes it). The
    app's stock dialog and the web's centred modal are gone (A-7)
  - Settings: the language chosen is checked, the app's form, as a fill
    marks what acts (A-10). Hurrying reads "Hurry at 5.5 km/h", "Поспіх",
    its pace on its row before the switch, dimmed while off at the pace
    turning it on sets, so turning it on moves nothing: "Hurrying speed"
    named a quantity over a bare switch, its stepper an unlabelled row
    under it (A-14). The app's settings rows have no leading icons, as the
    web's have none (A-18)
  - An end's search lists Where I am, Choose on the map, Save this place,
    top down, with the web's icons, a crosshair and a map (A-12). A stop's
    row is one line that wraps on both, name, a twin's code, distance and
    badges, with no leading icon in the app (A-13). The app's answers stop
    below the status bar, their top edge fading where more stand above
    (A-15)
  - A setting's row turns only by its switch and its label's text; the
    empty space between them takes no tap, in the app's settings and layers
    as on the web (`SwitchRow`, `Toggle`), and the web's row lights only
    its text on hover (B-1)
  - Each end's field is read with its end, "From: Stop or place", and the
    phone's search for an end leads its field with the end's icon and word,
    as the end's row does, since the sheet covers that row (B-4, B-5)
  - The answers of a wider page's search are a listbox its field controls,
    the row under the arrow keys its active option (B-6)
  - The search's hint names Stops near me by its words; on the web it has
    the app's near-me arrow, apart from the Where I am crosshair (B-8)
  - The app's failed place search row stands at the top of its panel, out
    of the scrolled answers (B-10). A banner closes with the icon set's
    cross on a full target (B-9). The web phone's map attribution stands
    top left, clear of the search and the tab bar (B-15)

## The phone app

`mobile/` is the same client again, in Flutter, for Android and iOS. It adds no
endpoint and no model - the browser and the phone see the same city, the same
route sets and the same predictions, and the same journey planner behind the
third choice in the tab pill. Both also carry the same three views added since:
a list of saved places in the Mine tab where a place can be renamed, though not
to another place's name, or dropped, a search that finds
addresses and shops as well as stop names, with matching saved places above
both, and lists the stops within 2 km of where you are (Stops near me in the search
bar, the app's search before anything is typed), traffic drawn over the streets
the model can see, following a journey as you travel it, and the banner that
warns when the vehicles go quiet.

The city writes most stops' codes into their names as well, "ТРЦ Кінг Кросс
(320)", and some stops' codes only there. Both stop cards take the code out of
the title and show it once, as a secondary tag after the name:
the feed's zero padding ("0320") dropped, and the name's code taken over the
feed's where the two disagree. Everywhere else a name keeps its code, which is
what tells two stops of one name apart.

A place picked from the search or the Mine tab gets a card of its own and a
dot on the map, both gone once the card is closed or a stop or vehicle is picked
instead. The card names the place over its address, or says it is saved, keeps
it by its star, and plans the way there: the place becomes the destination under
its name, the start stays whatever it was or becomes where you are, and the
search runs as soon as both ends are set.

A time on a stop card, or under a pinned stop in the app, turns amber when the
server doubts it (`doubt`, docs/service.md), and one line under the times names
the route and why: stood still for over 5 min, or stopped reporting. "Mark
low-floor vehicles" in the layers panel, off by default and kept on the device,
puts a ♿ on the map marker and after the time of each vehicle the feed calls
low floor. Nothing is marked "not low floor", since the feed says it of almost
no bus. A vehicle's card shows its fleet number (a bus's plate) under the title,
the ♿ when asked for, and, from 30 s after its last report (the age at which
the map fades it), an amber "Last seen N ago". Its follow button keeps the
vehicle in the middle of the map until the map is panned, the card is closed or
another vehicle is picked.

The search offers the last three picks (`SEARCHED_SHOWN`, `searched.ts` on
the web and `searched.dart` in the app) under "Recent" before anything is
typed, and its Recent toggle all of the last 20 (`SEARCHED_KEPT`), kept on the
device only. The journey's order menu also lists Buses, Trams and
Trolleybuses, ticked by default. Unticking one asks the planner again with
`avoid=` (docs/service.md) and is kept on the device. The last type ticked
cannot be unticked, and a dot on the menu's button says while a type is out.

```sh
cd mobile && flutter pub get
flutter test     # the wire decoder, against bytes commuterlviv/live/wire.py made
flutter run --dart-define=COMMUTERLVIV_BASE=http://10.0.2.2:8099
flutter build apk --release
```

Without that `--dart-define` the app talks to `https://commuterlviv.r1a.nl`, which is
where it is published: an F-Droid build passes no defines, so the default has to
be the real server. The sign-in screen takes any other address and remembers it.

The shape of the code is the shape of the web app's, for the same reason. Every
vehicle and every stop is one `CustomPaint` repainted from a `Ticker`, not four
hundred widgets, and the ticker runs only while a vehicle eases (`Live.moves`
starts it, `Live.easingUntil` stops it); positions are eased between the five-second frames; and the
route badge for each route is laid out once into a `ui.Paragraph` and drawn
thereafter, which is what the offscreen badge canvases do in the browser. The
two maps count zoom differently - flutter_map's tiles are 256 px, MapLibre's
512 - so where the app starts drawing stops and place names, and how close it
comes in on a place, are the web's levels plus one (`webZoomOffset`): both do it
at the same ground scale.

It is built to be publishable on F-Droid, which is why it is Flutter and not
Expo: F-Droid builds from source and takes no proprietary SDK, so there is no
Play Services, no Firebase and no keyed map SDK anywhere in the tree. The
basemap is the same VersaTiles OpenStreetMap tiles, rendered on the device.
Its renderer (`vector_tile_renderer`) cannot read the styles' filters of the
form `["in", x, ["literal", [...]]]` and would leave out every layer that uses
one - all land use, parks and forests and most roads - so the app reads the
style through `basemap_style.dart`, which writes them as the equivalent `match`.
In private mode the basemap comes from a pack the phone downloads once -
about 16 MB, every tile the styles draw, the eight style JSONs and the sprite
set in one `GET /api/tiles/pack` (`mobile/lib/src/map_pack.dart`,
docs/service.md) - and is drawn with no tile, style or sprite request after;
the pack lives under the application support directory, so clearing the cache
empties the rendered pictures but leaves the pack. The one cost of that rule is paid by the locate-me button, which is a
hand-written channel - AOSP's `LocationManager` on Android, `CoreLocation` on
iOS - rather than the usual package, which brings Play Services with it; see
`mobile/README.md`. The app asks for the internet permission, and
for location on the first press of that button or of Follow. Following sends
no fix; planning from where you are, rebuilding a followed way and route
updates send it to the planner. In private mode the account sheet offers
GPS-only on Android: the location then starts from the GPS provider alone,
with a slower first fix and worse fixes indoors - and switching it off does
not promise the network provider never runs, only that both are asked as
usual. iOS has no provider choice, so it offers no switch and cannot promise
it either. Reporting is off in private mode: the searches a report would send
never leave the device.

The service needs one line for it: `app://commuterlviv` in `COMMUTERLVIV_ORIGINS`. The
app is not a web page and has no web origin, and that scheme is one no browser
will ever mint, so listing it cannot widen what a web page may do.
