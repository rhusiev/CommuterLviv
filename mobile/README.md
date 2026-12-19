# The phone app

A second client for `commuterlviv serve`. It adds no endpoint and no model: the
browser and the phone see the same city, the same route sets and the same
predictions. What it does not share is the browser, so a little of the browser
is written out by hand here.

## Running it

These need the Flutter SDK's `bin` on `PATH`, and the Android SDK for a build.

```sh
cd mobile
flutter pub get
flutter test                       # the wire decoder against bytes Python made
flutter analyze
flutter run --dart-define=COMMUTERLVIV_BASE=http://10.0.2.2:8099
```

Without that `--dart-define` the app talks to `https://commuterlviv.r1a.nl`, which is
where it is published; an F-Droid build passes nothing, so the default has to be
the real server. `10.0.2.2` is the host machine as the Android emulator sees it.
On a real phone use the machine's address on the network - and note that plain
`http` works only in a debug build:
`android/app/src/debug/AndroidManifest.xml` allows cleartext and the release
manifest does not. Either way the address is editable in the app - from the
sign-in screen, and from the menu once signed in - and remembered. Changing it
drops the session, the cookies and the cached catalogue, because all three
belonged to the old server, and the app returns to the sign-in screen.

There is no emulator in the SDK by default. One, on the same XDG paths:

```sh
sdkmanager --install emulator "system-images;android-35;default;x86_64"
avdmanager create avd -n commuterlviv -k "system-images;android-35;default;x86_64" -d pixel_6
emulator -avd commuterlviv -no-snapshot -no-audio -no-boot-anim -gpu swangle_indirect
```

`swangle_indirect` and not the default `swiftshader_indirect`: on Fedora 44 the
bundled SwiftShader's JIT segfaults the emulator seconds after boot, every time,
with the crash inside `emulator/lib64/gles_swiftshader/libGLESv2.so`. SwANGLE
boots, but then the host's `gfxstream` GLES2 decoder takes a SIGILL the moment
Flutter draws its first frame, so start the app asking for software rendering:

```sh
adb shell am start -n nl.r1a.commuterlviv/.MainActivity \
  --ez enable-software-rendering true --ez enable-impeller false
```

`flutter run` cannot pass those, so on an emulator install the APK and start it
this way. A real phone needs none of this.

A release build:

```sh
flutter build apk --release
```

It comes out unsigned unless `android/key.properties` exists, which is what
F-Droid needs - it builds from source and signs with its own key. **An unsigned
APK installs nowhere**: Android refuses it and the phone says only "App not
installed". A debug build carries the debug key and installs, which is why the
difference is easy to miss until a release build is handed to a phone.

So a machine that hands out release builds keeps a key of its own. Ours lives
in `android/commuterlviv-release.jks` with its password in
`android/key.properties`; both are gitignored, neither is recoverable, and an
update signed by a different key will not install over one signed by this one -
back them up or expect to uninstall before every update.

```sh
keytool -genkeypair -v -keystore mobile/android/commuterlviv-release.jks \
  -storetype PKCS12 -keyalg RSA -keysize 4096 -validity 10000 \
  -alias commuterlviv -dname "CN=CommuterLviv, O=CommuterLviv, C=UA"
# then android/key.properties: storeFile, storePassword, keyAlias, keyPassword
$ANDROID_HOME/build-tools/*/apksigner verify --print-certs -v <apk>
```

`release-apk.sh` runs that last line for you and refuses to publish a build
that is not signed. Signing is v2-only, because `minSdk` is past 24 - there is
no `META-INF/*.RSA` in the APK and its absence is not a problem.

`../deploy/release-apk.sh` builds the same three per-ABI APKs into
`release/<version>/` and prints where they are. The F-Droid recipe's
`binary:` URLs point at those same files on the GitHub release page, so
F-Droid downloads them back, rebuilds each one from source, and refuses
to publish unless the bytes match.

The version lives in `pubspec.yaml` and is the whole project's: the service and
the web app carry the same number, `check.sh` fails if they disagree, and
`/api/health` reports what is deployed. It is alpha, so it stays under 1.0, and
`versionCode` goes up by one with it because F-Droid orders releases by that
and nothing else.

## Getting it into F-Droid

F-Droid does not take an APK. It takes a recipe, clones the source itself,
builds it on its own machines and signs the result with its own key, so the
whole submission is one YAML file plus a public repository to point it at.

Ours is `fdroid/nl.r1a.commuterlviv.yml`, kept here so the recipe and the app
it builds change together. It passes `fdroid lint`, it points at
`github.com/rhusiev/CommuterLviv`, and the tag it builds exists. Nothing is
blocking the submission.

One thing has to keep happening: **every release needs an annotated tag**
`v<version>`, because `UpdateCheckMode: Tags` finds new releases by looking
for one and `commit:` names it. Cutting 0.5.1 means

```sh
git tag -a v0.5.1 -m "CommuterLviv 0.5.1"
git push origin v0.5.1
```

and bumping `versionName`, the three `versionCode`s (one per ABI), `commit`,
`CurrentVersion` and `CurrentVersionCode` in the recipe - `check.sh` fails if
any of them drifts from `pubspec.yaml`. `AutoUpdateMode: Version` means F-Droid
then does the rest by itself and no second merge request is needed.

The submission itself:

```sh
# fork https://gitlab.com/fdroid/fdroiddata, then
cp mobile/fdroid/nl.r1a.commuterlviv.yml <fdroiddata>/metadata/
cd <fdroiddata> && fdroid readmeta && fdroid lint nl.r1a.commuterlviv
fdroid build -v -l nl.r1a.commuterlviv   # optional, needs their buildserver
```

and a merge request against `fdroiddata`. The reviewer builds it, compares the
result against nothing (there is no upstream APK to reproduce), and merges.

The build is already shaped for it, and each piece is there for a reason worth
not undoing:

* `android/app/build.gradle.kts` creates a signing config only if `key.properties` exists, so their keyless build makes the unsigned APK they then sign. It also sets `dependenciesInfo.includeInApk = false`, which strips the Google-signed blob Gradle otherwise embeds and F-Droid rejects.
* `srclibs: [flutter@3.47.2]` is F-Droid's own pinned Flutter checkout, exposed to the recipe as `$$flutter$$`. It replaced a `sudo:` block that downloaded the SDK tarball and checked a hash by hand - one fewer thing to keep in step with the version above it.
* `subdir: mobile` is the Flutter project, not the Gradle module inside it: it is where the `build:` commands run and what `output:` is relative to, and `flutter build` has to run from the Flutter project.
* The recipe has three `Builds:` blocks, not one, and `--split-per-abi` builds each: arm, arm64 and x86_64 on their own, so a phone downloads roughly a third. Flutter's Gradle plugin codes an APK as `<abi> * 1000 + <pubspec code>` (`ABI_VERSION` in `FlutterPluginConstants.kt`), so the three blocks carry 1023, 2023 and 4023 for build 23; F-Droid rejects any APK whose code differs from the block it sits in, and `VercodeOperation` rewrites them from the single code `UpdateCheckData` finds in `pubspec.yaml`. arm64 must outrank arm because a 64-bit phone can run both and gets the higher one.
* No dependency pulls Play services (see "Where the phone is" below).
* The listing - text, screenshots, changelogs - lives in `fastlane/metadata/android/en-US/` at the root of the repository, not here beside the app, because F-Droid looks for it only at the root of the checkout. `Summary` and `Description` in the recipe repeat the text and are kept in step by hand. The copy in fdroiddata carries no `Summary:`: fdroiddata keeps it in `metadata/nl.r1a.commuterlviv/en-US/summary.txt`, and its `tools check scripts` job fails a recipe that still has one.
* A changelog is `changelogs/<versionCode>.txt` with the APK's own code, not the pubspec's: `4046.txt` and its two siblings `1046.txt` and `2046.txt` for build 46. fdroidserver's `update.py` reads the app's "What's new" from the file named exactly `CurrentVersionCode` (the x86_64 code, the highest) and a build's from the file named its code; a `46.txt` matches nothing. The three repeat one text, at most 500 characters. Like a screenshot it is read at the release tag, so it goes in with the cut. Files named by the pubspec's code (24-35) were never shown and were dropped at v0.21.1.
* A screenshot is read from the commit the build names, so it has to be in the tree the release tag points at, not merely on the branch.
* `prebuild:` and `build:` move the checkout to `/tmp/build/nl.r1a.commuterlviv` and back again, and `.github/workflows/release.yml` moves its own there too, so Flutter's Gradle plugin bakes the same absolute path into `libapp.so` on both sides. A symlink is not enough - the plugin resolves it - and `/tmp` is the one place both an F-Droid build (which drops sudo) and a GitHub runner can write. `PUB_CACHE=/tmp/pubcache` is pinned for the same reason: the pub cache path reaches the pre-strip debug info of `libdartjni.so`. Without all of it the two builds share a lockfile, a toolchain and a signing key and still disagree on the `dart_plugin_registrant.dart` path baked into the .so, and F-Droid's `diff -r` fails on it.
* Each block builds its one ABI with `--target-platform`, and the release workflow runs `flutter build` once per ABI for the same reason. AGP packages the merged manifest of a build's *first* split verbatim and re-serialises it for the rest, which inserts a blank line before a comment and shifts every line number in the packaged `AndroidManifest.xml`. One run emitting all three splits therefore produces one manifest F-Droid can reproduce and two it cannot.

## Cutting a release

Two paths build the same three APKs, both into `mobile/build/app/outputs/flutter-apk/app-<abi>-release.apk`:

* **Tag and push.** `.github/workflows/release.yml` runs on every push to `main`, builds the per-ABI APKs at `/tmp/build/nl.r1a.commuterlviv/mobile`, signs them with the secrets below, tags `v<version>`, and creates a GitHub release named after the tag with the three APKs attached. Once the workflow runs, F-Droid's recipe downloads them back from those same URLs and rebuilds from source to confirm the bytes match.
* **Locally.** `../deploy/release-apk.sh` does the same thing by hand into `release/<version>/`, prints the file paths, and asks for a tag and a manual release. Use it when you want to inspect a build before publishing, or when the GHA runner is unreachable.

Either way the F-Droid recipe names the same tag (`commit: v<version>`) and the same three URLs (`binary: .../commuterlviv-<version>-<abi>.apk`), and verifies them.

The four secrets the workflow reads are at
`https://github.com/rhusiev/CommuterLviv/settings/secrets/actions`:

* `ANDROID_KEYSTORE_B64` - `base64 mobile/android/commuterlviv-release.jks | tr -d '\n'`. The .jks itself is gitignored, and a base64 string is the simplest way to put binary in a secret field
* `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` - the three remaining fields of `key.properties`. The workflow writes `key.properties` from them before the build

The workflow fails the step that checks signatures (`Verify signatures`, in `.github/actions/apks`) if the APK is not signed by `22e0d82c02f7a01805f121b40648bb4f6a2954b847e97089d3f73142ade31c32`, the same SHA-256 `AllowedAPKSigningKeys:` pins in the recipe, so a wrong keystore is caught before the release ships.

## What the server needs

One line of deployment configuration, because the app is not a web page and has
no web origin:

```
COMMUTERLVIV_ORIGINS=https://commuterlviv.r1a.nl,app://commuterlviv
```

`app://commuterlviv` is a scheme no browser will ever mint, so listing it cannot
widen what a web page is allowed to do. Without it the websocket handshake is
refused and the map stays empty while everything else works.

## How it is put together

| file                         | what it is                                                              |
|------------------------------|-------------------------------------------------------------------------|
| `lib/src/wire.dart`          | the 10-byte frame decoder, a port of `commuterlviv/live/wire.py`        |
| `lib/src/snapshot.dart`      | the anonymous live snapshot decoder, a port of `commuterlviv/live/snapshot.py` |
| `lib/src/api.dart`           | cookies, the CSRF token and the `Origin` header - the browser part      |
| `lib/src/live.dart`          | the socket, the vehicles, and where each one is right now               |
| `lib/src/vehicle_layer.dart` | one `CustomPaint` for the whole city                                    |
| `lib/src/home.dart`          | the state the tabs share, and nothing that draws                        |
| `lib/src/map_tab.dart`       | the basemap, the vehicles and the attribution                           |
| `lib/src/lines_tab.dart`     | what the map watches, every route to tick, and one line's stops       |
| `lib/src/lines.dart`         | a line's ways and stop rows, the routes near you, the lines opened      |
| `lib/src/mine_tab.dart`      | pinned stops with what is due, places, sets, and the account row        |
| `lib/src/stop_card.dart`     | one stop, from the bottom of the map                                    |
| `lib/src/place_card.dart`    | a place picked by name, and the way there                               |
| `lib/src/hold_sheet.dart`    | what a long press on the map offers for that point                      |
| `lib/src/stop_search.dart`   | stops by name and near you, and places from the service                 |
| `lib/src/point_label.dart`   | a point nothing names, called by the stop within 300 m of it            |
| `lib/src/traffic.dart`       | how fast the streets are running, while that is on                      |
| `lib/src/sheets.dart`        | the basemap and account sheets, and the dialogs they share              |
| `lib/src/due.dart`           | a route chip with its countdown, drawn in two places                    |
| `lib/src/route_chip.dart`    | a route: its body opens the line, its eye watches it                    |
| `lib/src/server_dialog.dart` | which server to talk to, asked from two places                          |
| `lib/src/map_theme.dart`     | the eight basemap styles and the colours drawn over them                |
| `lib/src/map_controls.dart`  | zoom, and the compass that shows up off north                           |
| `lib/src/eta.dart`           | an arrival's absolute time, said as a countdown                         |
| `lib/src/journey_panel.dart` | two points, and the ways between them                                   |
| `lib/src/planner.dart`       | the search seam: a server backend now, the offline bundle's later       |
| `lib/src/plan/`              | the scheduled planner port: timetable, hops, profile scan, ranking, wire |
| `lib/src/journey_option.dart` | one of those ways, folded to one tap target or opened into its legs    |
| `lib/src/walk_speed.dart`    | how fast you walk, per search and as the usual                          |
| `lib/src/map_tiles.dart`     | where the basemap is kept between runs                                  |
| `lib/src/theme.dart`         | every colour and radius the app uses, once                              |
| `lib/src/strings.dart`       | Ukrainian and English, and the switch between them                      |

Ten things are worth knowing before changing any of it.

**A password manager cannot see a Flutter form.** The whole app is one native
view, so Bitwarden and the rest are offered nothing to fill unless the fields
announce themselves: the sign-in form is an `AutofillGroup` and its two fields
carry `AutofillHints.username` and `AutofillHints.password`, or `newPassword`
while joining. `_submit` then calls `TextInput.finishAutofillContext()` - the
form is never dismissed the way a native one is, so without that call the
manager is never asked whether to save.

**Nothing on the map is a widget.** Four hundred vehicles are four hundred
circles in one painter, repainted from a `Ticker` at the display's rate while
a vehicle eases to its last report, and not between: a repaint there would
change nothing and re-blur whatever floats over the map. The
socket delivers a position every five seconds and `sample()` eases between the
last two, so movement is smooth without the network being fast. Widgets listen
to `Live` only for what changes rarely: the connection, the arrival times, and
whether any vehicle went away.

**Route badges are laid out once.** A `ui.Paragraph` per route, cached in a map.
Laying out text is far dearer than drawing text already laid out, and doing it
per vehicle per frame is the one thing that would not fit in a frame.

**Everything held is numbered against one catalog.** Routes and stops travel as
catalog indexes, and the service moves to a new catalog when the feed changes,
mostly at night. It then closes every socket with 1012, and the `hello` that
opens the next one carries the new catalog's ETag. `Live` compares it with the
one the app holds (`Api.catalogTag`) and calls `onRenewed`. `_renew` in
`home.dart` fetches the catalog, maps the selected routes, the pins and the open
route over by feed id, drops the drawn journey and the route lines, closes any
open sheet and shows a snackbar. The badge cache and the street lines are kept
per catalog for the same reason.

**The basemap style carries an id that the app puts there.** `vector_map_tiles`
renders each tile to a PNG and caches it on disk under `'${theme.id}-v${theme .version}'`, and every VersaTiles style parses to a theme whose id is `default`.
So `_loadStyle` rebuilds the `Style` with `theme: read.theme.copyWith(id: theme.id)`. Without that, picking a second style changes the overlay colours and
nothing else: the map keeps showing the first style's pictures, read back from
disk, across restarts.

**A basemap that will not load is thrown as a string.** On an HTTP error
`StyleReader` throws its message as a bare `String`, not an `Exception`, so
`_loadStyle` catches both. Either way the map goes on without a basemap -
stops, lines and vehicles are still drawn over a blank ground - and a snackbar
with a close button says the basemap would not load, and stays until closed.
Picking a basemap in the layers sheet tries again.

**An arrow is a claim.** The wire's flag bit 1 says the tracker is confident the
vehicle is moving, and the wedge is drawn only then. This is the same
conservatism the web UI applies, decided once on the server so both clients say
the same thing.

**A pinch always carries a twist, and the map must ignore it.** `flutter_map`'s
`rotationThreshold` does nothing on its own: with
`enableMultiFingerGestureRace` off, which is the package's default, every
multi-finger gesture runs at once and every threshold is skipped, so two
fingers spreading a degree or two apart turn the map from the first degree.
`mapInteraction` in `lib/src/map_controls.dart` turns the race on, which makes
one gesture win the whole touch: 12° of twist or 0.35 zoom levels of spread,
zoom tested first. Rotation's win set is widened to `MultiFingerGesture.all`,
because the default lets a won rotation lock zooming out until the fingers
lift. `test/map_gestures_test.dart` drives two pointers through both cases.

**The basemap lives in the application cache.** `vector_map_tiles` keeps its
rendered tiles under the temporary directory by default;
`lib/src/map_tiles.dart` points `cacheFolder` at a `tiles` folder under the
application cache instead, 200 MB kept for 90 days, with 32 MB of tile bytes
and 50 parsed tiles in memory. Android may empty the cache at will, especially
when it is short of room, so a rider with no connection can lose the basemap
until one returns; the private map pack (S3) is the offline guarantee, not
this cache. The account and the offline bundle live outside the cache, so
Android's "Clear cache" empties the map and leaves them; "Clear data" wipes
both and logs the rider out. `flutter analyze` calls that
assignment an error and is wrong: it resolves the package's conditional export
to the web stub, where `Directory` is a `String`, while the compiler picks the
`dart:io` one. Hence the `ignore` comment at the call in `home.dart`.

**The language switches without a restart.** `txt` is a top-level value, not an
inherited widget, so a widget says whatever `txt` said when it was last built.
`useLang` points it at the other `Strings` and bumps `langChanged`, a
`ValueNotifier` that `main.dart` wraps the whole `MaterialApp` in, so one
rebuild from the root is the entire mechanism and no widget below has to know
the language can change. Nothing may cache a string in a field or in
`initState`, or that copy will be the old language. The same rebuild hands
`MaterialApp` the language as its `locale`, so Flutter's own words from
`flutter_localizations` - the date and time pickers, Back, the screen reader's
labels - and the pickers' week, from Monday in Ukrainian, follow the app's
language rather than the phone's. flutter_map's ⓘ names itself in English
whatever the locale, so `map_tab.dart` passes the same button with its own
tooltip.

**The attribution is a badge, not a strip.** OpenStreetMap's data is ODbL and
its attribution guidelines want a credit that is reasonably visible - but they
allow a small screen to put that credit one tap inside an icon, as long as the
icon is always on the map, and they ask for a link to
openstreetmap.org/copyright wherever the medium has links. So `map_tab.dart`
uses `RichAttributionWidget`: a permanent ⓘ, opening OpenStreetMap and
VersaTiles as links, which is why `url_launcher` is a dependency. `flutter_map`
itself is dropped from the map - `showFlutterMapAttribution: false` - because
BSD-3 wants its notice in the distribution, not on the screen, and it is still
in the app's licence page.

**Every icon comes out of one SVG.** `tool/icons.sh` rasterises
`web/public/icon.svg` into the Android mipmaps, the adaptive-icon foreground,
the splash bitmap and all sixteen files `ios/.../AppIcon.appiconset` asks for -
and the web app's own PNGs, so the three clients cannot drift. Three framings,
because three things crop differently: the legacy icon is the whole mark with
its rounded plate; the adaptive foreground is the mark alone, scaled so its 368
units of height land on the 66 of the 108-unit canvas every launcher mask
keeps; the iOS files are square, and flattened to RGB because App Store
validation rejects an alpha channel even when it is fully opaque. The results
are committed: a build from source must not need a rasteriser.

## Planning a journey

The Journey tab opens `journey_panel.dart` over the map.
Tapping either end opens the same search as the top bar (`stop_search.dart`):
typing finds stops, addresses and shops, and before anything is typed it offers
where I am, choosing on the map, and the saved places. The locate button beside
each field is where I am in one tap, and the field then says where I was and
when ("Where I was at 08:31") rather than giving the coordinates. A point nothing names, in its field and at the top of
the long-press sheet, is called by the stop nearest it within 300 m ("Near
Rynok"), and only past that by its coordinates, as on the web; Mine says where
a saved place is the same way, under its name. While an end is being picked on the map
the panel folds to a strip saying so, and a tap is that point and not the
nearest stop, because a door rarely is one. The arrow in the panel's corner
folds it to a strip too, showing the picked option's length and routes, so the
option can be read on the map; tapping the strip opens the panel again. Open, the panel lies over the map's buttons, so the screen reader skips them until it folds - as it does under an open line's list of stops. Opening an option frames the map on it - its walks, its rides and the stops they meet - above the open panel, measured once the option has unfolded in it. An opened line is framed the same way, above its list of stops. A drawn option carries one pill of times per stop, centred on the stop; on a saved place the pill stands above it, clear of the place's name (`journey_layer.dart`). The
planner is left through the bottom tabs or with back, which from any tab but the
map returns to the map rather than leaving the app. On the map, back first
folds the follow card's list of steps or closes the map's credits, if open. On the sign-in screen, back from taking up an invite returns to signing in. Two chips beside the two
fields say when to leave: the day, `Today` until another is picked in the next
30 days, and the time, `Now` until one is picked. They are passed as
`at=<unix seconds>`. A time already past on today is meant for tomorrow. Below
them a stepper sets how fast this search walks on the level, 0.5 to 8 km/h in
halves, passed as `speed=`. It starts from the usual speed, kept on the device
under `commuterlviv.walk` and set from `Walking and hurrying` in the account sheet;
stepping it in the panel changes that search only. The server already slows
walks uphill and speeds them down gentle slopes.

`GET /api/plan` answers with options ranked by arrival. A ride on a tracked
vehicle says nothing more; one resting on the timetable says so, and one on a
line nothing has been seen running on says that in the error colour. An option
not yet drawn is one tap target (`journey_option.dart`): a tap anywhere on it
draws it and opens it, and nothing on it opens anything else. Folded, it says
the hurry pill, its weakest ride's note and its backup count in words, and
its strip tells the minutes waited for a ride from the minutes ridden; its
summary row folds it again and never turns into anything else. Opened, every
control is drawn as one and as tall as `kMinInteractiveDimension`: a stop's row
has a chevron and opens its card, a route's badge sits in a ring with a map and
opens its line, and a note and the hurry pill say why under them, with nothing
to tap for it. The browser does the same. "N backups ›" opens a dialog
that, under each ride's stop, puts the planned way first and then the ride's
backups - the other ways to the door from that stop, each with its routes,
where it changes and when it gets there, at most half an hour after the option
does - and tapping one draws it on the map, folding the panel out of its way,
a backup that is not already an option fetched and added to the list as one
(`/api/backup`). Four show at
first, picked by the sort preset and then by each other one (`Prefer.shortlist`), with the
rest behind a button; a route the option itself rides further along is
outlined, and a way that is also one of the listed options says `Option N`, N
being where it sits in the list as sorted now. Past the model's 45-minute
horizon every ride is the schedule's guess, and it says so rather than looking
equally certain. A walk between two rides is its own row with its own duration,
because that is how it arrives. A server without the planner caches answers
503; the panel shows the message.

The panel asks a `Planner`, not `Api` (`lib/src/planner.dart`). `ServerPlanner`
is the backend above; `lib/src/plan/` is the scheduled one built from the
offline bundle, read in the same shape `commuterlviv/plan/` reads. Its parity
contract is `tests/plan_cases.json`, written by
`tests/plan_cases_test.py`: the same searches on the made-up city, answered
exactly as the server's planner answers them on the bundle's own rounded data,
with `pts` left out. The bundle rounds footpath coordinates and seconds, so a
walk can cross a whole second against the full-precision originals; the
fixture plans from the bundle, which is all a client ever has. `python -m
commuterlviv plan --parity OUT --count 200` writes the same file from the real
city, and a client test reads it through `CLV_PLAN_CASES`. Scheduled only:
aboard and live planning stay on the server, and a local answer carries no
report id, so the panel hides "Report it". The bundle's `planner.v` names the
semantics it carries; the port refuses one it does not know and checks the
constants before it plans. Home builds the local planner when
`SearchMode.private` is chosen and the store holds a v2 bundle; the visible
switch, the map pack and the guest home are S3.

## What is saved

The Mine tab (`mine_tab.dart`) lists the pinned stops with what is due at each,
the named places and the route sets, each row tapping through to the map (a set
becomes the watched selection), a place or a set held to rename or remove, and
a stop or a place dragged by its handle to reorder. A pinned stop's handle sits
beside its name, so its due chips run the full width under it and a phone fits
two or more a row. Its last row opens the
account sheet, which no longer sits in the top bar. Both lists are written whole -
`POST /api/places` and `POST /api/pins` take the entire list - so a rename is a
delete and a save in one request, which is what keeps it atomic when the name is
the identity server-side. It is also why a place cannot be renamed to another
place's name, compared trimmed as the server keys them: the server keeps one
place per name, so the other would be dropped. The rename is refused with a
message and nothing is sent. Saving a point under the name of a place elsewhere,
from anywhere, asks first in a dialog and replaces that place only on "Replace",
as the web does; saving a place again where it stands asks nothing. Search saves too: `GET /api/search?q=` merges
addresses and shops under their own heading below the stops, a quarter of a
second after the typing stops, and every row there - stops included - has a star
that names the point and keeps it. A place picked from either opens
`place_card.dart` instead of only moving the map. A long press on the map opens
`hold_sheet.dart` for that point: the name to save it under is typed into the
sheet itself, and the sheet also plans the way there or from there, or opens the
search listing the stops within 2 km of it.

## Private mode and guests

The account sheet holds a "Private mode" switch. On, the phone plans on the
device from the downloaded city: no location or destination leaves it, the
map comes from a downloaded pack, and nothing syncs. Flipping it restarts the
home screen, so the socket, the planner and the saved data all start in the
new mode. In private mode the map draws from the pack the phone downloaded
once - about 16 MB, from the map note or the account sheet, with no tile,
style or sprite asked for after. The socket stays shut: `GET /api/live` is
polled every 60 s, at once and on resume, so the map, the stop cards and the
follow card get live vehicles and arrivals with no per-rider request. A 304
keeps the snapshot held, a failure keeps it too, and "Live as of hh:mm" under
the private chip says how live it is. Neither the poll nor anything else
carries user input, and nothing is held for a report. The pack lives as `map/pack.bin` under the
application support directory with its ETag beside it, read off disk on
demand: clearing the cache empties the rendered pictures and leaves the pack,
and only clearing the data drops it with the offline city. A download that
stops arriving for 30 s fails and keeps the held pack; the next tap starts
again. The route-update
switch is hidden and never runs, and a search with no city downloaded says so
rather than sending anything.

A server that needs no account lets a rider in as a guest, and an offline
phone with a cached catalogue goes on as one too: `/api/me` is asked once for
a name, never `/api/sets`, and pins or places do not sync. The Mine tab is unchanged, and the
account sheet says "Guest - nothing is synced" with a way to sign in. In
private mode the app does not depend on `/api/me`: it opens from the cache
even signed out, or says the city is not downloaded yet, with a way to sign
in or try again.

Saved data while a guest or in private mode lives on the device as JSON under
`commuterlviv.local.sets` in the preferences - the guest's key; an account adds
its encoded name as a suffix, so two riders on one phone keep separate lists.
The same sets, pins and places with the same names and behaviour, kept by
`Api.localSets` and its `setLocal*` writes, never sent. Signing out drops the
rider's own key, not the guest's. Signed-in private mode reads and writes only
there - never `/api/sets`, `/api/pins` or `/api/places`.

## Traffic, and which way a line runs

`Traffic` in the same menu puts `GET /api/traffic/streets` on the map as a
`PolylineLayer` coloured by `GET /api/traffic`: actual over timetabled travel
time on each stretch, green at 0.85 through red at 1.6, and faint grey where
the ratio is null because too little has been seen there. The stretches never
change, so they are fetched once and kept for the run; the numbers are asked for
again every 60 seconds, and only while the view is open.

Direction along a route line is a track of chevrons pointing the way of travel,
spaced by the arrows `/api/shapes` places every 220 m and thinned with the zoom
so they never crowd. A stretch the route runs both ways draws as two tracks,
offset to either side and each pointing its own way, rather than one glyph the
two directions share.

## Where the phone is

The locate button is a hand-written platform channel, not a package. The obvious
package, `geolocator`, pulls `com.google.android.gms:play-services-location`,
and F-Droid does not take builds with a proprietary SDK in them; so each
platform has its own half, answering the same two channels -
`nl.r1a.commuterlviv/here` for `start` and `stop`, `away` (`{on, channel,
alerts}`, the two notification channel names) and `notice` (`{title, text,
alert}`),
`nl.r1a.commuterlviv/here/fixes` for a `{lat, lon, accuracy, t}` map per fix,
`t` being when the phone took it, in ms since the epoch - so
that `here.dart` has one code path.

`MainActivity.kt` is the Android half, over `android.location.LocationManager`,
which is AOSP. It asks both providers, GPS and network, because which one
answers first differs indoors and out. Both feed one listener, after the last
known fix, so the fixes do not arrive in the order they were taken; the journey
follower goes by `t` and drops any fix no newer than the last. In private mode
the account sheet offers GPS-only: then only GPS is asked, so the first fix is
slower and worse indoors - and switching it off does not promise the network
provider never runs, only that both are asked as usual. `ios/Runner/Here.swift` is the iOS half,
over `CoreLocation`, which is part of the system; it has no provider choice,
so it offers no switch and cannot promise GPS-only either. `AppDelegate.swift` owns it
and hands it the app's trips in and out of the background. Both stop the
updates while the app is off screen - no fix is taken while the map is not on
it - unless a journey is followed with "Follow with the app closed" turned on.
While the app runs, a journey followed with "Keep the journey updated" in the
account sheet on is searched again every 30 s, from the fix or from on board
the vehicle ridden; that is the only time a followed journey sends where it
is.
Then `away` keeps them running: on Android `FollowService.kt` is a foreground
service of type `location` behind an ongoing notification, which `notice`
rewrites and which sounds on the alerts channel when `alert` is set; on iOS
`allowsBackgroundLocationUpdates` is set and `notice` posts a local
notification only when `alert` is set, since iOS has no ongoing one.

`ACCESS_FINE_LOCATION` and `ACCESS_COARSE_LOCATION` are declared, and asked for
on the first press of the button, or of Follow on a journey - never at launch.
`FOREGROUND_SERVICE` and `FOREGROUND_SERVICE_LOCATION` are declared for the
service, and `POST_NOTIFICATIONS` is asked for on Android 13 and up only when
following away is turned on. `ACCESS_BACKGROUND_LOCATION` is not needed and not
declared: a foreground service started while the app is open runs on the
while-in-use grant.
The fix stays on the phone unless the rider plans from it, shows other
journeys for a followed journey or turns on journey updates: those searches
send it. Following itself sends
none. `lib/src/here.dart` holds it, the layer draws it, and the journey
follower reads it. In private mode reporting is off as well: no search leaves
the device, so there is nothing a report could send with it.

**The iOS half is unbuilt.** It is written but has never been through a
compiler: there is no Mac here, and `flutter build ios` needs one. Read it as a
first draft until somebody with Xcode runs it. Everything else here - the
missing channel reading as a refusal - still holds on any third platform.

## Not in this version

**`vector_map_tiles` is on `9.0.0-beta.13`.** Not by choice: it is the version
compatible with `flutter_map 8.3.2`. Worth revisiting when either goes stable.
