/// Saved places and stops by name, scanned on every keystroke, and addresses
/// and shops from the service a quarter of a second after the typing stops.
/// Saved places come first, as the ones meant most often, then stops: they are
/// the thing the app is for, and both are already in hand. With nothing typed,
/// it offers the stops nearest the phone.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import 'api.dart';
import 'here.dart';
import 'match.dart';
import 'models.dart';
import 'searched.dart';
import 'route_badge.dart';
import 'sheets.dart' show askPlaceName;
import 'strings.dart';

/// How long the typing has to stop before the service is asked.
const searchDebounce = Duration(milliseconds: 250);

/// Metres: past this the phone is not near a stop, and likely not in the city.
const nearM = 2000.0;

/// How many of the nearest stops are listed.
const nearCount = 8;

/// The stops within [nearM] of [at], nearest first, each with its metres.
List<(int, double)> nearest(Catalog catalog, LatLng at) {
  const distance = Distance();
  final stops = catalog.stops;
  final near = [
    for (var i = 0; i < stops.length; i++)
      if (distance(at, LatLng(stops[i].lat, stops[i].lon)) case final m
          when m <= nearM)
        (i, m),
  ]..sort((a, b) => a.$2.compareTo(b.$2));
  return near.take(nearCount).toList();
}

/// What the search came back with: a stop in the catalog, or a point on it.
sealed class Hit {
  const Hit();
}

class StopHit extends Hit {
  const StopHit(this.stop);

  final int stop;
}

class PlaceHit extends Hit {
  const PlaceHit(this.at, this.name, {this.where = ''});

  final LatLng at;
  final String name;

  /// The line under a place found by name; none for a saved one
  final String where;
}

class StopSearch extends SearchDelegate<Hit?> {
  StopSearch({
    required this.api,
    required this.catalog,
    required this.places,
    required this.onSave,
    this.pinned = const [],
    this.onPinStop,
    this.idle,
    this.here,
    this.around,
  }) : super(searchFieldLabel: txt.findStop) {
    _pinnedLive.value = List.of(pinned);
  }

  final Api api;
  final Catalog catalog;
  final List<Place> places;
  final void Function(String name, LatLng at) onSave;

  /// Stops pinned already: a stop row's star pins it, as the stop card's pin
  /// does, instead of saving the stop as a place without its departures
  final List<int> pinned;
  final void Function(int stop)? onPinStop;

  /// The pins as this search route shows them, kept live: the route retains
  /// the delegate, so a tap must rebuild its own rows rather than wait for
  /// the caller's list to change underneath it
  final _pinnedLive = ValueNotifier<List<int>>(const []);

  void _togglePin(int stop) {
    final next = List.of(_pinnedLive.value);
    next.contains(stop) ? next.remove(stop) : next.add(stop);
    _pinnedLive.value = next;
    onPinStop?.call(stop);
  }

  /// What an empty query shows, given a way to close the search with nothing
  final Widget Function(BuildContext context, VoidCallback done)? idle;

  /// Where the phone is, for the stops near it, when [idle] is not shown
  final Here? here;

  /// A point held on the map, whose stops an empty query lists instead
  final LatLng? around;

  /// The default paints the bar grey whatever the app's theme says
  @override
  ThemeData appBarTheme(BuildContext context) => super
      .appBarTheme(context)
      .copyWith(appBarTheme: Theme.of(context).appBarTheme);

  @override
  List<Widget> buildActions(BuildContext context) => [
    if (query.isNotEmpty)
      IconButton(
        onPressed: () => query = '',
        icon: const Icon(Icons.clear),
        tooltip: txt.clear,
      ),
  ];

  @override
  Widget buildLeading(BuildContext context) => IconButton(
    onPressed: () => close(context, null),
    icon: const BackButtonIcon(),
    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
  );

  @override
  Widget buildResults(BuildContext context) => buildSuggestions(context);

  @override
  Widget buildSuggestions(BuildContext context) =>
      ValueListenableBuilder<List<int>>(
        valueListenable: _pinnedLive,
        builder: (context, pinnedNow, _) => _suggestions(context, pinnedNow),
      );

  Widget _suggestions(BuildContext context, List<int> pinnedNow) {
    void pick(Hit hit) {
      _remember(hit);
      close(context, hit);
    }

    if (query.trim().isNotEmpty) {
      return _Results(
        api: api,
        catalog: catalog,
        places: places,
        query: query.trim(),
        onPick: pick,
        onSave: onSave,
        pinned: pinnedNow,
        onPinStop: _togglePin,
      );
    }
    if (around case final around?) {
      return _Around(
        near: nearest(catalog, around),
        catalog: catalog,
        onPick: pick,
        onSave: onSave,
        pinned: pinnedNow,
        onPinStop: _togglePin,
        places: places,
      );
    }
    final below = switch ((idle, here)) {
      (final idle?, _) => idle(context, () => close(context, null)),
      (null, final here?) => _Near(
        here: here,
        gpsOnly: api.gpsOnly,
        catalog: catalog,
        onPick: pick,
        onSave: onSave,
        pinned: pinnedNow,
        onPinStop: _togglePin,
      ),
      _ => const SizedBox.shrink(),
    };
    final recent = _recent(context, pick, pinnedNow);
    if (recent.isEmpty) return below;
    // The recent picks head what an empty query offers, at most three rows
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Heading(txt.recentSearches),
        ...recent,
        Expanded(child: below),
      ],
    );
  }

  List<Widget> _recent(
    BuildContext context,
    void Function(Hit hit) pick,
    List<int> pinnedNow,
  ) => [
    for (final s in api.searched)
      if (s.stop == null)
        ListTile(
          leading: const Icon(Icons.history),
          title: Text(s.name!),
          onTap: () => pick(PlaceHit(s.at!, s.name!)),
        )
      // A stop a renewed catalog lacks is left out
      else if (catalog.stopIndex[s.stop] case final i?)
        _stop(
          context,
          catalog,
          i,
          '',
          pick,
          onSave,
          places: places,
          pinned: pinnedNow.contains(i),
          onPin: onPinStop == null ? null : () => _togglePin(i),
        ),
  ];

  /// A stop or a place found by name is kept to offer again; a saved place
  /// is offered as one already.
  void _remember(Hit hit) {
    final kept = switch (hit) {
      StopHit(:final stop) => Searched.stop(catalog.stops[stop].id),
      PlaceHit(:final at, :final name)
          when !places.any((p) => p.name == name) =>
        Searched.place(name, at),
      PlaceHit() => null,
    };
    if (kept != null) unawaited(api.holdSearched(kept));
  }
}

/// Asks what to call [at], proposing [was], and saves it under that name.
Future<void> _saveAs(
  BuildContext context,
  void Function(String name, LatLng at) onSave,
  String was,
  LatLng at,
) async {
  final name = await askPlaceName(context, was: was);
  if (name != null) onSave(name, at);
}

/// The stops nearest the phone. Nothing is asked of it until the row is
/// tapped, unless it is already locating.
class _Near extends StatelessWidget {
  const _Near({
    required this.here,
    required this.gpsOnly,
    required this.catalog,
    required this.onPick,
    required this.onSave,
    this.pinned = const [],
    this.onPinStop,
  });

  final Here here;

  /// Whether asking starts the location GPS-only, on Android.
  final bool gpsOnly;
  final Catalog catalog;
  final void Function(Hit hit) onPick;
  final void Function(String name, LatLng at) onSave;
  final List<int> pinned;
  final void Function(int stop)? onPinStop;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: here,
    builder: (context, _) {
      final at = here.fix?.point;
      if (here.state != Locating.on || at == null) return _ask(context);
      final near = nearest(catalog, at);
      if (near.isEmpty) return _Said(txt.nothingNear);
      return ListView(
        children: [
          _Heading(txt.nearMe),
          for (final (i, m) in near)
            _stop(
              context,
              catalog,
              i,
              txt.metres(m.round()),
              onPick,
              onSave,
              pinned: pinned.contains(i),
              onPin: onPinStop == null ? null : () => onPinStop!(i),
            ),
        ],
      );
    },
  );

  Widget _ask(BuildContext context) {
    final waiting = here.state == Locating.waiting;
    return ListView(
      children: [
        ListTile(
          leading: const Icon(Icons.near_me_outlined),
          title: Text(txt.nearMe),
          subtitle: here.state == Locating.denied ? Text(txt.noLocation) : null,
          trailing: waiting
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
          onTap: waiting ? null : () => unawaited(here.start(gpsOnly: gpsOnly)),
        ),
      ],
    );
  }
}

/// The stops nearest a point held on the map, [near] them first.
class _Around extends StatelessWidget {
  const _Around({
    required this.near,
    required this.catalog,
    required this.onPick,
    required this.onSave,
    this.pinned = const [],
    this.onPinStop,
    required this.places,
  });

  final List<(int, double)> near;
  final Catalog catalog;
  final void Function(Hit hit) onPick;
  final void Function(String name, LatLng at) onSave;
  final List<int> pinned;
  final void Function(int stop)? onPinStop;
  final List<Place> places;

  @override
  Widget build(BuildContext context) => near.isEmpty
      ? _Said(txt.nothingNearHere)
      : ListView(
          children: [
            _Heading(txt.nearHere),
            for (final (i, m) in near)
              _stop(
                context,
                catalog,
                i,
                txt.metres(m.round()),
                onPick,
                onSave,
                places: places,
                pinned: pinned.contains(i),
                onPin: onPinStop == null ? null : () => onPinStop!(i),
              ),
          ],
        );
}

/// A stop row names this many of its routes, so a hub's does not fill the list
const _shownRoutes = 6;

/// Stop [i] as a row, with [under] or the badges of [routes] beneath its name.
Widget _stop(
  BuildContext context,
  Catalog catalog,
  int i,
  String under,
  void Function(Hit hit) onPick,
  void Function(String name, LatLng at) onSave, {
  List<TransitRoute> routes = const [],
  List<Place> places = const [],
  bool pinned = false,
  VoidCallback? onPin,
}) {
  final s = catalog.stops[i];
  final at = LatLng(s.lat, s.lon);
  return _Row(
    icon: Icons.directions_bus_outlined,
    title: s.name,
    under: under,
    routes: routes,
    saved: places.any((p) => p.isAt(at)),
    pinned: pinned,
    onPin: onPin,
    onTap: () => onPick(StopHit(i)),
    onSave: () => _saveAs(context, onSave, s.name, at),
  );
}

class _Results extends StatefulWidget {
  const _Results({
    required this.api,
    required this.catalog,
    required this.places,
    required this.query,
    required this.onPick,
    required this.onSave,
    this.pinned = const [],
    this.onPinStop,
  });

  final Api api;
  final Catalog catalog;
  final List<Place> places;
  final String query;
  final void Function(Hit hit) onPick;
  final void Function(String name, LatLng at) onSave;
  final List<int> pinned;
  final void Function(int stop)? onPinStop;

  @override
  State<_Results> createState() => _ResultsState();
}

class _ResultsState extends State<_Results> {
  late final _names = [for (final s in widget.catalog.stops) words(s.name)];
  List<Found> _found = const [];
  bool _busy = false;
  bool _failed = false;
  Timer? _timer;

  @override
  void didUpdateWidget(_Results old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query) _restart();
  }

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _restart() {
    _timer?.cancel();
    setState(() {
      _found = const [];
      _failed = false;
      _busy = _asked;
    });
    if (_busy) _timer = Timer(searchDebounce, () => unawaited(_ask()));
  }

  Future<void> _ask() async {
    final asked = widget.query;
    try {
      final got = await widget.api.find(asked);
      if (mounted && asked == widget.query) {
        setState(() {
          _found = got;
          _busy = false;
        });
      }
    } on Exception {
      if (mounted && asked == widget.query) {
        setState(() {
          _failed = true;
          _busy = false;
        });
      }
    }
  }

  Future<void> _save(String was, LatLng at) =>
      _saveAs(context, widget.onSave, was, at);

  bool get _asked => widget.query.length >= minTyped;

  @override
  Widget build(BuildContext context) {
    final query = words(widget.query);
    if (query.isEmpty) return const SizedBox.shrink();
    final catalog = widget.catalog;
    final scored = [
      for (var i = 0; i < _names.length; i++)
        if (score(query, _names[i]) case final s when s > 0) (s, i),
    ];
    // Shorter names first among equals: "Ринок" before "Ринок Шувар"
    scored.sort(
      (a, b) => a.$1 != b.$1
          ? b.$1 - a.$1
          : catalog.stops[a.$2].name.length - catalog.stops[b.$2].name.length,
    );
    final stops = [for (final (_, i) in scored) i];
    final mine = matching(widget.places, widget.query);
    final rows = <Object>[
      if (mine.isNotEmpty) txt.places,
      ...mine,
      if (stops.isNotEmpty) txt.foundStops,
      ...stops,
      if (_found.isNotEmpty) txt.foundPlaces,
      ..._found,
    ];
    return Column(
      children: [
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        // No stop matched is said first, with a failed place search under
        // it: the failure alone would read as "no such stop" when it is only
        // the places service that is down. Only once the place search has
        // answered or failed, as places may yet come
        if (_asked && !_busy && rows.isEmpty)
          _Said(_failed ? txt.noStopFound : txt.nothingFound),
        if (!_asked && !_busy && rows.isEmpty) _Said(txt.searchHint),
        if (_failed) _Said(txt.noSearch),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final row = rows[i];
              if (row is String) return _Heading(row);
              if (row is int) {
                return _stop(
                  context,
                  catalog,
                  row,
                  '',
                  widget.onPick,
                  widget.onSave,
                  places: widget.places,
                  pinned: widget.pinned.contains(row),
                  onPin: widget.onPinStop == null
                      ? null
                      : () => widget.onPinStop!(row),
                  routes: [
                    for (final r in catalog.stops[row].routes.take(
                      _shownRoutes,
                    ))
                      catalog.routes[r],
                  ],
                );
              }
              if (row is Place) {
                return _Row(
                  icon: Icons.star,
                  title: row.name,
                  under: '',
                  onTap: () => widget.onPick(PlaceHit(row.at, row.name)),
                );
              }
              final p = row as Found;
              return _Row(
                icon: Icons.place_outlined,
                title: p.name,
                under: p.where,
                onTap: () =>
                    widget.onPick(PlaceHit(p.at, p.name, where: p.where)),
                onSave: () => _save(p.name, p.at),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// A section's title above its rows.
class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(text, style: Theme.of(context).textTheme.labelLarge),
  );
}

/// A line of small print in place of rows.
class _Said extends StatelessWidget {
  const _Said(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(12),
    child: Text(text, style: Theme.of(context).textTheme.bodySmall),
  );
}

const _badgeGap = 4.0;

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    required this.under,
    required this.onTap,
    this.onSave,
    this.saved = false,
    this.onPin,
    this.pinned = false,
    this.routes = const [],
  });

  final IconData icon;
  final String title;
  final String under;
  final VoidCallback onTap;

  /// Shown as badges in place of [under]
  final List<TransitRoute> routes;

  /// Null for a place already saved
  final VoidCallback? onSave;

  /// Already saved as a place: the star stands filled, not as a button
  final bool saved;

  /// Pins or unpins a stop, in place of saving it as a place
  final VoidCallback? onPin;
  final bool pinned;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(title, overflow: TextOverflow.ellipsis),
    subtitle: routes.isNotEmpty
        ? Padding(
            padding: const EdgeInsets.only(top: _badgeGap),
            child: Wrap(
              spacing: _badgeGap,
              runSpacing: _badgeGap,
              children: [
                for (final r in routes) RouteBadge(route: r, fontSize: 10),
              ],
            ),
          )
        : under.isEmpty
        ? null
        : Text(under, overflow: TextOverflow.ellipsis),
    onTap: onTap,
    trailing: onPin != null
        ? IconButton(
            icon: Icon(
              pinned ? Icons.push_pin : Icons.push_pin_outlined,
              color: pinned ? Theme.of(context).colorScheme.primary : null,
            ),
            tooltip: pinned ? txt.unpin : txt.pin,
            onPressed: onPin,
          )
        : onSave == null
        ? null
        : saved
        ? Icon(Icons.star, color: Theme.of(context).colorScheme.primary)
        : IconButton(
            icon: const Icon(Icons.star_outline),
            tooltip: txt.savePlace,
            onPressed: onSave,
          ),
  );
}
