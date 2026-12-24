/// The map, the Mine tab, and the only place the shared state changes.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, listEquals, TargetPlatform;
import 'package:flutter/material.dart' hide Theme;
import 'package:flutter/material.dart' as material show Theme;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';

import 'api.dart';
import 'eta.dart' show clockTime;
import 'basemap_style.dart';
import 'follow.dart' show Catch, CatchKind, Progress, Stage, StageKind;
import 'legs.dart'
    show LivePlan, betterPlan, liveJourney, liveRows, samePlan, underWay;
import 'offline.dart' show OfflineStore, ensureOfflineBundle;
import 'plan/local.dart';
import 'planner.dart';
import 'replan.dart';
import 'follow_card.dart';
import 'followed.dart';
import 'haptics.dart';
import 'hold_sheet.dart';
import 'here.dart';
import 'lines.dart';
import 'lines_tab.dart';
import 'leave.dart' show daysAhead;
import 'journey_panel.dart';
import 'live.dart';
import 'map_controls.dart' show mapControlsHeight, nearZoom;
import 'snapshot.dart' show decodeSnapshot;
import 'map_pack.dart';
import 'map_tab.dart';
import 'map_theme.dart';
import 'mine_tab.dart';
import 'models.dart';
import 'password_dialog.dart';
import 'place_card.dart';
import 'quiet_banner.dart';
import 'refresh.dart';
import 'server_dialog.dart';
import 'sheets.dart';
import 'stop_card.dart';
import 'stop_search.dart';
import 'theme.dart';
import 'toast.dart';
import 'tracking.dart';
import 'vehicle_card.dart';
import 'vehicle_layer.dart' show badgeRadius, pickableStops;
import 'strings.dart';

/// How far a tap may land from a stop and still count.
const _hitRadius = 22.0;

/// The least a stop card is given on a short screen: its name, its actions and
/// a row of what is due
const _cardMinHeight = 200.0;

/// The share of the screen the planner or an open line's panel may grow to,
/// the map keeping the rest.
const _panelShare = 0.6;

/// The margin a framed line or option keeps from each edge of the map
const _framePad = 40.0;

/// A dot in the planner's A/B ring: a place, but neither end of a journey
const _placeMark = '•';

/// The tabs, in the bar's order
const _mapTab = 0;
const _linesTab = 1;
const _journeyTab = 2;
const _mineTab = 3;

/// The most stops the server watches for one socket (`MAX_STOPS` in hub.py)
const _maxWatched = 64;

/// How often private mode asks for the live snapshot again; the server
/// serialises one body per epoch, so asking faster buys nothing.
const _liveEvery = Duration(seconds: 60);

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.api,
    required this.username,
    required this.onOut,
    required this.onModeChanged,
    this.onPushSignIn,
  });

  final Api api;

  /// Null for a guest: no `/api/me`, no `/api/sets`, no pins or places sync.
  final String? username;

  /// Whether everything here stays on this device: a guest, or private mode.
  bool get guest => username == null;
  final VoidCallback onOut;

  /// The private-mode switch flipped: remount in the new mode, so the socket,
  /// the planner and the saved data all start in it.
  final VoidCallback onModeChanged;

  /// Opens sign-in as a route over this home, so Back returns to it
  final void Function(BuildContext context)? onPushSignIn;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final MapController _map = MapController();

  /// Whether the map widget is rendered: its controller throws on use before
  /// that, so moves wait for [MapTab]'s ready word instead of crashing
  bool _mapReady = false;
  (LatLng, double)? _pendingMove;
  (List<LatLng> points, double below, bool Function() isWanted)? _pendingFrame;

  /// The planner and the open line, measured to frame the map above them
  final _plannerKey = GlobalKey();
  final _lineKey = GlobalKey();
  Live? _live;
  Catalog? _catalog;
  Sets? _sets;
  bool _passwordChange = false;
  String? _error;

  final Set<int> _routes = {};

  /// The blurred surfaces' shared backdrop, kept so a rebuild does not
  /// make them all rebuild for a new one.
  final _backdrop = BackdropKey();

  /// The poll asked for, while the last one is still on its way.
  bool _polling = false;

  /// The held snapshot body's ETag, for the next poll's `If-None-Match`.
  String? _liveEtag;

  /// The private snapshot poll; null online, where the socket serves.
  Timer? _livePoll;

  /// The route ids last kept on the device, so an unchanged set is not
  /// written again.
  List<String>? _kept;

  /// The line open in the Lines tab. It outlives the tab, so leaving and
  /// coming back keeps it.
  int? _route;

  /// Which of the open line's directions its stops are listed for
  int _way = 0;

  /// Route ids of the lines opened lately, latest first
  late List<String> _recent = widget.api.recentLines;
  late bool _allLines = widget.api.showLines;
  late bool _blur = widget.api.blur;
  late bool _lowFloor = widget.api.lowFloor;

  /// The camera on a vehicle, from its card; a pan lets go.
  late final _vehicleTracking = VehicleTracking(
    _map,
    () => _live,
    ready: () => _mapReady,
  );

  /// The open line down to its title, so the map shows it.
  bool _lineFolded = false;

  /// The follower's last progress, and the journey it is of.
  (Journey, Progress)? _reached;

  /// The follower's current progress on every fix, and the last fix it kept.
  /// `_reached` only moves on a stage change (or a walk fix, which is drawn
  /// each time), so its astray/passed would read stale through a wait or a
  /// ride - the refresh recheck reads these instead.
  Progress? _progressNow;
  LatLng? _acceptedAt;
  Shapes? _shapes;
  List<int> _drawn = const [];

  /// The stops no route on the map calls at, drawn faint from close in.
  List<int> _faint = const [];
  List<int> _pins = const [];

  /// The pins as saved from here on: an open stop card, which this screen
  /// cannot rebuild, follows a pin undone from its toast by it
  final _pinsShown = ValueNotifier<List<int>>(const []);
  int? _stop;

  /// Map, Lines, Journey, Mine
  int _tab = _mapTab;

  /// Only while it is on does anything ask the server how the streets run.
  late bool _traffic = widget.api.showTraffic;
  late bool _followAway = widget.api.followAway;
  late bool _routeRefresh = widget.api.routeRefresh;

  /// Whether the next ride is still caught, as the card last judged it
  Catch _caught = const Catch(CatchKind.ok);

  /// When the search above last changed the route, Unix seconds
  int? _updatedAt;

  /// One search at a time
  bool _refreshing = false;

  /// The search's answers: the server's, or the offline bundle's when the
  /// rider chose private mode and a bundle is held. The screen does not know
  /// which.
  late final Planner _serverFinder = ServerPlanner(widget.api);
  Planner? _localFinder;
  Planner get _finder => _localFinder ?? _serverFinder;

  /// An offline city is held, so times shown without a connection are the
  /// timetable's
  bool _offlineReady = false;

  bool _loadingLocal = false;

  /// Builds the scheduled planner from the held bundle when private mode is
  /// chosen. Parsing is synchronous for now; S3 moves it to a worker. A
  /// bundle that does not load leaves the server planner in place.
  Future<void> _loadLocal(Catalog catalog) async {
    if (widget.api.searchMode != SearchMode.private) return;
    if (_localFinder != null || _loadingLocal) return;
    _loadingLocal = true;
    try {
      final store = OfflineStore(await getApplicationSupportDirectory());
      var bundle = store.load();
      if (bundle == null && store.holds) {
        // The held file is a format this build refuses, or a half write:
        // forget its ETag too, so the next fetch is a 200, not a 304.
        await store.forget();
      }
      if (bundle == null) {
        await ensureOfflineBundle(widget.api);
        bundle = store.load();
        if (bundle == null && store.holds) {
          // A server whose format this build refuses would otherwise download
          // twenty megabytes on every launch; forget it once more and wait for
          // an app that understands it.
          await store.forget();
        }
      }
      if (bundle == null) return;
      final now = DateTime.now();
      final day = DateTime(now.year, now.month, now.day);
      String iso(DateTime d) =>
          '${d.year.toString().padLeft(4, '0')}-'
          '${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';
      // Calendar days, not 24-hour spans: a DST change would skip or repeat
      final yesterday = DateTime(day.year, day.month, day.day - 1);
      final tomorrow = DateTime(day.year, day.month, day.day + 1);
      final planner = LocalPlanner.fromBundle(
        bundle,
        catalog,
        midnight: day.millisecondsSinceEpoch ~/ 1000,
        days: [iso(yesterday), iso(day), iso(tomorrow)],
      );
      if (!mounted || widget.api.searchMode != SearchMode.private) return;
      setState(() => _localFinder = planner);
    } on Object {
      // The server planner stays: a bundle this code cannot read is no reason
      // to refuse a search that can reach the server.
    } finally {
      _loadingLocal = false;
    }
  }

  /// A missed ride was said before the progress was known, so the search waits
  /// for the next fix
  bool _refreshMissed = false;

  /// Forgets what was judged of the journey being left: the card judges the
  /// new one from its first fix, and until then nothing is broken
  void _forgetCaught() {
    _caught = const Catch(CatchKind.ok);
    _refreshMissed = false;
  }

  late final _refresher = RouteRefresh(
    enabled: () => _routeRefresh && widget.api.searchMode != SearchMode.private,
    ask: () => unawaited(_refreshRoute()),
  );

  bool get _planning => _tab == _journeyTab;

  /// The open journey panel lies over the map buttons; folded or picking an
  /// end, it leaves them clear
  bool get _plannerOverButtons => _planning && !_folded && _picking == null;

  /// A panel lies over the map buttons: the open planner, or an open line once
  /// its stops are listed. Folded, either leaves the buttons' column free
  bool get _buttonsCovered =>
      _plannerOverButtons ||
      _tab == _mineTab ||
      _linesBrowsed ||
      (_lineOpen && _ways.isNotEmpty && !_lineFolded);

  /// The routes panel over the map: the Lines tab with no line open
  bool get _linesBrowsed => _tab == _linesTab && !_lineOpen;

  /// One line, over the map, in place of the routes grid
  bool get _lineOpen => _tab == _linesTab && _route != null;

  /// Whether a page hides the map
  bool get _covered => _tab == _mineTab || (_tab == _linesTab && !_lineOpen);

  /// The planner option drawn on the map, only while planning
  Journey? _journey;
  late LatLng? _from = widget.api.plannerFrom;

  /// The journey starts on board this vehicle, in place of `_from`; only
  /// while planning, as the vehicle goes on without the planner
  Aboard? _aboard;
  late LatLng? _to = widget.api.plannerTo;
  End? _picking;
  bool _folded = false;

  /// The journey being followed, from Follow on an option until it is ended,
  /// arrived or replaced. It outlives the planner and a restart, and while it
  /// lasts it is what the map draws
  Followed? _followed;
  Journey? get _following => _followed?.journey;

  /// The planner is to search as soon as both ends are set
  bool _ask = false;

  /// Picked by name, and marked on the map while its card is up
  LatLng? _place;

  /// What ends were called where they were chosen, for the planner to show
  final _named = <LatLng, String>{};

  /// Ends taken from a fix, by the fix's unix seconds: named in the language
  /// shown when they are drawn, not the one they were taken in
  final _hereAt = <LatLng, int>{};

  /// Which end is waiting on a fix that has been asked for but not arrived,
  /// and what that end held when it was asked: a fix landing after the end
  /// was chosen another way must not overwrite it
  (End, LatLng?)? _wantHere;

  late final Here _here = Here(onFirstFix: (at) => _moveMap(at, nearZoom));
  late final _tracking = Tracking(_map, _here, ready: () => _mapReady);

  /// Moves the camera if the map is rendered; before that the latest move
  /// waits for [_onMapReady] instead of throwing on the controller
  void _moveMap(LatLng at, double zoom) {
    if (!_mapReady) {
      _pendingMove = (at, zoom);
      return;
    }
    _map.move(at, zoom);
  }

  /// Opens the map around where the phone already knows it is, at the
  /// opening zoom, where every stop is drawn. A camera that has moved since,
  /// by a hand or by a card, is left where it is.
  Future<void> _openNearHere() async {
    final at = await _here.known();
    if (at == null || !mounted) return;
    final moved = _mapReady
        ? _map.camera.center != lviv || _map.camera.zoom != startZoom
        : _pendingMove != null || _pendingFrame != null;
    if (!moved) _moveMap(at, startZoom);
  }

  void _onMapReady() {
    _mapReady = true;
    final pending = _pendingMove;
    _pendingMove = null;
    if (pending != null) _map.move(pending.$1, pending.$2);
    final frame = _pendingFrame;
    _pendingFrame = null;
    if (frame != null && frame.$3()) _frame(frame.$1, below: frame.$2);
    if (_following != null && _here.fix != null) _tracking.start();
  }

  late MapTheme _theme = themeById(widget.api.mapTheme);
  Style? _style;

  /// The theme's style would not load, so the map goes on without a basemap
  bool _hasNoBasemap = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _loadStyle();
    if (_allLines) unawaited(_geometry());
    _here.addListener(_fixArrived);
    unawaited(_openNearHere());
    _refresher.start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the background, the held snapshot is an epoch old: ask now
    // rather than at the next tick. Online the socket does this itself.
    if (state == AppLifecycleState.resumed &&
        widget.api.searchMode == SearchMode.private &&
        _live != null) {
      unawaited(_pollLive());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refresher.stop();
    _livePoll?.cancel();
    _live?.dispose();
    _here.removeListener(_fixArrived);
    _tracking.stop();
    _vehicleTracking.stop();
    _here.dispose();
    _map.dispose();
    super.dispose();
  }

  /// Whether the saved data lives on this device and nothing syncs: a
  /// guest, or private mode however signed in.
  bool get _local =>
      widget.guest || widget.api.searchMode == SearchMode.private;

  /// Whether the platform offers no provider choice: CoreLocation starts as
  /// it always does whatever Dart asks for, so the GPS-only row is hidden.
  bool get _noGpsChoice => defaultTargetPlatform == TargetPlatform.iOS;

  /// The held bundle's size, such as "18.4 MB", when a file is on disk.
  String? _cityMb;

  /// Whether the whole basemap is held as one downloaded pack, its size, and
  /// a download's progress: bytes of [packTotal] got so far, null total where
  /// the server sent no length.
  bool _packHeld = false;
  String? _packMb;
  bool _packBusy = false;
  int _packGot = 0;
  int? _packTotal;

  Future<String?> _citySize() async {
    try {
      final store = OfflineStore(await getApplicationSupportDirectory());
      final bytes = store.bytes;
      return bytes == null
          ? null
          : '${(bytes / 1048576).toStringAsFixed(1)} MB';
    } on Exception {
      return null;
    }
  }

  /// Megabytes of [bytes], such as "16.0 MB", or null where none are.
  String? _mbOf(int? bytes) =>
      bytes == null ? null : '${(bytes / 1048576).toStringAsFixed(1)} MB';

  Future<void> _load() async {
    try {
      final catalog = await widget.api.catalog();
      // A guest and private mode keep everything on this device: no /api/me,
      // no /api/sets, no pins or places sync.
      Sets sets;
      final bool passwordChange;
      if (_local) {
        sets = widget.api.localSets(user: widget.username);
        passwordChange = false;
      } else {
        final me = await widget.api.me();
        sets = me.sets;
        passwordChange = me.passwordChange;
        // Guest lists kept on this device are adopted into the account, so
        // signing in does not make them vanish: uploaded once, then the
        // guest copy is dropped. A failed adoption keeps the guest copy and
        // the account's lists, and the next load tries again
        final guest = widget.api.localSets();
        final adopt = guestAdoption(sets, guest);
        if (adopt != null) {
          try {
            if (adopt.pins.length != sets.pins.length) {
              await widget.api.setPins(adopt.pins);
            }
            if (adopt.places.length != sets.places.length) {
              await widget.api.setPlaces(adopt.places);
            }
            for (final s in adopt.create) {
              await widget.api.createSet(s.name, s.routes);
            }
            sets = await widget.api.sets();
            // The guest copy is dropped only once its active set is resolved
            // too: an uploaded set we cannot find again keeps the copy for
            // the next load, whose adoption recognizes it by name and routes
            var resolved = true;
            if (sets.active == null && guest.active != null) {
              final held = guest.sets
                  .where((s) => s.id == guest.active)
                  .firstOrNull;
              final uploaded = held == null
                  ? null
                  : sets.sets
                        .where(
                          (s) =>
                              isSetVariant(s.name, held.name) &&
                              s.routes.length == held.routes.length &&
                              s.routes.every(held.routes.contains),
                        )
                        .firstOrNull;
              if (uploaded != null) {
                await widget.api.activateSet(uploaded.id);
                sets = Sets(
                  sets: sets.sets,
                  active: uploaded.id,
                  pins: sets.pins,
                  places: sets.places,
                );
              } else if (held != null) {
                resolved = false;
              }
            }
            if (resolved) await widget.api.clearLocalSets();
          } on Object {
            sets = me.sets;
          }
        }
      }
      final active = sets.sets.where((s) => s.id == sets.active).firstOrNull;
      final live = Live(widget.api, onRenewed: _renew)..open();
      if (!mounted) {
        live.dispose();
        return;
      }
      setState(() {
        _catalog = catalog;
        _sets = sets;
        _passwordChange = passwordChange;
        _live = live;
        _pins = catalog.stopsAt(sets.pins);
        // What was watched when the app was left, ticked or not a set;
        // the active set only before anything was kept
        _routes
          ..clear()
          ..addAll(
            catalog.routesAt(widget.api.watched ?? active?.routes ?? const []),
          );
      });
      // The offline city is for private mode only: online it carries nothing
      // a search needs, and it is about twenty megabytes.
      if (widget.api.searchMode == SearchMode.private) {
        _startLivePoll();
        unawaited(
          ensureOfflineBundle(widget.api).then((ready) {
            if (mounted) setState(() => _offlineReady = ready);
          }),
        );
        unawaited(_loadLocal(catalog));
      }
      unawaited(
        _citySize().then((size) {
          if (mounted) setState(() => _cityMb = size);
        }),
      );
      _push();
      _resume();
      await _carryOldPins(catalog, sets.pins);
    } on Exception catch (e) {
      if (e is ApiError && e.unauthorised) {
        widget.onOut();
      } else if (mounted) {
        setState(() => _error = widget.api.failure(e));
      }
    }
  }

  /// The service moved to a new feed. Every index held is carried over to the
  /// new catalog by its feed id; what was drawn from the old one is dropped.
  Future<void> _renew() async {
    final Catalog catalog;
    try {
      catalog = await widget.api.catalog();
    } on Exception {
      // The socket is held unsubscribed until then, so this must not give up
      if (mounted) Timer(const Duration(seconds: 5), _renew);
      return;
    }
    final old = _catalog;
    if (!mounted || old == null) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    final routes = catalog.routesAt([
      for (final i in _routes) old.routes[i].id,
    ]).toList();
    final route = _route == null
        ? null
        : catalog.routesAt([old.routes[_route!].id]).firstOrNull;
    setState(() {
      _catalog = catalog;
      _routes
        ..clear()
        ..addAll(routes);
      _pins = catalog.stopsAt([for (final i in _pins) old.stops[i].id]);
      _route = route;
      _stop = null;
      _journey = null;
      // Its stop and route positions are the old catalog's
      _followed = null;
      _shapes = null;
    });
    _tracking.stop();
    unawaited(widget.api.setFollowed(null));
    _push();
    if (_allLines || _route != null) unawaited(_geometry());
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(txt.renewed)));
  }

  /// Sends this device's pre-server pins up once. The old key is dropped only
  /// after that has gone through. Local where the saved data lives on this
  /// device, so nothing is sent.
  Future<void> _carryOldPins(Catalog catalog, List<String> mine) async {
    final user = widget.username;
    if (user == null) return;
    final old = widget.api.oldPins(user);
    if (old == null) return;
    final ids = [
      for (final i in old)
        if (i >= 0 && i < catalog.stops.length) catalog.stops[i].id,
    ];
    if (mine.isEmpty && ids.isNotEmpty) {
      if (_local) {
        await widget.api.setLocalPins(ids, user: widget.username);
      } else {
        await widget.api.setPins(ids);
      }
      if (mounted) {
        setState(() => _pins = catalog.stopsAt(ids));
        _watch();
      }
    }
    await widget.api.forgetOldPins(user);
  }

  /// Keeps the routes watched on the device, so the next start shows them;
  /// written only when they changed.
  void _keepWatched(Catalog catalog) {
    final ids = [for (final i in _routes) catalog.routes[i].id]..sort();
    if (listEquals(ids, _kept)) return;
    _kept = ids;
    unawaited(widget.api.setWatched(ids));
  }

  /// The snapshot poll in private mode: at once, every 60 s and on resume.
  /// The socket stays shut, so nothing per rider is asked for. A failure
  /// keeps the last snapshot and tries again at the next tick.
  void _startLivePoll() {
    _livePoll?.cancel();
    _livePoll = Timer.periodic(_liveEvery, (_) => unawaited(_pollLive()));
    unawaited(_pollLive());
  }

  Future<void> _pollLive() async {
    final live = _live;
    if (_polling ||
        live == null ||
        !mounted ||
        widget.api.searchMode != SearchMode.private) {
      return;
    }
    _polling = true;
    try {
      final got = await widget.api.liveSnapshot(tag: _liveEtag);
      if (!mounted) return;
      if (got == null) return; // 304: the snapshot held is still current.
      _liveEtag = got.tag ?? _liveEtag;
      try {
        live.applySnapshot(decodeSnapshot(got.bytes));
      } on FormatException {
        live.markOffline();
      }
    } on Exception {
      if (mounted) live.markOffline();
    } finally {
      _polling = false;
    }
  }

  void _push() {
    final catalog = _catalog;
    final live = _live;
    if (catalog == null || live == null) return;
    _keepWatched(catalog);
    final shown = _shown;
    live.setRoutes(shown.toList()..sort());
    final (:stops, :faint) = catalog.splitStops(shown);
    setState(() {
      _drawn = stops;
      _faint = faint;
    });
    _watch();
  }

  /// What the socket sends: the open line alone, as it is all the map shows;
  /// while a journey is shown or followed, only its rides.
  Set<int> get _shown {
    if (_lineOpen) return {_route!};
    final rides = {
      for (final journey in [?_following, if (_planning) ?_journey])
        for (final leg in journey.legs)
          if (leg.route != null) leg.route!,
    };
    return rides.isNotEmpty ? rides : _routes;
  }

  /// The planner's option while planning, else the journey followed; nothing
  /// while a line is open.
  Journey? get _onMap => _lineOpen
      ? null
      : _planning
      ? _journey
      : _underWay(_following);

  /// Whether what the map draws starts with a walk under way.
  bool get _walkingNow {
    final reached = _reached;
    return !_lineOpen &&
        !_planning &&
        _here.fix != null &&
        reached != null &&
        reached.$1 == _following &&
        reached.$2.stage.kind == StageKind.walk &&
        !reached.$2.astray;
  }

  /// The journey followed with its times made live, as the follow card reads
  /// them: its option in the planner says the same wait
  Journey? get _followingLive {
    final following = _following;
    final reached = _reached;
    if (following == null || reached == null || reached.$1 != following) {
      return following;
    }
    final progress = _progressNow ?? reached.$2;
    return liveJourney(
      following,
      LivePlan(
        now: clock.now().millisecondsSinceEpoch ~/ 1000,
        stage: progress.stage,
        left: progress.left,
        arrivals: _live?.arrivals ?? const <int, List<Arrival>>{},
      ),
    );
  }

  /// What is left of the journey followed, a walk under way drawn from where
  /// I am. Its times are the live ones the follow steps list, made from the
  /// same arrivals and the latest progress: the map's pills must not tell
  /// a different ride time than the card under them.
  Journey? _underWay(Journey? following) {
    final reached = _reached;
    final here = _here.fix;
    if (following == null || reached == null || here == null) return following;
    if (reached.$1 != following) return following;
    final progress = _progressNow ?? reached.$2;
    final live = liveJourney(
      following,
      LivePlan(
        now: clock.now().millisecondsSinceEpoch ~/ 1000,
        stage: progress.stage,
        left: progress.left,
        arrivals: _live?.arrivals ?? const <int, List<Arrival>>{},
      ),
    );
    return underWay(
      live,
      progress,
      here.point,
      here.t ~/ Duration.millisecondsPerSecond,
    );
  }

  List<int> get _lines {
    if (_lineOpen) return [_route!];
    if (!_allLines) return const [];
    return [for (var i = 0; i < _catalog!.routes.length; i++) i];
  }

  /// Half a megabyte, so fetched lazily and only once.
  Future<void> _geometry() async {
    if (_shapes != null) return;
    try {
      final shapes = await widget.api.shapes();
      if (mounted) setState(() => _shapes = shapes);
    } on Exception catch (e) {
      if (mounted) setState(() => _error = widget.api.failure(e));
    }
  }

  List<Place> _withoutPlace(String name) => [
    for (final p in _sets?.places ?? const <Place>[])
      if (p.name != name) p,
  ];

  /// Kept by name, so saving over a name elsewhere replaces that place - and
  /// is asked first, as the point it stood at is lost.
  Future<void> _savePlace(String name, LatLng at) async {
    final replaces = (_sets?.places ?? const <Place>[]).any(
      (p) => p.name.trim() == name.trim() && !p.isAt(at),
    );
    if (replaces && !await _mayReplace()) return;
    final was = _sets?.places ?? const <Place>[];
    // Saved again where it stands changes nothing, and says nothing
    final again = was.any((p) => p.name == name && p.isAt(at));
    if (mounted && !again) {
      showToast(
        context,
        _tab == _mineTab ? txt.savedPlace(name) : txt.savedPlaceIn(name),
        action: txt.undo,
        onAction: () => unawaited(_places(was)),
      );
    }
    await _places([..._withoutPlace(name), Place(name: name, at: at)]);
  }

  /// True once the place of the name is to be replaced.
  Future<bool> _mayReplace() async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog.adaptive(
          content: Text(txt.placeNameTaken),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(txt.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(txt.replace),
            ),
          ],
        ),
      ) ??
      false;

  /// What a long press on the map offers for [at].
  void _hold(LatLng at) => showFloatingSheet<void>(
    context,
    (_) => HoldSheet(
      at: at,
      catalog: _catalog!,
      onSave: (name) {
        Navigator.pop(context);
        unawaited(_savePlace(name, at));
      },
      onTo: () {
        Navigator.pop(context);
        _planTo(null, at);
      },
      onFrom: () {
        Navigator.pop(context);
        setState(() {
          _at(End.from, at);
          _ask = true;
        });
        _pickTab(2);
      },
      onNear: () {
        Navigator.pop(context);
        unawaited(_search(around: at));
      },
    ),
    scrollControlled: true,
  );

  Future<void> _places(List<Place> next) async {
    final sets = _sets;
    if (sets == null) return;
    try {
      final saved = _local
          ? await widget.api.setLocalPlaces(next, user: widget.username)
          : await widget.api.setPlaces(next);
      if (!mounted) return;
      setState(
        () => _sets = Sets(
          sets: sets.sets,
          active: sets.active,
          pins: sets.pins,
          places: saved,
        ),
      );
    } on Exception catch (e) {
      if (mounted) setState(() => _error = widget.api.failure(e));
    }
  }

  void _openRoute(int route) {
    final recent = opened(_recent, _catalog!.routes[route].id);
    setState(() {
      if (route != _route) {
        _way = 0;
        _lineFolded = false;
      }
      _route = route;
      _recent = recent;
      _tab = _linesTab;
      _leavePlanner();
    });
    unawaited(widget.api.setRecentLines(recent));
    _push();
    _geometry().then((_) {
      if (!mounted) return;
      // The line's stops are known only from its shape
      _watch();
      final shape = _shapes?.routes.elementAtOrNull(route);
      final points = [
        for (final line in shape?.lines ?? const <RouteLine>[]) ...line.pts,
      ];
      _frameAbove(
        _lineKey,
        points,
        isWanted: () => _lineOpen && _route == route,
      );
    });
  }

  /// Moves the camera to show all of [points], if there are any, above
  /// [below] pixels at the bottom of the map
  void _frame(
    List<LatLng> points, {
    double below = 0,
    bool Function()? isWanted,
  }) {
    if (points.isEmpty) return;
    if (!_mapReady) {
      _pendingFrame = (points, below, isWanted ?? () => true);
      return;
    }
    _map.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(points),
        padding: EdgeInsets.fromLTRB(
          _framePad,
          _framePad,
          _framePad,
          math.max(_framePad, below),
        ),
      ),
    );
  }

  /// How far up from the map's bottom edge the [panel] reaches, with a gap
  /// above it; nothing while it is not laid out
  double _reach(GlobalKey panel) {
    final box = panel.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return 0;
    return floatingBottom(context) + box.size.height + floatingGap;
  }

  /// Frames [points] above [panel] once the panel has laid itself out, as what
  /// it then shows changes its height. Nothing is framed if by then
  /// [isWanted] says the panel has moved on
  void _frameAbove(
    GlobalKey panel,
    List<LatLng> points, {
    required bool Function() isWanted,
  }) {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted || !isWanted()) return;
        _frame(points, below: _reach(panel), isWanted: isWanted);
      })
      ..ensureVisualUpdate();
  }

  /// Back from the open line to the routes grid
  void _closeRoute() {
    setState(() => _route = null);
    _push();
  }

  /// The open line's ways, once the shapes are in
  List<Direction> get _ways => _route == null
      ? const []
      : directions(_shapes?.routes.elementAtOrNull(_route!));

  /// The server caps the watch list, so pins go first. A followed journey's
  /// stops are watched for when its vehicles get to them, and the open line's
  /// last, as the longest and the least needed.
  void _watch() {
    final line = _lineOpen
        ? _ways.elementAtOrNull(_way)?.stops ?? const <int>[]
        : const <int>[];
    _live?.setStops(
      {
        ..._pins,
        ?_stop,
        for (final leg in _following?.legs ?? const <Leg>[])
          if (leg.kind == 'ride') ...[leg.a, leg.b],
        ...line,
      }.take(_maxWatched).toList(),
    );
  }

  /// Asked before following a journey planned for later, mid-sentence:
  /// "This journey leaves tomorrow at 09:05"
  String _followLaterTitle(int dep) {
    final at = DateTime.fromMillisecondsSinceEpoch(dep * 1000);
    return txt.followLaterTitle(
      daysAhead(at, DateTime.now()),
      txt.shortDay(at),
      clockTime(dep),
    );
  }

  /// km/h the followed journey is walked at: its own pace, else the usual
  double get _followSpeed => _followed?.speed ?? widget.api.walkSpeed;

  Future<void> _follow(Journey journey, double speed, bool timetable) async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (journey.dep - now > 7200) {
      // A journey starting hours from now would start walking today and
      // hide the wait in the collapsed card: say so before it starts
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(_followLaterTitle(journey.dep)),
          content: Text(txt.followLaterBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(txt.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(txt.follow),
            ),
          ],
        ),
      );
      if (!(yes ?? false) || !mounted) return;
    }
    final followed = Followed(
      journey: journey,
      to: _to!,
      tag: widget.api.catalogTag ?? '',
      speed: speed == widget.api.walkSpeed ? null : speed,
      timetable: timetable == widget.api.useTimetable ? null : timetable,
    );
    unawaited(widget.api.setFollowed(jsonEncode(followed)));
    _forgetCaught();
    setState(() {
      _followed = followed;
      _updatedAt = null;
      _progressNow = null;
      _acceptedAt = null;
      // Following takes the screen: a stop card left open from before would
      // stack stale over the follow card
      _stop = null;
      _place = null;
      _tab = _mapTab;
      _leavePlanner();
    });
    _push();
    unawaited(_here.start(gpsOnly: widget.api.gpsOnly));
    _tracking.start();
  }

  /// Follows [next] in place of the journey followed now: the destination and
  /// the catalog stay, and the card starts at the new plan's first leg.
  void _refollow(Journey next, Followed followed) {
    final updated = Followed(
      journey: next,
      to: followed.to,
      tag: widget.api.catalogTag ?? '',
      speed: followed.speed,
      timetable: followed.timetable,
    );
    unawaited(widget.api.setFollowed(jsonEncode(updated)));
    _forgetCaught();
    setState(() {
      _followed = updated;
      _progressNow = null;
      _acceptedAt = null;
    });
    _push();
  }

  /// Searches the rest of a followed way again with the setting on: from the
  /// vehicle ridden, else from the fix. Follows the result when the plan broke
  /// or another arrives clearly sooner; the card says so. Never in private
  /// mode: the search would send the fix with it.
  Future<void> _refreshRoute() async {
    final followed = _followed;
    final reached = _reached;
    // From the last fix the follower kept, not the latest raw one: a turned-
    // away jump must not become the origin this search plans from
    final here = _acceptedAt;
    if (followed == null ||
        reached == null ||
        !_routeRefresh ||
        widget.api.searchMode == SearchMode.private) {
      return;
    }
    if (!identical(reached.$1, followed.journey)) return;
    final progress = _progressNow ?? reached.$2;
    final stage = progress.stage;
    if (stage.kind == StageKind.arrived) return;
    // A fix on a vehicle whose id is not known reads as a point on the street
    if (stage.kind == StageKind.ride && stage.veh == null) return;
    final veh = stage.kind == StageKind.ride ? stage.veh : null;
    if (veh == null && here == null) return;
    if (_refreshing) return;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final arrive =
        liveRows(
          followed.journey,
          LivePlan(
            now: now,
            stage: stage,
            left: progress.left,
            arrivals: _live?.arrivals ?? const <int, List<Arrival>>{},
          ),
        ).lastOrNull?.arr ??
        followed.journey.arr;
    // Broken as the search starts: off the way, past the stop, or a ride
    // missed. The searched answer is adopted outright only while the plan
    // is still broken when the search returns - a jump of the GPS that has
    // cleared by then must not move the rider to another vehicle
    final broken =
        _caught.kind == CatchKind.missed || progress.passed || progress.astray;
    _refreshing = true;
    final PlanAnswer answer;
    try {
      answer = await _finder.plan(
        veh == null ? here : null,
        followed.to,
        aboard: veh == null
            ? null
            : Aboard(veh, followed.journey.legs[stage.leg].route),
        speed: _followSpeed,
        hurry: widget.api.hurrySpeed,
        timetable: followed.timetable ?? widget.api.useTimetable,
      );
    } on Object {
      return;
    } finally {
      _refreshing = false;
    }
    _refreshing = false;
    if (!mounted || !identical(_followed?.journey, followed.journey)) return;
    if (_progressNow?.stage != stage) return;
    if (broken &&
        _caught.kind != CatchKind.missed &&
        !(_progressNow?.passed ?? false) &&
        !(_progressNow?.astray ?? false)) {
      return;
    }
    final next = betterPlan(arrive, answer.options, broken);
    // Shadow: what the decider says about the searched answer, before acting
    // on it exactly as before.
    replanShadow(
      ReplanDecider.adopt(
        broken: broken,
        bestArr: next?.arr,
        currentArr: arrive,
        same: next == null || samePlan(next, followed.journey),
      ),
      'refresh',
    );
    if (next == null || samePlan(next, followed.journey)) return;
    _updatedAt = now;
    _refollow(next, followed);
  }

  /// Ends following at once. Ended on the way, a toast says so with an Undo
  /// that follows the same journey again from where it was: a confirm
  /// before it was one more tap, and a stray tap lost the follow. Arrived,
  /// it is done
  void _endFollow() {
    final ended = _followed;
    final arrived = _progressNow?.stage.kind == StageKind.arrived;
    if (ended != null && !arrived && mounted) {
      showToast(
        context,
        txt.followEnded,
        action: txt.undo,
        onAction: () {
          if (_followed != null || !mounted) return;
          unawaited(widget.api.setFollowed(jsonEncode(ended)));
          setState(() => _followed = ended);
          _push();
          unawaited(_here.start(gpsOnly: widget.api.gpsOnly));
          _tracking.start();
        },
      );
    }
    _forgetCaught();
    setState(() {
      _followed = null;
      _updatedAt = null;
      _progressNow = null;
      _acceptedAt = null;
    });
    unawaited(widget.api.setFollowed(null));
    _tracking.stop();
    _push();
  }

  /// Picks up the journey followed before the app was closed, if it still is
  void _resume() {
    final tag = widget.api.catalogTag;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final held = tag == null
        ? null
        : Followed.held(widget.api.followed, tag, now);
    if (held == null) return;
    setState(() => _followed = held);
    _push();
    unawaited(_here.start(gpsOnly: widget.api.gpsOnly));
    _tracking.start();
  }

  /// Notes how far along the journey is; arrived, it is no longer kept
  void _moved(Stage stage) {
    final next = _followed?.at(stage);
    if (next != null) _followed = next;
    unawaited(widget.api.setFollowed(next == null ? null : jsonEncode(next)));
  }

  /// Plans the rest of the way: from on board the vehicle ridden, else from
  /// where you are. The journey is followed until another is.
  void _searchAgain(Stage stage) {
    final followed = _followed;
    if (followed == null) return;
    // Shadow: what the reroute decider says about a tap asking for other ways
    replanShadow(
      ReplanDecider.decide(const ReplanInput(userTap: true)),
      'search tap',
    );
    final veh = stage.kind == StageKind.ride ? stage.veh : null;
    // From the fix already held, at once: asking anew leaves the start empty
    // while it answers, and empty for good when it cannot
    final hereAt = veh == null ? _here.fix?.point : null;
    setState(() {
      _to = followed.to;
      _from = hereAt;
      _aboard = veh == null
          ? null
          : Aboard(veh, followed.journey.legs[stage.leg].route);
      if (hereAt != null) _atHere(End.from, hereAt);
      _ask = true;
      _tab = _journeyTab;
    });
    unawaited(widget.api.setPlannerEnds(_from, _to));
    _push();
    if (veh == null && hereAt == null) unawaited(_hereFor(End.from));
  }

  Future<void> _loadStyle() async {
    // In private mode the basemap comes from a downloaded pack: its style,
    // tiles and sprites are read off disk, and no tile is asked for.
    if (widget.api.searchMode == SearchMode.private) {
      await _loadPackStyle(_theme);
      return;
    }
    final theme = _theme;
    try {
      final read = await StyleReader(uri: theme.styleUrl).read();
      final themed = await readTheme(theme.styleUrl);
      // Every VersaTiles style parses with theme id `default`, and the renderer
      // caches tile images under that id, so each style needs a distinct one
      final style = Style(
        name: read.name,
        theme: themed.copyWith(id: theme.id),
        providers: read.providers,
        sprites: read.sprites,
        center: read.center,
        zoom: read.zoom,
      );
      if (mounted && _theme.id == theme.id) setState(() => _style = style);
    } on Exception {
      _lostBasemap(theme);
    } on String {
      // On an HTTP error the reader throws its message, not an exception
      _lostBasemap(theme);
    }
  }

  /// The theme's style from the downloaded pack, or nothing where none is
  /// held yet: the map note then offers the download.
  Future<void> _loadPackStyle(MapTheme theme) async {
    try {
      final store = MapPackStore(await getApplicationSupportDirectory());
      final pack = await store.load();
      if (pack == null) {
        if (mounted && _theme.id == theme.id) {
          setState(() => _packHeld = false);
        }
        return;
      }
      final style = await packStyle(pack, theme.id);
      if (!mounted || _theme.id != theme.id) return;
      setState(() {
        _style = style;
        _packHeld = true;
        _packMb = _mbOf(store.bytes);
      });
    } on Exception {
      _lostBasemap(theme);
    } on String {
      // On a pack that is not a style the reader throws its message
      _lostBasemap(theme);
    }
  }

  /// Stops, lines and vehicles are drawn without the basemap, which is only
  /// said, as the map is still of use
  void _lostBasemap(MapTheme theme) {
    if (!mounted || _theme.id != theme.id) return;
    setState(() => _hasNoBasemap = true);
    _tell(txt.noBasemap, closable: true);
  }

  Future<void> _setTheme(MapTheme theme) async {
    setState(() {
      _theme = theme;
      _style = null;
      _hasNoBasemap = false;
    });
    await widget.api.setMapTheme(theme.id);
    await _loadStyle();
  }

  void _toggleRoute(int route) {
    setState(
      () =>
          _routes.contains(route) ? _routes.remove(route) : _routes.add(route),
    );
    _push();
  }

  /// Pins or unpins [stop]; a pin says where the stop went, with its undo
  Future<void> _pin(int stop) {
    final pins = [..._pins];
    final on = !pins.contains(stop);
    on ? pins.add(stop) : pins.remove(stop);
    final catalog = _catalog;
    if (on && catalog != null && mounted) {
      final name = catalog.stopName(stop);
      showToast(
        context,
        // The Mine tab shows where it went
        _tab == _mineTab ? txt.pinnedStop(name) : txt.pinnedIn(name),
        action: txt.undo,
        onAction: () {
          if (_pins.contains(stop)) {
            unawaited(_savePins([..._pins]..remove(stop)));
          }
        },
      );
    }
    return _savePins(pins);
  }

  Future<void> _savePins(List<int> pins) async {
    final catalog = _catalog;
    if (catalog == null) return;
    setState(() => _pins = pins);
    _pinsShown.value = pins;
    _watch();
    try {
      final ids = [for (final i in pins) catalog.stops[i].id];
      if (_local) {
        await widget.api.setLocalPins(ids, user: widget.username);
      } else {
        await widget.api.setPins(ids);
      }
    } on Exception {
      // Optimistic: a pin that failed to save is back at the next sign-in
    }
  }

  Future<void> _activateSet(RouteSet set) async {
    final catalog = _catalog;
    final sets = _sets;
    if (catalog == null || sets == null) return;
    if (_local) {
      await widget.api.activateLocalSet(set.id, user: widget.username);
      if (!mounted) return;
      setState(() {
        _routes
          ..clear()
          ..addAll(catalog.routesAt(set.routes));
        _sets = Sets(
          sets: sets.sets,
          active: set.id,
          pins: sets.pins,
          places: sets.places,
        );
      });
      _push();
      return;
    }
    try {
      await widget.api.activateSet(set.id);
    } on Exception catch (e) {
      _tell(widget.api.failure(e));
      return;
    }
    if (!mounted) return;
    setState(() {
      _routes
        ..clear()
        ..addAll(catalog.routesAt(set.routes));
      _sets = Sets(
        sets: sets.sets,
        active: set.id,
        pins: sets.pins,
        places: sets.places,
      );
    });
    _push();
  }

  /// Runs [change] against the sets and then shows them as they now stand,
  /// since a rename or delete can also move the active one. Local where the
  /// saved data lives on this device, so nothing is sent.
  Future<void> _changeSets(Future<Object?> Function() change) async {
    try {
      await change();
      final sets = _local
          ? widget.api.localSets(user: widget.username)
          : await widget.api.sets();
      if (mounted) setState(() => _sets = sets);
    } on Exception catch (e) {
      _tell(widget.api.failure(e));
    }
  }

  /// A [closable] notice stays up until it is closed
  void _tell(String text, {bool closable = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), showCloseIcon: closable, persist: closable),
    );
  }

  /// Opens [stop]'s card over the foot of the map, as the web's: no scrim, the
  /// tab bar and the map's buttons stay in reach.
  /// The card is the map tab's, so a stop opened from another tab's list
  /// goes to the map, as the web's `showStop`.
  void _openStop(int stop, {bool fly = false}) {
    if (_tab != _mapTab) _pickTab(_mapTab);
    setState(() => _stop = stop);
    _watch();
    if (fly) {
      final s = _catalog!.stops[stop];
      _fly(LatLng(s.lat, s.lon));
    }
  }

  void _closeStop() {
    if (_stop == null) return;
    setState(() => _stop = null);
    _watch();
  }

  Widget? _stopCard(Catalog catalog, Live live) {
    final stop = _stop;
    if (stop == null || _tab != _mapTab) return null;
    final s = catalog.stops[stop];
    // Below the map's buttons, which stand at the middle right, so Zoom out
    // stays clear; what does not fit scrolls under the card's name. A short
    // screen leaves the card a minimum and lets it cover them
    final room =
        MediaQuery.sizeOf(context).height / 2 -
        mapControlsHeight / 2 -
        floatingGap -
        floatingBottom(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: math.max(room, _cardMinHeight)),
      child: StopCard(
        // Another stop is another card, not this one's pin kept
        key: ValueKey(stop),
        catalog: catalog,
        live: live,
        stop: stop,
        lowFloor: _lowFloor,
        pinned: _pins.contains(stop),
        pins: _pinsShown,
        watching: _routes,
        onPin: () => _pin(stop),
        onClose: _closeStop,
        onFromHere: () {
          setState(() {
            _stop = null;
            _from = LatLng(s.lat, s.lon);
            _aboard = null;
            _tab = _journeyTab;
          });
          unawaited(widget.api.setPlannerEnds(_from, _to));
          _push();
        },
        onToHere: () {
          setState(() {
            _stop = null;
            _to = LatLng(s.lat, s.lon);
            _tab = _journeyTab;
          });
          unawaited(widget.api.setPlannerEnds(_from, _to));
          _push();
        },
        onRoute: _toggleRoute,
        onLine: (route) {
          _closeStop();
          _openRoute(route);
        },
      ),
    );
  }

  void _tap(LatLng point) {
    final catalog = _catalog;
    if (catalog == null) return;
    // While picking an end, a tap is that point, not the nearest stop
    if (_picking != null) {
      tick();
      setState(() {
        _at(_picking!, point);
        _picking = null;
      });
      return;
    }
    final camera = _map.camera;
    final at = camera.latLngToScreenOffset(point);

    // Vehicles first: drawn over the stops, and hit at any zoom
    final live = _live;
    if (live != null) {
      var veh = -1;
      var near = badgeRadius * badgeRadius;
      final now = live.nowMs;
      for (final entry in live.vehicles.entries) {
        final p = sample(entry.value, now);
        final d = (camera.latLngToScreenOffset(LatLng(p.lat, p.lon)) - at)
            .distanceSquared;
        if (d < near) {
          near = d;
          veh = entry.key;
        }
      }
      if (veh >= 0) {
        tick();
        _openVehicle(veh);
        return;
      }
    }

    var best = -1;
    var closest = _hitRadius * _hitRadius;
    for (final i in pickableStops(
      camera.zoom,
      _drawn,
      _faint,
      always: _lineOpen,
    )) {
      final s = catalog.stops[i];
      final d = (camera.latLngToScreenOffset(LatLng(s.lat, s.lon)) - at)
          .distanceSquared;
      if (d < closest) {
        best = i;
        closest = d;
      }
    }
    // A tap on the map away from any stop closes the card, as on the web
    if (best < 0) return _closeStop();
    tick();
    _openStop(best);
  }

  void _openVehicle(int veh) {
    showFloatingSheet<void>(
      context,
      (_) => VehicleCard(
        api: widget.api,
        catalog: _catalog!,
        veh: veh,
        lowFloor: _lowFloor,
        following: _vehicleTracking.veh == veh,
        onFollow: (on) =>
            on ? _vehicleTracking.start(veh) : _vehicleTracking.stop(),
        onStop: (stop) {
          Navigator.pop(context);
          _openStop(stop, fly: true);
        },
        watching: _routes,
        onWatch: _toggleRoute,
        onRoute: (route) {
          Navigator.pop(context);
          _openRoute(route);
        },
        onAboard: (from) {
          Navigator.pop(context);
          setState(() {
            _aboard = from;
            _from = null;
            if (_wantHere?.$1 == End.from) _wantHere = null;
          });
          unawaited(widget.api.setPlannerEnds(_from, _to));
          _pickTab(2);
        },
      ),
    );
  }

  /// `Here` answers at once with an existing fix, else when the first lands,
  /// so the waiting end is remembered rather than awaited.
  Future<void> _hereFor(End which) async {
    final at = await _here.start(gpsOnly: widget.api.gpsOnly);
    if (!mounted) return;
    if (at == null && _here.state == Locating.denied) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(txt.noLocation)));
      return;
    }
    setState(() {
      if (at == null) {
        _wantHere = (which, which == End.from ? _from : _to);
      } else {
        _atHere(which, at);
      }
    });
  }

  void _fixArrived() {
    final want = _wantHere;
    final at = _here.fix?.point;
    if (want == null || at == null) return;
    final (which, held) = want;
    setState(() {
      // Chosen since in another way - a stop, a place, a swap - it stays
      if ((which == End.from ? _from : _to) == held) _atHere(which, at);
      _wantHere = null;
    });
  }

  /// Named with the time of the fix rather than as coordinates: the end stays
  /// where it was taken, and "where I am" read as if it moved along.
  void _atHere(End which, LatLng at) {
    final t = _here.fix?.t ?? DateTime.now().millisecondsSinceEpoch;
    _hereAt[at] = t ~/ Duration.millisecondsPerSecond;
    _at(which, at);
  }

  void _at(End which, LatLng at) {
    if (which == End.from) {
      _from = at;
      _aboard = null;
    } else {
      _to = at;
    }
    unawaited(widget.api.setPlannerEnds(_from, _to));
  }

  /// The search, listing the stops near [around] until something is typed.
  Future<void> _search({LatLng? around}) async {
    final catalog = _catalog;
    if (catalog == null) return;
    final hit = await searchStops(
      context,
      StopSearch(
        api: widget.api,
        catalog: catalog,
        places: _sets?.places ?? const [],
        onSave: _savePlace,
        pinned: _pins,
        onPinStop: (i) => unawaited(_pin(i)),
        here: _here,
        around: around,
      ),
    );
    if (hit == null || !mounted) return;
    setState(_uncover);
    switch (hit) {
      case StopHit(:final stop):
        _openStop(stop, fly: true);
      case PlaceHit(:final at, :final name, :final where):
        _openPlace(name, at, where: where);
    }
  }

  void _openPlace(String name, LatLng at, {String where = ''}) {
    setState(() {
      _uncover();
      _place = at;
    });
    _fly(at);
    final stop =
        _catalog?.stops.indexWhere(
          (s) =>
              (s.lat - at.latitude).abs() < 0.0001 &&
              (s.lon - at.longitude).abs() < 0.0001,
        ) ??
        -1;
    showFloatingSheet<void>(
      context,
      (_) => PlaceCard(
        name: name,
        where: where,
        saved: _sets?.places.any((p) => p.isAt(at)) ?? false,
        onSave: () => unawaited(_savePlace(name, at)),
        onGo: () {
          Navigator.pop(context);
          _planTo(name, at);
        },
        onStop: stop < 0
            ? null
            : () {
                Navigator.pop(context);
                _openStop(stop, fly: true);
              },
      ),
    ).whenComplete(() {
      if (mounted) setState(() => _place = null);
    });
  }

  /// The planner, to [at] and from wherever it already starts - or from where
  /// you are, which is asked for only now. A point held on the map has no
  /// [name].
  void _planTo(String? name, LatLng at) {
    setState(() {
      _to = at;
      if (name != null) _named[at] = name;
      _ask = true;
    });
    unawaited(widget.api.setPlannerEnds(_from, _to));
    _pickTab(2);
    if (_from == null && _aboard == null) unawaited(_hereFor(End.from));
  }

  /// Moves to [at], zooming in to [nearZoom] if further out, as the web does.
  /// Exactly [routes] on the map: a saved [set], or none for every route or
  /// one line alone.
  void _watchOnly(RouteSet? set, Iterable<int> routes) {
    setState(() {
      _routes
        ..clear()
        ..addAll(routes);
      _sets = Sets(
        sets: _sets!.sets,
        active: set?.id,
        pins: _sets!.pins,
        places: _sets!.places,
      );
    });
    _push();
  }

  /// Somewhere else for the camera, which a vehicle followed lets go of.
  void _fly(LatLng at) {
    _vehicleTracking.stop();
    _moveMap(at, math.max(_mapReady ? _map.camera.zoom : 0, nearZoom));
  }

  void _openLayers() => showFloatingSheet<void>(
    context,
    (_) => LayersSheet(
      lines: _allLines,
      onLines: (on) {
        setState(() => _allLines = on);
        unawaited(widget.api.setShowLines(on));
        if (on) unawaited(_geometry());
      },
      traffic: _traffic,
      onTraffic: (on) {
        setState(() => _traffic = on);
        unawaited(widget.api.setShowTraffic(on));
      },
      theme: _theme,
      onTheme: _setTheme,
      lowFloor: _lowFloor,
      onLowFloor: (on) {
        setState(() => _lowFloor = on);
        unawaited(widget.api.setLowFloor(on));
      },
      blur: _blur,
      onBlur: (on) {
        setState(() => _blur = on);
        unawaited(widget.api.setBlur(on));
      },
      privateMode: widget.api.searchMode == SearchMode.private,
    ),
    scrollControlled: true,
  );

  void _openAccount() => showFloatingSheet<void>(
    context,
    (sheet) => AccountSheet(
      api: widget.api,
      server: widget.api.base,
      followAway: _followAway,
      onFollowAway: (on) {
        setState(() => _followAway = on);
        unawaited(widget.api.setFollowAway(on));
      },
      routeRefresh: _routeRefresh,
      onRouteRefresh: (on) {
        setState(() => _routeRefresh = on);
        unawaited(widget.api.setRouteRefresh(on));
      },
      privateMode: widget.api.searchMode == SearchMode.private,
      onPrivateMode: (on) => _setPrivateMode(sheet, on),
      // CoreLocation has no provider choice, so iOS gets no row.
      gpsOnly: _noGpsChoice ? null : widget.api.gpsOnly,
      onGpsOnly: _noGpsChoice
          ? null
          : (on) {
              unawaited(widget.api.setGpsOnly(on));
              // Takes effect on the next start; rebuild so the map's
              // locate button reads the new choice.
              setState(() {});
            },
      guest: widget.guest,
      onSignIn: () {
        Navigator.pop(sheet);
        if (widget.onPushSignIn != null) {
          widget.onPushSignIn!(context);
        } else {
          unawaited(_signOut());
        }
      },
      offlineReady: _offlineReady,
      citySize: _cityMb,
      onDownloadCity: () => unawaited(_downloadCity()),
      mapReady: _packHeld,
      mapSize: _packMb,
      mapBusy: _packBusy,
      onDownloadMap: () {
        Navigator.pop(sheet);
        unawaited(_downloadPack());
      },
      onServer: () async {
        Navigator.pop(sheet);
        if (await editServer(context, widget.api) && mounted) widget.onOut();
      },
      onPassword: _passwordChange ? () => _changePassword(sheet) : null,
      onOut: () {
        Navigator.pop(sheet);
        unawaited(_signOut());
      },
    ),
    scrollControlled: true,
  );

  /// The account sheet's private-mode switch: the mode is kept, then the app
  /// remounts in it, so the socket, the planner and the saved data all start
  /// in the new mode. The sheet closes first, as it belongs to the old home.
  Future<void> _setPrivateMode(BuildContext sheet, bool on) async {
    Navigator.pop(sheet);
    await widget.api.setSearchMode(on ? SearchMode.private : SearchMode.online);
    widget.onModeChanged();
  }

  /// Fetches the offline city now, then plans from it in private mode.
  Future<void> _downloadCity() async {
    final ready = await ensureOfflineBundle(widget.api, maxAge: Duration.zero);
    if (!mounted) return;
    final size = await _citySize();
    if (!mounted) return;
    setState(() {
      _offlineReady = ready;
      _cityMb = size;
    });
    final catalog = _catalog;
    if (ready &&
        catalog != null &&
        widget.api.searchMode == SearchMode.private) {
      await _loadLocal(catalog);
    }
  }

  /// Fetches the whole basemap once, then draws from it with no per-tile
  /// request. Only in private mode, the one that draws from it.
  Future<void> _downloadPack() async {
    if (widget.api.searchMode != SearchMode.private || _packBusy) return;
    setState(() {
      _packBusy = true;
      _packGot = 0;
      _packTotal = null;
    });
    try {
      final store = MapPackStore(await getApplicationSupportDirectory());
      final ok = await store.download(
        widget.api,
        onProgress: (got, total) {
          if (mounted) {
            setState(() {
              _packGot = got;
              _packTotal = total;
            });
          }
        },
      );
      if (!mounted) return;
      setState(() {
        _packBusy = false;
        _packHeld = ok && store.holds;
        _packMb = _mbOf(store.bytes);
      });
      if (ok) await _loadPackStyle(_theme);
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() => _packBusy = false);
      _tell(widget.api.failure(e));
    }
  }

  Future<void> _changePassword(BuildContext sheet) async {
    Navigator.pop(sheet);
    if (await changePassword(context, widget.api) && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(txt.passwordChanged)));
    }
  }

  Future<void> _signOut() async {
    // A guest holds no session: signing in is just leaving this home.
    if (!widget.guest) {
      try {
        await widget.api.logout();
      } on Exception {
        // A session the server has already forgotten is still gone
      }
    }
    widget.onOut();
  }

  @override
  Widget build(BuildContext context) {
    final catalog = _catalog;
    final live = _live;
    // The tab bar steps aside for the keyboard, as a tab is no use mid-word
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (_error != null) {
      return _Failed(
        text: _error!,
        onRetry: () => setState(() {
          _error = null;
          _hasNoBasemap = false;
          _load();
          _loadStyle();
        }),
      );
    }
    if (catalog == null || live == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator.adaptive()),
      );
    }
    // No app bar or navigation bar: the chrome floats over a full-screen map,
    // so each piece is stacked with its own inset
    return Blurring(
      on: _blur,
      // One backdrop read shared by every blurred surface, not one each
      child: BackdropGroup(
        backdropKey: _backdrop,
        child: PopScope(
          // Back from another tab returns to the map, as Android's tabs do, rather
          // than leaving the app
          canPop: _tab == _mapTab,
          onPopInvokedWithResult: (didPop, _) {
            // On the map, what held back was a panel folding itself
            if (didPop || _tab == _mapTab) return;
            // Back from a line is to the routes grid, as its own back button goes
            _lineOpen ? _closeRoute() : _pickTab(_mapTab);
          },
          child: Scaffold(
            body: Stack(
              children: [
                _mapPage(catalog, live),
                _planner(catalog),
                _linesPanel(catalog),
                _minePanel(catalog, live),
                if (_lineOpen) _line(catalog, live),
                if (!typing)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: MediaQuery.paddingOf(context).bottom + floatingGap,
                    child: Center(
                      child: _Tabs(
                        selected: _tab,
                        // The tab already open goes back to its list, as a
                        // phone's tabs do
                        onPick: (i) => i == _tab && _lineOpen
                            ? _closeRoute()
                            : _pickTab(i),
                      ),
                    ),
                  ),
                if (_tab == _mapTab &&
                    _stop == null &&
                    _place == null &&
                    _following == null &&
                    _vehicleTracking.veh == null)
                  Positioned(
                    left: floatingGap,
                    right: floatingGap,
                    bottom: floatingBottom(context),
                    child: _SearchPill(onSearch: _search),
                  ),
                Positioned(
                  left: floatingGap,
                  right: floatingGap,
                  top: floatingTop(context),
                  child: QuietBanner(live: live),
                ),
                if (widget.api.searchMode == SearchMode.private &&
                    _style == null)
                  Positioned(
                    left: floatingGap,
                    right: floatingGap,
                    top: floatingTop(context) + topBarHeight + floatingGap,
                    child: Center(
                      child: _PrivateNote(
                        label: txt.downloadMap(_packMb ?? txt.mapAboutSize),
                        busy: _packBusy,
                        got: _packGot,
                        total: _packTotal,
                        onDownload: () => unawaited(_downloadPack()),
                        live: live,
                      ),
                    ),
                  ),
                _Status(
                  live: live,
                  offline:
                      _offlineReady &&
                      _followed != null &&
                      live.connection == Connection.offline,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _mapPage(Catalog catalog, Live live) {
    return MapTab(
      api: widget.api,
      map: _map,
      onMapReady: _onMapReady,
      style: _style,
      hasNoBasemap: _hasNoBasemap,
      traffic: _traffic,
      catalog: catalog,
      live: live,
      stops: _drawn,
      faint: _faint,
      stopsAlways: _lineOpen,
      selected: _stop,
      theme: _theme,
      here: _here,
      onLocate: _following != null ? _tracking.start : null,
      onLayers: _openLayers,
      layered: _allLines || _traffic,
      card: _stopCard(catalog, live) ?? _followCard(catalog, live),
      covered: _buttonsCovered,
      searchPill:
          _tab == _mapTab &&
          _stop == null &&
          _place == null &&
          _following == null &&
          _vehicleTracking.veh == null,
      // A note about the map, so on its tab only: under a panel it was a
      // target nobody could see
      empty:
          _tab == _mapTab &&
          _shown.isEmpty &&
          _place == null &&
          _following == null,
      marks: [
        if (_planning && _from != null) (at: _from!, label: 'A'),
        if (_planning && _to != null) (at: _to!, label: 'B'),
        if (_place != null && !_planning) (at: _place!, label: _placeMark),
      ],
      journey: _onMap,
      walking: _walkingNow,
      journeyNow: _following != null && !_planning && !_lineOpen
          ? () => _onMap
          : null,
      lowFloor: _lowFloor,
      pins: _pins,
      places: _sets?.places ?? const [],
      shapes: _shapes,
      lines: _lines,
      arrowed: _lineOpen ? _route : null,
      onTap: _tap,
      onHold: _hold,
    );
  }

  /// Offstage rather than gone, so the follower keeps what it has seen
  Widget? _followCard(Catalog catalog, Live live) {
    return _following == null
        ? null
        : Offstage(
            offstage: _planning,
            child: Padding(
              padding: const EdgeInsets.only(top: floatingGap),
              child: FollowCard(
                catalog: catalog,
                journey: _following!,
                live: live,
                here: _here,
                walkSpeed: _followSpeed,
                hurrySpeed: widget.api.hurrySpeed,
                stage: _followed!.stage,
                away: _followAway,
                onMoved: _moved,
                onProgress: (progress, acceptedAt) {
                  _progressNow = progress;
                  if (acceptedAt != null) _acceptedAt = acceptedAt;
                  final was = _reached?.$1 == _following
                      ? _reached?.$2.stage
                      : null;
                  final stage = progress.stage;
                  // A walk is drawn from the fix, so again on every one; any
                  // other stage only once it is reached
                  if (stage.kind != StageKind.walk && was == stage) return;
                  setState(() => _reached = (_following!, progress));
                  if (_refreshMissed) {
                    _refreshMissed = false;
                    unawaited(_refreshRoute());
                  }
                },
                onSearch: _searchAgain,
                onRebuild: _searchAgain,
                onCaught: (caught) {
                  _caught = caught;
                  if (caught.kind == CatchKind.missed) _refreshMissed = true;
                },
                updatedAt: _updatedAt,
                onEnd: _endFollow,
              ),
            ),
          );
  }

  Widget _planner(Catalog catalog) {
    return Positioned(
      left: floatingGap,
      right: _plannerOverButtons
          ? floatingGap
          : floatingGap * 2 + kMinInteractiveDimension,
      bottom: floatingBottom(context),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * _panelShare,
        ),
        // Kept while another tab is up, so what it found, the option open and
        // the pace chosen are there when the Journey tab is back
        child: Visibility(
          visible: _planning,
          maintainState: true,
          child: ExcludeFocus(
            excluding: !_planning,
            child: JourneyPanel(
              key: _plannerKey,
              here: _here,
              inSight: _planning,
              following: _following,
              followingLive: _followingLive,
              api: widget.api,
              planner: _finder,
              catalog: catalog,
              from: _from,
              aboard: _aboard,
              to: _to,
              picking: _picking,
              onPick: (which) => setState(() => _picking = which),
              folded: _folded,
              onFold: (folded) => setState(() => _folded = folded),
              onSwap: () {
                setState(() {
                  if (_aboard != null) return;
                  final was = _from;
                  _from = _to;
                  _to = was;
                });
                unawaited(widget.api.setPlannerEnds(_from, _to));
              },
              onHere: _hereFor,
              onStop: (stop) => _openStop(stop, fly: true),
              onLine: _openRoute,
              places: _sets?.places ?? const [],
              pinned: _pins,
              onPinStop: (i) => unawaited(_pin(i)),
              named: {
                ..._named,
                for (final MapEntry(key: at, value: t) in _hereAt.entries)
                  at: txt.hereAt(clockTime(t)),
              },
              onPlace: (end, at) => setState(() => _at(end, at)),
              onSave: _savePlace,
              onShow: (journey) {
                setState(() => _journey = journey);
                // A search landing while another tab is up must not move its map
                if (journey != null && _planning) {
                  _frameAbove(
                    _plannerKey,
                    journey.extent(catalog),
                    isWanted: () => _journey == journey,
                  );
                }
                _push();
              },
              onFound: (options) {
                // A search landing while another tab is up must not move its
                // map; one picked meanwhile is framed on its own
                if (!_planning) return;
                _frameAbove(_plannerKey, [
                  for (final o in options) ...o.extent(catalog),
                  ?_from,
                  ?_to,
                ], isWanted: () => _journey == null && _planning);
              },
              onFollow: _follow,
              ask: _ask,
              onAsked: () => setState(() => _ask = false),
            ),
          ),
        ),
      ),
    );
  }

  void _pickTab(int i) {
    setState(() {
      _tab = i;
      if (!_planning) _leavePlanner();
    });
    _push();
  }

  /// Drops what the planner held for the map. The option picked stays with the
  /// panel's results: the map draws it only while planning
  void _leavePlanner() {
    _aboard = null;
    _picking = null;
    _folded = false;
  }

  /// Back to the map from a page that hides it; the planner and an open line
  /// already show it
  void _uncover() {
    if (_covered) _tab = _mapTab;
  }

  /// The routes, in a panel over the map as the planner's is, across the
  /// width and up from the tab bar. Kept while another tab is up, so its
  /// filters are there when the Lines tab is back
  Widget _linesPanel(Catalog catalog) => Positioned(
    left: floatingGap,
    right: floatingGap,
    bottom: floatingBottom(context),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * _panelShare,
      ),
      child: Visibility(
        visible: _linesBrowsed,
        maintainState: true,
        child: ExcludeFocus(
          excluding: !_linesBrowsed,
          child: _linesPage(catalog),
        ),
      ),
    ),
  );

  /// The Mine tab, a panel over the map as the Lines tab's and the web's,
  /// kept while another tab is up so its section is there when Mine is back
  Widget _minePanel(Catalog catalog, Live live) => Positioned(
    left: floatingGap,
    right: floatingGap,
    bottom: floatingBottom(context),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * _panelShare,
      ),
      child: Visibility(
        visible: _tab == _mineTab,
        maintainState: true,
        child: ExcludeFocus(
          excluding: _tab != _mineTab,
          child: MineTab(
            catalog: catalog,
            live: live,
            pins: _pins,
            onPins: _savePins,
            onStop: (stop) {
              setState(_uncover);
              _openStop(stop, fly: true);
            },
            watching: _routes,
            onWatch: _toggleRoute,
            onLine: _openRoute,
            places: _sets?.places ?? const [],
            onPlaces: _places,
            onPlace: (place) => _openPlace(place.name, place.at),
            sets: _sets,
            onActivate: _activateSet,
            onRename: (set, name) => _changeSets(
              () => _local
                  ? widget.api.updateLocalSet(
                      set.id,
                      name,
                      set.routes,
                      user: widget.username,
                    )
                  : widget.api.updateSet(set.id, name, set.routes),
            ),
            onDelete: (set) => _changeSets(
              () => _local
                  ? widget.api.deleteLocalSet(set.id, user: widget.username)
                  : widget.api.deleteSet(set.id),
            ),
            username: widget.username,
            onAccount: _openAccount,
          ),
        ),
      ),
    ),
  );

  Widget _linesPage(Catalog catalog) => LinesTab(
    api: widget.api,
    username: widget.username,
    catalog: catalog,
    sets: _sets,
    local: _local,
    picked: _routes,
    onToggle: _toggleRoute,
    onActivated: _watchOnly,
    onSets: (sets) => setState(() => _sets = sets),
    onOpen: _openRoute,
    recent: _recent,
    here: _here,
  );

  Widget _line(Catalog catalog, Live live) => Positioned(
    left: floatingGap,
    // Folded, the map buttons keep their column beside it, as beside the
    // folded planner
    right: _lineFolded
        ? floatingGap * 2 + kMinInteractiveDimension
        : floatingGap,
    top: floatingTop(context),
    bottom: floatingBottom(context),
    child: Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * _panelShare,
        ),
        child: LinePanel(
          key: _lineKey,
          catalog: catalog,
          live: live,
          route: _route!,
          ways: _ways,
          way: _way,
          onWay: (way) {
            setState(() => _way = way);
            _watch();
          },
          departures: widget.api.departures,
          onStop: (stop) => _openStop(stop, fly: true),
          onBack: _closeRoute,
          folded: _lineFolded,
          onFold: (folded) => setState(() => _lineFolded = folded),
        ),
      ),
    ),
  );
}

/// The search pill, just above the tab bar where the thumb is: the map's first
/// action, hidden while a card or a follow in its place is open
class _SearchPill extends StatelessWidget {
  const _SearchPill({required this.onSearch});

  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) => Floating(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onSearch,
      child: SizedBox(
        height: topBarHeight,
        child: Row(
          children: [
            const SizedBox(width: 14),
            const Icon(Icons.search, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                txt.findStop,
                overflow: TextOverflow.ellipsis,
                style: material.Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: Colors.white54),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.selected, required this.onPick});

  final int selected;
  final void Function(int index) onPick;

  @override
  Widget build(BuildContext context) {
    final tabs = [
      (Icons.map_outlined, txt.map),
      (Icons.timeline_outlined, txt.lines),
      (Icons.directions_outlined, txt.plan),
      (Icons.person_outline, txt.mine),
    ];
    return Floating(
      elevation: 4,
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: tabBarHeight,
        // All four keep their labels, at a tighter padding: an icon line of
        // bare glyphs leaves a first-time rider guessing which is which
        child: LayoutBuilder(
          builder: (context, room) {
            // A label too wide beside its icon, at the rider's text size,
            // goes under it on every tab, so the four stay alike
            final stacked = tabs.any(
              (tab) =>
                  _Tab.besideWidth(context, tab.$2) >
                  room.maxWidth / tabs.length,
            );
            return Row(
              mainAxisSize: MainAxisSize.min,
              // Stretch: a fill only as tall as its label reads as a highlight
              // rather than a button
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, (icon, label)) in tabs.indexed)
                  Expanded(
                    child: _Tab(
                      icon: icon,
                      label: label,
                      bare: false,
                      stacked: stacked,
                      on: i == selected,
                      onTap: () => onPick(i),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.icon,
    required this.label,
    required this.on,
    required this.onTap,
    this.bare = false,
    this.stacked = false,
  });

  final IconData icon;
  final String label;

  /// Shows the label only as a tooltip.
  final bool bare;

  /// Puts the label under the icon rather than beside it.
  final bool stacked;
  final bool on;
  final VoidCallback onTap;

  /// One weight either way: a heavier label is wider and would shift the
  /// other tabs.
  static const _labelStyle = TextStyle(fontWeight: FontWeight.w600);

  /// The width a tab needs for [label] beside its icon: the 4 px inset and
  /// 6 px padding each side, the icon, its gap and the label as drawn.
  static double besideWidth(BuildContext context, String label) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: DefaultTextStyle.of(context).style.merge(_labelStyle),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return 2 * 4 + 2 * 6 + 18 + 4 + width;
  }

  @override
  Widget build(BuildContext context) {
    final colour = on ? accent : Colors.white70;
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _labelStyle.copyWith(color: colour),
    );
    final glyph = Icon(icon, size: 18, color: colour);
    // The highlight fills the whole tab, a 4 px inset from its neighbours and
    // the bar's edge: one the size of its label is too small to find
    final tab = InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: on ? accent.withValues(alpha: 0.18) : null,
            borderRadius: BorderRadius.circular(tabBarHeight),
          ),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: bare
                  ? glyph
                  : stacked
                  // Shrunk only past what the bar's height holds
                  ? FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [glyph, text],
                      ),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        glyph,
                        const SizedBox(width: 4),
                        Flexible(child: text),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
    return bare ? Tooltip(message: label, child: tab) : tab;
  }
}

/// What floats over the map while private mode is on without its pack yet:
/// the promise that planning stays on this device, and the pack to download
/// once - with its progress while it is on its way.
class _PrivateNote extends StatelessWidget {
  const _PrivateNote({
    required this.label,
    required this.busy,
    required this.got,
    required this.total,
    required this.onDownload,
    required this.live,
  });

  /// "Download map (16.0 MB)", or with "about 16 MB" where the length is not
  /// known yet.
  final String label;
  final bool busy;

  /// Bytes got so far, of [total] where the server sent a length.
  final int got;
  final int? total;
  final VoidCallback onDownload;

  /// Its snapshot's epoch is read for the "Live as of" line below the chip.
  final Live live;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Floating(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(txt.privateChip),
              AnimatedBuilder(
                animation: live,
                builder: (context, _) => live.snapshotEpoch == null
                    ? const SizedBox.shrink()
                    : Text(
                        txt.liveAsOf(clockTime(live.snapshotEpoch!)),
                        style: material.Theme.of(context).textTheme.labelSmall,
                      ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 4),
      Floating(
        child: busy
            ? Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${(got / 1048576).toStringAsFixed(1)} MB'
                      '${total == null ? '' : ' / ${(total! / 1048576).toStringAsFixed(1)} MB'}',
                      style: material.Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ),
              )
            : TextButton(onPressed: onDownload, child: Text(label)),
      ),
    ],
  );
}

/// A hairline along the top edge, red while the socket is away, saying the
/// times are the timetable's when a journey is followed with an offline city
/// held.
class _Status extends StatelessWidget {
  const _Status({required this.live, required this.offline});

  final Live live;
  final bool offline;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: live,
    builder: (context, _) => live.connection == Connection.live
        ? const SizedBox.shrink()
        : Align(
            alignment: Alignment.topCenter,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(
                  minHeight: 2,
                  color: material.Theme.of(context).colorScheme.error,
                ),
                if (offline)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      txt.offlineLabel,
                      style: material.Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
              ],
            ),
          ),
  );
}

class _Failed extends StatelessWidget {
  const _Failed({required this.text, required this.onRetry});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('CommuterLviv')),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text),
            const SizedBox(height: 12),
            FilledButton.tonal(onPressed: onRetry, child: Text(txt.tryAgain)),
          ],
        ),
      ),
    );
  }
}
