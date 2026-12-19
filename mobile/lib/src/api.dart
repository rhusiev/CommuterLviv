/// Talking to `commuterlviv serve`. The service authenticates as a browser
/// does, so this is a cookie jar, an `Origin` header and a CSRF echo.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'map_theme.dart';
import 'models.dart';
import 'searched.dart';
import 'strings.dart';

/// Must be listed in the server's `COMMUTERLVIV_ORIGINS`.
const appOrigin = 'app://commuterlviv';

/// The server's default model epoch: what it predicts changes no faster, so
/// what is polled is asked for again on it
const epoch = Duration(seconds: 60);

/// What this device may ask of the server. [online] sends every request the
/// app has always sent. [private] sends only versioned city data and the
/// account itself: no fix, destination, journey, saved place or report.
enum SearchMode {
  online,
  private;

  static SearchMode named(String? name) =>
      values.asNameMap()[name] ?? SearchMode.online;
}

/// A request [SearchMode.private] refuses, raised before anything is sent.
class PrivateRequest implements Exception {
  PrivateRequest(this.method, this.path);

  final String method;
  final String path;

  @override
  String toString() => 'private mode does not send $method $path';
}

/// Overridden for development with
/// `--dart-define=COMMUTERLVIV_BASE=http://10.0.2.2:8099`, the host machine as
/// the Android emulator sees it.
const defaultBase = String.fromEnvironment(
  'COMMUTERLVIV_BASE',
  defaultValue: 'https://commuterlviv.r1a.nl',
);

class ApiError implements Exception {
  ApiError(this.message, this.status, {this.preparing = false});

  final String message;
  final int status;

  /// The planner is on its way, not missing.
  final bool preparing;

  bool get unauthorised => status == 401;

  @override
  String toString() => message;
}

class Api {
  Api._(this._prefs, this._base, this._cookies, this._mode);

  static const _baseKey = 'commuterlviv.base';
  static const _accountsKey = 'commuterlviv.accounts';
  static const _jarKey = 'commuterlviv.cookies';
  static const _catalogKey = 'commuterlviv.catalog';
  static const _shapesKey = 'commuterlviv.shapes';
  static const _streetsKey = 'commuterlviv.streets';

  /// The jar is a credential, so it lives in the Keystore rather than in prefs.
  static const _safe = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static Future<Api> open() async {
    final prefs = await SharedPreferences.getInstance();
    final stale = prefs.getString(_jarKey);
    if (stale != null) {
      await _safe.write(key: _jarKey, value: stale);
      await prefs.remove(_jarKey);
    }
    final jar = await _safe.read(key: _jarKey);
    final api = Api._(
      prefs,
      prefs.getString(_baseKey) ?? defaultBase,
      jar == null
          ? <String, String>{}
          : (jsonDecode(jar) as Map<String, dynamic>).cast<String, String>(),
      SearchMode.named(prefs.getString('commuterlviv.searchMode')),
    );
    // The last answer stands in while offline, so a guest whose city is held
    // still opens: a cached city means a start that heard this once.
    api._accounts = prefs.getBool(_accountsKey) ?? true;
    return api;
  }

  final SharedPreferences _prefs;
  final HttpClient _http = HttpClient();
  final Map<String, String> _cookies;
  String _base;
  SearchMode _mode;

  String get base => _base;

  /// What this device may ask of the server. Online until a rider chooses
  /// otherwise; the switch that does is S3.
  SearchMode get searchMode => _mode;

  Future<void> setSearchMode(SearchMode mode) async {
    await _keep('searchMode', mode.name);
    _mode = mode;
  }

  /// The paths [SearchMode.private] may send. They carry versioned city data,
  /// the map pack or the account: none carries a fix, a destination, a journey
  /// or a saved place. `/api/live` is the anonymous snapshot S4 adds and
  /// `/api/tiles/pack` the whole map S3 downloads once.
  static const privateReads = {
    '/api/health',
    '/api/me',
    '/api/catalog',
    '/api/shapes',
    '/api/traffic/streets',
    '/api/offline',
    '/api/live',
    '/api/tiles/pack',
  };

  /// Account actions that carry no rider data, so a private download can
  /// still sign in on a server with mandatory accounts.
  static const privateWrites = {
    '/api/login',
    '/api/logout',
    '/api/register',
    '/api/password',
  };

  /// Whether [method] [path] may leave the device in [mode]. The one place
  /// private mode is decided for JSON requests; every call to [_send] passes
  /// through it. The basemap's tiles and styles bypass it today, which is why
  /// private mode hides the layer until S3's pack gives it a local source.
  static bool allows(SearchMode mode, String method, String path) {
    if (mode == SearchMode.online) return true;
    final at = Uri.parse(path).path;
    if (method == 'GET' || method == 'HEAD') {
      return privateReads.contains(at);
    }
    return privateWrites.contains(at) || at.startsWith('/api/register/');
  }

  /// What to tell the user about [e], thrown by a call to this server: its own
  /// message, or that it could not be reached.
  String failure(Object e) => switch (e) {
    ApiError() => e.message,
    PrivateRequest() => txt.privateNoCity,
    _ => txt.unreachable(_base),
  };

  /// Drops everything held for the old server. False when the address did not change.
  Future<bool> setBase(String value) async {
    final trimmed = value.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed == _base) return false;
    _base = trimmed;
    _cookies.clear();
    await _prefs.setString(_baseKey, trimmed);
    await _safe.delete(key: _jarKey);
    // Another server may ask for an account: the last answer was this one's.
    await _prefs.remove(_accountsKey);
    _accounts = true;
    for (final key in [_catalogKey, _shapesKey, _streetsKey]) {
      await _prefs.remove(key);
      await _prefs.remove('$key.tag');
    }
    return true;
  }

  Map<String, String> get socketHeaders => {
    'Origin': appOrigin,
    if (_cookies.isNotEmpty) 'Cookie': _cookieHeader,
  };

  Uri socketUri() {
    if (!allows(_mode, 'GET', '/ws')) {
      throw PrivateRequest('GET', '/ws');
    }
    final u = Uri.parse('$_base/ws');
    return u.replace(scheme: u.scheme == 'https' ? 'wss' : 'ws');
  }

  String get _cookieHeader =>
      _cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');

  /// Secure cookies come back prefixed `__Host-`, so match both names.
  String get _csrf {
    for (final e in _cookies.entries) {
      if (e.key == 'lp_csrf' || e.key == '__Host-lp_csrf') return e.value;
    }
    return '';
  }

  Future<void> _take(HttpClientResponse res) async {
    var touched = false;
    for (final c in res.cookies) {
      // A deletion arrives as the same cookie with an empty value and a past
      // expiry; storing it would resurrect a dead session
      if (c.value.isEmpty || (c.maxAge != null && c.maxAge! <= 0)) {
        touched |= _cookies.remove(c.name) != null;
      } else {
        _cookies[c.name] = c.value;
        touched = true;
      }
    }
    if (touched) await _safe.write(key: _jarKey, value: jsonEncode(_cookies));
  }

  Future<HttpClientResponse> _send(
    String method,
    String path, {
    Object? body,
    Map<String, String> headers = const {},
  }) async {
    if (!allows(_mode, method, path)) {
      throw PrivateRequest(method, path);
    }
    final req = await _http.openUrl(method, Uri.parse('$_base$path'));
    req.headers.set('Origin', appOrigin);
    if (_cookies.isNotEmpty) req.headers.set('Cookie', _cookieHeader);
    if (method != 'GET') req.headers.set('X-CSRF-Token', _csrf);
    headers.forEach(req.headers.set);
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final res = await req.close();
    await _take(res);
    return res;
  }

  Future<dynamic> _call(String method, String path, {Object? body}) async {
    final res = await _send(method, path, body: body);
    final text = await res.transform(utf8.decoder).join();
    final data = text.isEmpty ? null : jsonDecode(text);
    if (res.statusCode >= 400) {
      final message = data is Map && data['error'] is String
          ? data['error'] as String
          : 'The server said ${res.statusCode}';
      throw ApiError(
        message,
        res.statusCode,
        preparing: data is Map && data['preparing'] == true,
      );
    }
    return data;
  }

  Future<Me> me() async =>
      Me.fromJson(await _call('GET', '/api/me') as Map<String, dynamic>);

  Future<void> login(String username, String password, bool remember) => _call(
    'POST',
    '/api/login',
    body: {'username': username, 'password': password, 'remember': remember},
  );

  /// An empty code posts to the codeless route, which only an `open` server accepts.
  Future<void> register(
    String code,
    String username,
    String password,
    bool remember,
  ) => _call(
    'POST',
    code.isEmpty
        ? '/api/register'
        : '/api/register/${Uri.encodeComponent(code)}',
    body: {'username': username, 'password': password, 'remember': remember},
  );

  /// Registration mode: `open`, `code` or `closed`. Also settles the tile
  /// origin, the basemap's generation and whether the city needs an account,
  /// so it must run before the map builds: the tile cache is kept per
  /// generation.
  Future<String> health() async {
    final h = await _call('GET', '/api/health') as Map<String, dynamic>;
    _accounts = h['accounts'] as bool? ?? true;
    await _prefs.setBool(_accountsKey, _accounts);
    final origin = h['tiles'] == true ? '$_base/tiles' : null;
    setTileOrigin(origin);
    // private mode makes no request to the tile host, not even its version;
    // the map comes from the pack S3 adds
    setTileGeneration(
      origin == null || _mode == SearchMode.private
          ? null
          : await _generation(origin),
    );
    return h['registration'] as String? ?? 'code';
  }

  bool _accounts = true;

  /// Whether the server wants an account for city data. False lets a rider
  /// go on as a guest: everything local works, nothing syncs.
  bool get accountsRequired => _accounts;

  /// The basemap's generation where the deployment keeps its own tiles, which
  /// it moves whenever the tiles change. Null where it does not say: the cache
  /// then keeps its unversioned name.
  Future<String?> _generation(String origin) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(Uri.parse('$origin/version'));
      final response = await request.close();
      if (response.statusCode != 200) return null;
      final said = (await response.transform(utf8.decoder).join()).trim();
      return int.tryParse(said) == null ? null : said;
    } on Exception {
      return null;
    } finally {
      client.close();
    }
  }

  Future<void> logout() => _call('POST', '/api/logout');

  /// Signs every other device out, and drops this one's remember-me.
  Future<void> password(String old, String next) =>
      _call('POST', '/api/password', body: {'old': old, 'new': next});

  Future<Sets> sets() async =>
      Sets.fromJson(await _call('GET', '/api/sets') as Map<String, dynamic>);

  Future<RouteSet> createSet(String name, List<String> routes) async =>
      RouteSet.fromJson(
        await _call('POST', '/api/sets', body: {'name': name, 'routes': routes})
            as Map<String, dynamic>,
      );

  Future<RouteSet> updateSet(
    String id,
    String name,
    List<String> routes,
  ) async => RouteSet.fromJson(
    await _call('PUT', '/api/sets/$id', body: {'name': name, 'routes': routes})
        as Map<String, dynamic>,
  );

  Future<void> deleteSet(String id) => _call('DELETE', '/api/sets/$id');

  Future<void> activateSet(String? id) =>
      _call('POST', '/api/sets/active', body: {'id': id});

  Future<VehicleSaid> vehicle(int veh) async => VehicleSaid.fromJson(
    await _call('GET', '/api/vehicle?veh=$veh') as Map<String, dynamic>,
  );

  /// The timetabled departures of [route] from [stop] today, unix seconds,
  /// soonest first.
  Future<List<int>> departures(int route, int stop) async {
    final said = await _call(
      'GET',
      '/api/departures?route=$route&stop=$stop',
    ) as Map<String, dynamic>;
    return [for (final t in said['dep'] as List) t as int];
  }

  /// Door to door, ranked by arrival. Half a second on the server, so ask once
  /// per search. [at] is unix seconds, up to 30 days ahead; null is now.
  /// [speed] is how fast you walk on the level, in km/h, and [hurry] how fast
  /// you would to catch a bus, null for not at all. With [timetable] off, no
  /// ride rests on the timetable alone. [close] also offers ways
  /// another beats only narrowly. [report] is the id to [reportPlan] this
  /// search by, while the server still holds it.
  Future<({List<Journey> options, String? report})> plan(
    LatLng? from,
    LatLng to, {
    Aboard? aboard,
    int? at,
    required double speed,
    double? hurry,
    Set<String> avoid = const {},
    bool close = false,
    bool timetable = true,
  }) async {
    // On board, only the vehicle's id leaves the device
    final origin = aboard != null
        ? 'veh=${aboard.veh}'
        : 'from=${from!.latitude},${from.longitude}';
    final answer = await _call(
      'GET',
      '/api/plan?$origin'
          '&to=${to.latitude},${to.longitude}&speed=$speed'
          '${hurry == null ? '' : '&hurry=$hurry'}'
          '${at == null ? '' : '&at=$at'}'
          '${avoid.isEmpty ? '' : '&avoid=${avoid.join(',')}'}'
          '${close ? '&close=1' : ''}'
          '${timetable ? '' : '&timetable=0'}',
    ) as Map<String, dynamic>;
    return (
      options: [
        for (final j in answer['options'] as List)
          Journey.fromJson(j as Map<String, dynamic>),
      ],
      report: answer['report'] as String?,
    );
  }

  /// Has the search [id] and the live data it ran on kept for a look, with an
  /// optional [note] on what looks wrong.
  Future<void> reportPlan(String id, String note) =>
      _call('POST', '/api/report', body: {'id': id, 'note': note});

  /// The search [id] names with its option [option] taking the [n]-th backup
  /// of its [leg]-th leg, drawn as an option is.
  Future<Journey> backup(String id, int option, int leg, int n) async =>
      Journey.fromJson(
        await _call(
          'GET',
          '/api/backup?report=$id&option=$option&leg=$leg&backup=$n',
        ) as Map<String, dynamic>,
      );

  /// The ETag of the catalog held, which names the city it describes.
  String? get catalogTag => _prefs.getString('$_catalogKey.tag');

  /// Whether a catalog is on disk, even if this session may not refresh it.
  bool get holdsCatalog => _prefs.getString(_catalogKey) != null;

  Future<Catalog> catalog() async => Catalog.fromJson(
    await _held('/api/catalog', _catalogKey, what: 'The catalog'),
  );

  /// Half a megabyte of route geometry, so asked for only when a line is drawn.
  Future<Shapes> shapes() async => Shapes.fromJson(
    await _held('/api/shapes', _shapesKey, what: 'The route lines'),
  );

  /// Which stretch of street each traffic number belongs to; unchanging, so
  /// held on disk like the shapes and read once per run.
  Future<Streets> streets() async => Streets.fromJson(
    await _held('/api/traffic/streets', _streetsKey, what: 'The streets'),
  );

  /// The static city for offline use: timetable, transfers and the digests
  /// they were built from, versioned so the phone swaps it atomically.
  /// [tag] is the held bundle's ETag; a match answers 304 with a null body,
  /// so revalidating costs nothing. The body parses with `OfflineStore`.
  Future<({String? body, String? etag})> offlineBundle(String? tag) async {
    final headers = <String, String>{};
    final held = tag;
    if (held != null) headers['If-None-Match'] = held;
    final res = await _send('GET', '/api/offline', headers: headers);
    if (res.statusCode == 304) {
      await res.drain<void>();
      return (body: null, etag: tag);
    }
    final text = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 400) {
      throw ApiError(
        'The offline city would not load (${res.statusCode})',
        res.statusCode,
      );
    }
    return (body: text, etag: res.headers.value('etag'));
  }

  /// The whole basemap in one file for private mode, as `MapPackStore`
  /// downloads it: every tile, style and sprite in one `GET /api/tiles/pack`.
  /// Streams, so the phone never holds the ~16 MB body; a [tag] the server
  /// still serves answers 304 with an empty body.
  Future<HttpClientResponse> pack(String? tag) => _send(
    'GET',
    '/api/tiles/pack',
    headers: tag == null ? const {} : {'If-None-Match': tag},
  );

  /// The whole city's live data in one public body per epoch: every vehicle
  /// and, per stop, the soonest arrivals (`Snapshot`). No query - the body is
  /// the same for every rider - so [tag] is only the held body's ETag: a body
  /// the server still serves answers 304, read as null, keeping the snapshot
  /// held. Already in [privateReads], so private mode may ask.
  Future<({Uint8List bytes, String? tag})?> liveSnapshot({String? tag}) async {
    final res = await _send(
      'GET',
      '/api/live',
      headers: tag == null ? const {} : {'If-None-Match': tag},
    );
    if (res.statusCode == 304) {
      await res.drain<void>();
      return null;
    }
    final body = await res.fold<List<int>>(
      [],
      (got, chunk) => got..addAll(chunk),
    );
    if (res.statusCode >= 400) {
      final message = _errorText(body, res.statusCode);
      throw ApiError(message, res.statusCode);
    }
    return (bytes: Uint8List.fromList(body), tag: res.headers.value('etag'));
  }

  /// The server's own words from an error [body], or its status.
  String _errorText(List<int> body, int status) {
    try {
      final data = jsonDecode(utf8.decode(body));
      if (data is Map && data['error'] is String) {
        return data['error'] as String;
      }
    } on Exception {
      // Not JSON: the status below is what is said.
    }
    return 'The live snapshot would not load ($status)';
  }

  Future<Traffic> traffic() async => Traffic.fromJson(
    await _call('GET', '/api/traffic') as Map<String, dynamic>,
  );

  /// Addresses and points of interest, from OpenStreetMap through the service.
  Future<List<Found>> find(String q) async {
    final j = await _call(
      'GET',
      '/api/search?q=${Uri.encodeQueryComponent(q)}',
    ) as Map<String, dynamic>;
    return [
      for (final p in j['places'] as List)
        Found.fromJson(p as Map<String, dynamic>),
    ];
  }

  /// Cached on disk under [key], with its ETag under `key.tag`.
  Future<Map<String, dynamic>> _held(
    String path,
    String key, {
    required String what,
  }) async {
    final tag = _prefs.getString('$key.tag');
    final held = _prefs.getString(key);
    final HttpClientResponse res;
    try {
      res = await _send(
        'GET',
        path,
        headers: {if (tag != null && held != null) 'If-None-Match': tag},
      );
    } on Exception catch (e) {
      // Offline, or a private session the server no longer accepts: the held
      // city is still the city, and private mode keeps working from it.
      if (held != null &&
          (_mode == SearchMode.private || e is SocketException)) {
        return jsonDecode(held) as Map<String, dynamic>;
      }
      rethrow;
    }
    if (res.statusCode == 304 && held != null) {
      await res.drain<void>();
      return jsonDecode(held) as Map<String, dynamic>;
    }
    final text = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 400) {
      throw ApiError(
        '$what would not load (${res.statusCode})',
        res.statusCode,
      );
    }
    final fresh = res.headers.value('etag');
    if (fresh != null) {
      await _prefs.setString(key, text);
      await _prefs.setString('$key.tag', fresh);
    }
    return jsonDecode(text) as Map<String, dynamic>;
  }

  /// The setting kept under `commuterlviv.[name]`, or [fallback] where none
  /// is or it is not a [T] that passes [ok].
  T _setting<T>(String name, T fallback, [bool Function(T)? ok]) =>
      switch (_prefs.get('commuterlviv.$name')) {
        final T v when ok?.call(v) ?? true => v,
        _ => fallback,
      };

  Future<void> _keep(String name, Object value) {
    final key = 'commuterlviv.$name';
    return switch (value) {
      final bool v => _prefs.setBool(key, v),
      final double v => _prefs.setDouble(key, v),
      final String v => _prefs.setString(key, v),
      _ => throw ArgumentError.value(value, name),
    };
  }

  String? get mapTheme => _setting<String?>('theme', null);

  Future<void> setMapTheme(String id) => _keep('theme', id);

  bool get showTraffic => _setting('traffic', false);

  Future<void> setShowTraffic(bool on) => _keep('traffic', on);

  bool get showLines => _setting('lines', false);

  /// On unless turned off, for a phone that stutters under it
  bool get blur => _setting('blur', true);

  /// Off unless asked for: marks the vehicles the feed calls low floor
  bool get lowFloor => _setting('lowFloor', false);

  /// Whether rides may rest on the timetable alone. On unless turned off:
  /// offered rides then rest only on vehicles being tracked.
  bool get useTimetable => _setting('timetable', true);

  Future<void> setUseTimetable(bool on) => _keep('timetable', on);

  /// The planner ends held over a restart, as the web holds them: a language
  /// switch or a closed app must not empty a journey being planned
  LatLng? get plannerFrom => _endPair('endFrom');

  LatLng? get plannerTo => _endPair('endTo');

  LatLng? _endPair(String name) {
    final lat = _prefs.getDouble('commuterlviv.$name.lat');
    final lon = _prefs.getDouble('commuterlviv.$name.lon');
    return lat == null || lon == null ? null : LatLng(lat, lon);
  }

  Future<void> setPlannerEnds(LatLng? from, LatLng? to) =>
      Future.wait([_endPairSet('endFrom', from), _endPairSet('endTo', to)]);

  Future<void> _endPairSet(String name, LatLng? at) {
    final latKey = 'commuterlviv.$name.lat';
    final lonKey = 'commuterlviv.$name.lon';
    return at == null
        ? Future.wait([_prefs.remove(latKey), _prefs.remove(lonKey)])
        : Future.wait([
            _prefs.setDouble(latKey, at.latitude),
            _prefs.setDouble(lonKey, at.longitude),
          ]);
  }

  /// The leave time held over a restart, unix seconds; null is now. One
  /// already past is cleared and reads as null: the service rejects a
  /// stale leave time, and the rider would otherwise search into that error
  int? get leaveAt {
    final at = _prefs.getInt('commuterlviv.leaveAt');
    if (at == null) return null;
    if (at > DateTime.now().millisecondsSinceEpoch ~/ 1000) return at;
    _prefs.remove('commuterlviv.leaveAt');
    return null;
  }

  Future<void> setLeaveAt(int? at) => at == null
      ? _prefs.remove('commuterlviv.leaveAt')
      : _prefs.setInt('commuterlviv.leaveAt', at);

  /// Whether a search also offers ways another beats only narrowly.
  bool get closeOptions => _setting('close', false);

  Future<void> setCloseOptions(bool on) => _keep('close', on);

  Future<void> setLowFloor(bool on) => _keep('lowFloor', on);

  Future<void> setBlur(bool on) => _keep('blur', on);

  Future<void> setShowLines(bool on) => _keep('lines', on);

  /// Whether a private location starts from GPS alone, without the network
  /// provider. On until turned off in private mode, off until turned on
  /// online; Android only, as CoreLocation has no provider choice.
  bool get gpsOnly => _setting('gpsOnly', _mode == SearchMode.private);

  Future<void> setGpsOnly(bool on) => _keep('gpsOnly', on);

  /// Off unless asked for: it keeps location on with the app off the screen
  bool get followAway => _setting('followAway', false);

  Future<void> setFollowAway(bool on) => _keep('followAway', on);

  /// Whether a followed journey is searched again as it goes, so the way and
  /// its times keep up with delays. Off until asked: with it on, the fix leaves
  /// the device while following, which the app otherwise does not do.
  bool get routeRefresh => _setting('refresh', false);

  Future<void> setRouteRefresh(bool on) => _keep('refresh', on);

  /// The journey followed, as `Followed` keeps it; null while none is
  String? get followed => _setting<String?>('following', null);

  Future<void> setFollowed(String? json) => json == null
      ? _prefs.remove('commuterlviv.following')
      : _keep('following', json);

  /// Null means the phone's own, which is what `main` falls back to.
  /// Route ids of the lines opened lately, latest first; on this device only
  List<String> get recentLines =>
      _prefs.getStringList('commuterlviv.recentLines') ?? const [];

  Future<void> setRecentLines(List<String> ids) =>
      _prefs.setStringList('commuterlviv.recentLines', ids);

  /// The route ids the map watched when last left, kept on this device; null
  /// before anything was kept.
  List<String>? get watched => _prefs.getStringList('commuterlviv.watched');

  Future<void> setWatched(List<String> ids) =>
      _prefs.setStringList('commuterlviv.watched', ids);

  /// The last few things picked from a search, latest first
  List<Searched> get searched => [
    for (final raw in _prefs.getStringList('commuterlviv.searched') ?? const [])
      ?Searched.fromJson(raw),
  ];

  /// Keeps [picked] first among [searched], as the list now stands
  Future<List<Searched>> holdSearched(Searched picked) async {
    final next = withPicked(searched, picked);
    await _prefs.setStringList('commuterlviv.searched', [
      for (final s in next) s.toJson(),
    ]);
    return next;
  }

  /// The vehicle types searches leave out; never all of them, which the
  /// service would refuse
  Set<String> get avoid {
    final held = (_prefs.getStringList('commuterlviv.avoid') ?? const [])
        .where(modes.contains)
        .toSet();
    return held.length < modes.length ? held : const {};
  }

  Future<void> setAvoid(Set<String> avoid) =>
      _prefs.setStringList('commuterlviv.avoid', avoid.toList());

  String? get language => _setting<String?>('lang', null);

  Future<void> setLanguage(String code) => _keep('lang', code);

  Prefer get prefer =>
      Prefer.values.asNameMap()[_setting<String?>('prefer', null)] ??
      Prefer.fastest;

  Future<void> setPrefer(Prefer p) => _keep('prefer', p.name);

  /// The walking speed a search starts from, in km/h.
  double get walkSpeed => _setting(
    'walk',
    walkKmh.usual,
    (v) => v >= walkKmh.min && v <= walkKmh.max,
  );

  Future<void> setWalkSpeed(double kmh) => _keep('walk', kmh);

  /// The pace a search hurries to the first stop at, in km/h; null is off.
  double? get hurrySpeed => _setting<double?>(
    'hurry',
    null,
    (v) => v != null && v >= hurryKmh.min && v <= hurryKmh.max,
  );

  Future<void> setHurrySpeed(double? kmh) =>
      kmh == null ? _prefs.remove('commuterlviv.hurry') : _keep('hurry', kmh);

  /// Pinned stops, by feed id, kept server-side so phone and browser agree.
  Future<void> setPins(List<String> stops) =>
      _call('POST', '/api/pins', body: {'pins': stops});

  /// Saved data while a guest or in private mode: the same names and
  /// behaviour as the server's sets, kept as JSON on this device and never
  /// sent anywhere. A guest keeps the legacy [localSetsKey]; each account
  /// gets its own suffix, so two riders on one phone never adopt each
  /// other's lists.
  static const localSetsKey = 'commuterlviv.local.sets';

  static String localSetsKeyFor(String? user) {
    final name = user?.trim();
    return name == null || name.isEmpty
        ? localSetsKey
        : '$localSetsKey.${Uri.encodeComponent(name)}';
  }

  static const _emptySets = Sets(sets: [], active: null, pins: [], places: []);

  /// What the device holds for [user], or for the guest when null; empty
  /// until kept.
  Sets localSets({String? user}) {
    final raw = _prefs.getString(localSetsKeyFor(user));
    if (raw == null) return _emptySets;
    try {
      return Sets.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Exception {
      return _emptySets;
    }
  }

  Future<void> setLocalSets(Sets sets, {String? user}) =>
      _prefs.setString(localSetsKeyFor(user), jsonEncode(sets.toJson()));

  /// Drops one rider's saved lists, such as on sign-out. No user drops the
  /// guest's lists.
  Future<void> clearLocalSets({String? user}) =>
      _prefs.remove(localSetsKeyFor(user));

  Sets _localWith({
    List<RouteSet>? sets,
    String? active,
    bool noActive = false,
    List<String>? pins,
    List<Place>? places,
    String? user,
  }) {
    final held = localSets(user: user);
    return Sets(
      sets: sets ?? held.sets,
      active: noActive ? null : (active ?? held.active),
      pins: pins ?? held.pins,
      places: places ?? held.places,
    );
  }

  /// Keeps [pins] on this device, as `setPins` does on the server.
  Future<void> setLocalPins(List<String> pins, {String? user}) => setLocalSets(
    _localWith(pins: pins, user: user),
    user: user,
  );

  /// Keeps [places] on this device, as `setPlaces` does on the server.
  Future<List<Place>> setLocalPlaces(List<Place> places, {String? user}) async {
    await setLocalSets(
      _localWith(places: places, user: user),
      user: user,
    );
    return places;
  }

  /// Saves [routes] as the set [name] on this device.
  Future<RouteSet> createLocalSet(
    String name,
    List<String> routes, {
    String? user,
  }) async {
    final held = localSets(user: user);
    final made = RouteSet(
      id: 'local-${DateTime.now().microsecondsSinceEpoch}',
      name: name,
      routes: [...routes],
      ord: held.sets.length,
    );
    await setLocalSets(
      _localWith(sets: [...held.sets, made], user: user),
      user: user,
    );
    return made;
  }

  /// Renames the set [id] and keeps [routes] in it, on this device.
  Future<RouteSet> updateLocalSet(
    String id,
    String name,
    List<String> routes, {
    String? user,
  }) async {
    final held = localSets(user: user);
    final made = RouteSet(
      id: id,
      name: name,
      routes: [...routes],
      ord: held.sets.indexWhere((s) => s.id == id),
    );
    await setLocalSets(
      _localWith(
        sets: [for (final s in held.sets) s.id == id ? made : s],
        user: user,
      ),
      user: user,
    );
    return made;
  }

  Future<void> deleteLocalSet(String id, {String? user}) async {
    final held = localSets(user: user);
    final sets = [
      for (final s in held.sets)
        if (s.id != id) s,
    ];
    // An explicit null reads as "keep", so clearing the active set takes
    // the flag.
    if (held.active == id) {
      await setLocalSets(
        _localWith(sets: sets, noActive: true, user: user),
        user: user,
      );
    } else {
      await setLocalSets(
        _localWith(sets: sets, user: user),
        user: user,
      );
    }
  }

  Future<void> activateLocalSet(String? id, {String? user}) => setLocalSets(
    id == null
        ? _localWith(noActive: true, user: user)
        : _localWith(active: id, user: user),
    user: user,
  );

  Future<List<Place>> setPlaces(List<Place> places) async {
    final j = await _call(
      'POST',
      '/api/places',
      body: {
        'places': [for (final p in places) p.toJson()],
      },
    ) as Map<String, dynamic>;
    return [
      for (final p in j['places'] as List)
        Place.fromJson(p as Map<String, dynamic>),
    ];
  }

  /// Pins from before the server kept them, as catalog positions. Read once
  /// per account, then forgotten.
  List<int>? oldPins(String user) {
    final raw = _prefs.getStringList('commuterlviv.pins.$user');
    return raw == null ? null : [for (final s in raw) int.parse(s)];
  }

  Future<void> forgetOldPins(String user) =>
      _prefs.remove('commuterlviv.pins.$user');
}

/// The same routes, in any order
bool _sameRoutes(List<String> a, List<String> b) =>
    a.length == b.length && a.every(b.contains);

/// The server's set-name limit (`MAX_NAME` in live/prefs.py)
const _maxSetName = 40;

/// [name] fitted to the server's limit with [suffix] kept whole, trimmed as
/// the server trims what it stores - a fit landing on a space would store
/// one character shorter and never be recognized again on a retry
String _fitSetName(String name, [String suffix = '']) {
  final keep = _maxSetName - suffix.length;
  return (name.substring(0, name.length < keep ? name.length : keep) + suffix)
      .trim();
}

/// Whether [serverName] is [guestName] or a renamed copy of it the way
/// [guestAdoption] uploads one: fitted to the limit, suffixed on a clash
bool isSetVariant(String serverName, String guestName) {
  for (var n = 1; n <= 99; n++) {
    if (serverName == _fitSetName(guestName, n == 1 ? '' : ' ($n)')) {
      return true;
    }
  }
  return false;
}

/// What signing in adopts from the guest lists kept on this device: pins and
/// places the account does not have (the account's own place of a name wins)
/// and sets it does not already have under the same name and routes. A guest
/// set whose name the account already uses for other routes is renamed
/// ("Work (2)", then "(3)"...): the server rejects every duplicate name, so
/// uploading it as-is would fail the whole adoption and retry forever. Null
/// when the guest lists hold nothing, so nothing is sent and the guest copy
/// is left alone. Adopted lists are uploaded by the caller and the guest
/// copy then dropped, so signing in cannot make them vanish: until then the
/// account's empty lists would stand where the guest's pins visibly were.
({List<String> pins, List<Place> places, List<RouteSet> create})? guestAdoption(
  Sets server,
  Sets guest,
) {
  if (guest.pins.isEmpty && guest.places.isEmpty && guest.sets.isEmpty) {
    return null;
  }
  final taken = {for (final s in server.sets) s.name};
  final create = <RouteSet>[];
  for (final g in guest.sets) {
    // Walk the names this set could be uploaded under, in order: one the
    // server already holds with these routes is this set, adopted on an
    // earlier attempt (retries must not mint "Work (3)", "(4)"...); the
    // first untaken one is its new name.
    String? name;
    for (var n = 1; n <= 99; n++) {
      final cand = _fitSetName(g.name, n == 1 ? '' : ' ($n)');
      final clash = server.sets.where((s) => s.name == cand).firstOrNull;
      if (clash != null && _sameRoutes(clash.routes, g.routes)) break;
      if (clash == null && !taken.contains(cand)) {
        name = cand;
        break;
      }
    }
    if (name == null) continue;
    taken.add(name);
    create.add(RouteSet(id: g.id, name: name, routes: g.routes, ord: g.ord));
  }
  return (
    pins: [
      ...{...server.pins, ...guest.pins},
    ],
    places: [
      ...server.places,
      for (final g in guest.places)
        if (!server.places.any((p) => p.name == g.name)) g,
    ],
    create: create,
  );
}
