/// Saved places and stops by name, scanned on every keystroke, and addresses
/// and shops from the service a quarter of a second after the typing stops.
/// Saved places come first, as the ones meant most often, then stops: they are
/// the thing the app is for, and both are already in hand. With nothing typed,
/// it offers a few saved places, the last picks and the stops nearest the
/// phone; the Saved and Recent toggles list all of their kind instead.
library;

import 'dart:async';
import 'dart:io' show SocketException;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import 'api.dart';
import 'here.dart';
import 'match.dart';
import 'models.dart';
import 'searched.dart';
import 'route_badge.dart';
import 'search_field.dart';
import 'sheets.dart' show askPlaceName;
import 'strings.dart';
import 'theme.dart';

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

/// Opens [search] over the screen, its field at the foot and the map dimmed
/// behind it; the hit it was closed with, or null.
Future<Hit?> searchStops(BuildContext context, StopSearch search) =>
    Navigator.of(context).push<Hit?>(
      PageRouteBuilder(
        // The map stays in sight under the search's own veil
        opaque: false,
        pageBuilder: (_, _, _) => search,
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );

/// How dark the veil over the map is while the search is open: the web's
/// `bg-plate/65`.
const veilAlpha = 0.65;

/// Saved places offered before anything is typed; the Saved toggle lists all.
const savedShown = 3;

/// Stops near the phone offered before anything is typed, once it is located;
/// the Stops near me toggle lists [nearCount].
const nearShown = 3;

/// A toggle that lists every one of its kind, for the typed text to narrow.
enum _Kind { saved, recent }

/// The search page. The field sits at the foot, just above the keyboard,
/// where the pill or the field that opened it was: a field at the top of the
/// screen is out of the thumb's reach. The answers stand in a panel right
/// above it, as tall as they are, over the map dimmed behind. Whatever is read
/// most stands nearest the field: the toggles, the field's own actions, a few
/// saved places, the last picks, and the best match once something is typed.
class StopSearch extends StatefulWidget {
  const StopSearch({
    super.key,
    required this.api,
    required this.catalog,
    required this.places,
    required this.onSave,
    this.pinned = const [],
    this.onPinStop,
    this.actions,
    this.onMap,
    this.hint,
    this.end,
    this.here,
    this.around,
  });

  final Api api;
  final Catalog catalog;
  final List<Place> places;
  final void Function(String name, LatLng at) onSave;

  /// Stops pinned already: a stop row's star pins it, as the stop card's pin
  /// does, instead of saving the stop as a place without its departures
  final List<int> pinned;
  final void Function(int stop)? onPinStop;

  /// Set when the search sets a journey's end: the rows of its own actions,
  /// next to the field before anything is typed, given a way to close the
  /// search with nothing. A row picks an end there, so a stop's has no pin
  final List<Widget> Function(BuildContext context, VoidCallback done)? actions;

  /// The field's hint with no toggle on, in place of "Stop or place": what
  /// a filled end holds while it is changed
  final String? hint;

  /// Which journey end it edits, its word and icon leading the field: the
  /// sheet covers the row that names it
  final ({String label, IconData icon})? end;

  /// Set with [actions]: Choose on the map, the next step offered where
  /// nothing matched what was typed
  final VoidCallback? onMap;

  /// Where the phone is, for the stops near it
  final Here? here;

  /// A point held on the map, whose stops an empty query lists instead
  final LatLng? around;

  @override
  State<StopSearch> createState() => _StopSearchState();
}

class _StopSearchState extends State<StopSearch> {
  final _text = TextEditingController();

  /// The toggle on, if any
  _Kind? _kind;

  /// Whether Stops near me lists every stop near the phone
  bool _near = false;

  /// The pins as this page shows them: a tap changes its own row at once, not
  /// once the caller's list does
  late List<int> _pinned = List.of(widget.pinned);

  bool get _picking => widget.actions != null;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _togglePin(int stop) {
    setState(() {
      _pinned = List.of(_pinned);
      _pinned.contains(stop) ? _pinned.remove(stop) : _pinned.add(stop);
    });
    widget.onPinStop?.call(stop);
  }

  void _pick(Hit hit) {
    _remember(hit);
    Navigator.pop(context, hit);
  }

  void _toggle(_Kind kind) => setState(() {
    _kind = _kind == kind ? null : kind;
    _near = false;
  });

  void _toggleNear() {
    final here = widget.here;
    if (here == null) return;
    setState(() {
      // The text typed stays, for typing on once the stops near are seen
      _near = !_near;
      _kind = null;
    });
    if (_near && here.state != Locating.on && here.state != Locating.waiting) {
      unawaited(here.start(gpsOnly: widget.api.gpsOnly));
    }
  }

  String get _hint => switch (_kind) {
    _Kind.saved => txt.searchSaved,
    _Kind.recent => txt.searchRecent,
    null => widget.hint ?? txt.findStop,
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.transparent,
    body: Stack(
      children: [
        // The veil is no control of its own: the Back button is, and a
        // screen reader is not offered a second way out
        Positioned.fill(
          child: ExcludeSemantics(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.pop(context),
              child: ColoredBox(color: plate.withValues(alpha: veilAlpha)),
            ),
          ),
        ),
        Column(
          children: [
            Expanded(
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Floating(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(panelRadius),
                        side: const BorderSide(color: hair),
                      ),
                      clipBehavior: Clip.antiAlias,
                      // The rows' ink on a surface of their own, over the
                      // surface's blurred tint
                      child: Material(
                        type: MaterialType.transparency,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Flexible(child: _rows(context)),
                            _toggles(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // An opaque strip from the panel to the foot: the tab bar and the
            // panel under the veil showed through the field and between it
            // and Back as two overlaid controls
            ColoredBox(
              key: const Key('search-field-row'),
              color: plate,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  child: Row(
                    children: [
                      Floating(
                        shape: circle,
                        child: IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: const BackButtonIcon(),
                          tooltip: MaterialLocalizations.of(context)
                              .backButtonTooltip,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SearchField(
                          hint: _hint,
                          lead: switch (widget.end) {
                            (:final label, :final icon) => Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(icon, size: 18),
                                const SizedBox(width: 4),
                                // Small, as the web's: the hint keeps the room
                                Text(
                                  label,
                                  style: const TextStyle(
                                    color: Colors.white60,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                            null => null,
                          },
                          controller: _text,
                          autofocus: true,
                          onChanged: (_) => setState(() => _near = false),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  /// Saved and Recent, each lit while on, and Stops near me over the map.
  /// Next to the field, so they stay in view whatever the list above holds
  Widget _toggles() {
    final here = widget.here;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          FilterChip(
            avatar: const Icon(Icons.star_outline),
            label: Text(txt.savedToggle),
            showCheckmark: false,
            selected: _kind == _Kind.saved,
            onSelected: (_) => _toggle(_Kind.saved),
          ),
          FilterChip(
            avatar: const Icon(Icons.history),
            label: Text(txt.recentSearches),
            showCheckmark: false,
            selected: _kind == _Kind.recent,
            onSelected: (_) => _toggle(_Kind.recent),
          ),
          // In an end's search too: a stop near me is a common start
          if (here != null && widget.around == null)
            ListenableBuilder(
              listenable: here,
              builder: (context, _) => FilterChip(
                avatar: here.state == Locating.waiting
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.near_me_outlined),
                label: Text(txt.nearMe),
                showCheckmark: false,
                selected: _near,
                onSelected: (_) => _toggleNear(),
              ),
            ),
        ],
      ),
    );
  }

  Widget _rows(BuildContext context) {
    final query = _text.text.trim();
    final onPin = widget.onPinStop == null ? null : _togglePin;
    final catalog = widget.catalog;
    switch (_kind) {
      case _Kind.saved:
        final saved = within(widget.places, query, (p) => p.name);
        if (saved.isEmpty) {
          return widget.places.isEmpty
              ? _Empty(txt.noSavedYet, txt.howToSave)
              : _Said(txt.noSavedMatch);
        }
        return _upward([
          for (final p in saved) _savedRow(p),
          _Heading(txt.places),
        ]);
      case _Kind.recent:
        final recent = within(_recent, query, _recentName);
        if (recent.isEmpty) {
          return _recent.isEmpty
              ? _Empty(txt.noRecentYet, txt.howRecent)
              : _Said(txt.noRecentMatch);
        }
        return _upward([
          for (final s in recent) _recentRow(context, s),
          _Heading(txt.recentSearches),
        ]);
      case null:
    }
    if (_near && widget.here != null) {
      return _Near(
        here: widget.here!,
        catalog: catalog,
        onPick: _pick,
        onSave: widget.onSave,
        pinned: _pinned,
        onPinStop: onPin,
        picking: _picking,
      );
    }
    if (query.isNotEmpty) {
      return _Results(
        api: widget.api,
        catalog: catalog,
        places: widget.places,
        query: query,
        onPick: _pick,
        onSave: widget.onSave,
        pinned: _pinned,
        onPinStop: onPin,
        picking: _picking,
        onMap: widget.onMap == null
            ? null
            : () {
                Navigator.pop(context);
                widget.onMap!();
              },
      );
    }
    if (widget.around case final around?) {
      return _Around(
        near: nearest(catalog, around),
        catalog: catalog,
        onPick: _pick,
        onSave: widget.onSave,
        pinned: _pinned,
        onPinStop: onPin,
        places: widget.places,
      );
    }
    final recent = _recent.take(searchedShown).toList();
    final here = widget.here;
    // From the field outward: its own actions, a few saved places, the last
    // picks, and the stops near the phone once it is located
    final rows = [
      ...?widget.actions?.call(context, () => Navigator.pop(context)),
      if (widget.places.isNotEmpty) _savedPills(),
      if (recent.isNotEmpty) ...[
        for (final s in recent) _recentRow(context, s),
        _Heading(txt.recentSearches),
      ],
    ];
    if (here == null) return _upward(rows);
    return ListenableBuilder(
      listenable: here,
      builder: (context, _) {
        final at = here.fix?.point;
        final near = here.state == Locating.on && at != null
            ? nearest(catalog, at).take(nearShown).toList()
            : const <(int, double)>[];
        return _upward([
          ...rows,
          if (near.isNotEmpty) ...[
            for (final (i, m) in near)
              _stop(
                context,
                catalog,
                i,
                txt.away(m.round()),
                _pick,
                widget.onSave,
                places: widget.places,
                pinned: _pinned.contains(i),
                onPin: onPin == null ? null : () => onPin(i),
                picking: _picking,
              ),
            _Heading(txt.nearMe),
          ],
        ]);
      },
    );
  }

  /// The recent picks a renewed catalog still has
  List<Searched> get _recent => [
    for (final s in widget.api.searched)
      if (s.stop == null || widget.catalog.stopIndex.containsKey(s.stop)) s,
  ];

  String _recentName(Searched s) => s.stop == null
      ? s.name!
      : widget.catalog.stops[widget.catalog.stopIndex[s.stop]!].name;

  Widget _recentRow(BuildContext context, Searched s) {
    if (s.stop == null) {
      return _Row(
        title: s.name!,
        under: '',
        onTap: () => _pick(PlaceHit(s.at!, s.name!)),
      );
    }
    final i = widget.catalog.stopIndex[s.stop]!;
    return _stop(
      context,
      widget.catalog,
      i,
      '',
      _pick,
      widget.onSave,
      places: widget.places,
      pinned: _pinned.contains(i),
      onPin: widget.onPinStop == null ? null : () => _togglePin(i),
      picking: _picking,
    );
  }

  Widget _savedRow(Place p) => _Row(
    title: p.name,
    under: '',
    saved: true,
    onTap: () => _pick(PlaceHit(p.at, p.name)),
  );

  /// A few saved places as quiet pills, the Saved toggle holding the rest
  Widget _savedPills() => Semantics(
    container: true,
    label: txt.places,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final p in widget.places.take(savedShown))
            FilledButton.tonalIcon(
              onPressed: () => _pick(PlaceHit(p.at, p.name)),
              style: FilledButton.styleFrom(
                backgroundColor: raised.withValues(alpha: 0.7),
                foregroundColor: Colors.white,
                minimumSize: const Size(0, kMinInteractiveDimension),
              ),
              icon: const Icon(Icons.star, color: accent, size: 18),
              label: Text(p.name),
            ),
        ],
      ),
    ),
  );

  /// A stop or a place found by name is kept to offer again; a saved place
  /// is offered as one already.
  void _remember(Hit hit) {
    final kept = switch (hit) {
      StopHit(:final stop) => Searched.stop(widget.catalog.stops[stop].id),
      PlaceHit(:final at, :final name)
          when !widget.places.any((p) => p.name == name) =>
        Searched.place(name, at),
      PlaceHit() => null,
    };
    if (kept != null) unawaited(widget.api.holdSearched(kept));
  }
}

/// [fromField] as a list read upward from the field under it, as tall as it
/// is: the first row is the lowest. A section's heading follows its rows.
///
/// Its top edge fades over [_cueHeight] of padding: with nothing above, only
/// the padding fades; a list taller than the room scrolls rows under the fade,
/// the cue that more stand above, under the status bar it stops short of.
Widget _upward(List<Widget> fromField) => ShaderMask(
  key: const Key('search-scroll-cue'),
  blendMode: BlendMode.dstIn,
  shaderCallback: (bounds) => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: const [Colors.transparent, Colors.black],
    stops: [0, bounds.height == 0 ? 0 : _cueHeight / bounds.height],
  ).createShader(bounds),
  child: ListView(
    shrinkWrap: true,
    reverse: true,
    padding: const EdgeInsets.only(top: _cueHeight),
    children: fromField,
  ),
);

/// The fade at the top of the answers, in logical pixels
const _cueHeight = 16.0;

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

/// Every stop near the phone, once it is located: the Stops near me toggle.
class _Near extends StatelessWidget {
  const _Near({
    required this.here,
    required this.catalog,
    required this.onPick,
    required this.onSave,
    this.pinned = const [],
    this.onPinStop,
    this.picking = false,
  });

  final Here here;
  final bool picking;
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
      if (here.state == Locating.denied) return _Said(txt.noLocation);
      if (here.state != Locating.on || at == null) {
        return const SizedBox.shrink();
      }
      final near = nearest(catalog, at);
      if (near.isEmpty) return _Said(txt.nothingNear);
      return _upward([
        for (final (i, m) in near)
          _stop(
            context,
            catalog,
            i,
            txt.away(m.round()),
            onPick,
            onSave,
            pinned: pinned.contains(i),
            onPin: onPinStop == null ? null : () => onPinStop!(i),
            picking: picking,
          ),
      ]);
    },
  );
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
      : _upward([
          for (final (i, m) in near)
            _stop(
              context,
              catalog,
              i,
              txt.away(m.round()),
              onPick,
              onSave,
              places: places,
              pinned: pinned.contains(i),
              onPin: onPinStop == null ? null : () => onPinStop!(i),
            ),
          _Heading(txt.nearHere),
        ]);
}

/// A stop row names this many of its routes, so a hub's does not fill the list
const _shownRoutes = 6;

/// Stop [i] as a row, the same wherever it shows, as on the web: [under], its
/// distance when it has one, then the badges of its routes beneath its name.
Widget _stop(
  BuildContext context,
  Catalog catalog,
  int i,
  String under,
  void Function(Hit hit) onPick,
  void Function(String name, LatLng at) onSave, {
  List<Place> places = const [],
  bool pinned = false,
  VoidCallback? onPin,
  bool picking = false,
}) {
  final s = catalog.stops[i];
  final at = LatLng(s.lat, s.lon);
  final title = s.title;
  return _Row(
    title: title.name,
    // The code only where another stop has the same name: elsewhere it tells
    // the rider nothing
    code: _twins(catalog).contains(title.name) ? title.code : '',
    under: under,
    routes: [for (final r in s.routes.take(_shownRoutes)) catalog.routes[r]],
    saved: places.any((p) => p.isAt(at)),
    pinned: pinned,
    // A search that picks a journey's end acts on no stop but by picking it
    onPin: picking ? null : onPin,
    onTap: () => onPick(StopHit(i)),
    onSave: picking ? null : () => _saveAs(context, onSave, s.name, at),
  );
}

final _twinsOf = Expando<Set<String>>();

/// The stop names, without their codes, that more than one stop has.
Set<String> _twins(Catalog catalog) => _twinsOf[catalog] ??= () {
  final seen = <String, int>{};
  for (final s in catalog.stops) {
    seen.update(s.title.name, (n) => n + 1, ifAbsent: () => 1);
  }
  return {
    for (final MapEntry(:key, :value) in seen.entries)
      if (value > 1) key,
  };
}();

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
    this.picking = false,
    this.onMap,
  });

  /// Whether a row picks a journey's end, so a stop's row has no pin
  final bool picking;

  /// Choose on the map, offered where nothing matched
  final VoidCallback? onMap;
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

  /// Why the place search failed, or empty while it has not
  String _failed = '';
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
      _failed = '';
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
    } on Exception catch (e) {
      if (mounted && asked == widget.query) {
        setState(() {
          // The cause, where the phone knows it
          _failed = e is SocketException
              ? txt.placesNeedConnection
              : txt.noSearch;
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
    // A section is named only once the list holds more than one kind of
    // thing, as on the web
    final named =
        [mine, stops, _found].where((rows) => rows.isNotEmpty).length > 1;
    // From the field outward: the best match lowest, each section's heading
    // over its rows
    final rows = <Object>[
      ...mine,
      if (named && mine.isNotEmpty) txt.places,
      ...stops,
      if (named && stops.isNotEmpty) txt.foundStops,
      ..._found,
      if (named && _found.isNotEmpty) txt.foundPlaces,
    ];
    if (rows.isEmpty) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          // No stop matched is said first, with a failed place search under
          // it: the failure alone would read as "no such stop" when it is
          // only the places service that is down. Only once the place search
          // has answered or failed, as places may yet come. Stops near me,
          // the next step, is the toggle right under
          if (_asked && !_busy) ...[
            _Said(_failed.isEmpty ? txt.nothingFound : txt.noStopFound),
            if (_failed.isNotEmpty) _Said(_failed),
            // In an end's search the map is a next step as well
            if (widget.onMap case final onMap?)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: FilledButton.tonalIcon(
                  onPressed: onMap,
                  style: FilledButton.styleFrom(
                    backgroundColor: raised.withValues(alpha: 0.7),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, kMinInteractiveDimension),
                  ),
                  icon: const Icon(Icons.map_outlined, size: 18),
                  label: Text(txt.chooseOnMap),
                ),
              ),
          ],
          if (!_asked && !_busy) _Said(txt.searchHint),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        // Stops found and the place search failed: its cause, as a quiet row
        // after them, not as an error over answers that work. Held at the
        // panel's top inside its padding, out of the scroll: at the far end
        // of a full list it was cut by the panel's edge
        if (_failed.isNotEmpty) _Quiet(_failed),
        Flexible(child: _upward([for (final row in rows) _row(context, row)])),
      ],
    );
  }

  Widget _row(BuildContext context, Object row) {
    if (row is String) return _Heading(row);
    if (row is int) {
      return _stop(
        context,
        widget.catalog,
        row,
        '',
        widget.onPick,
        widget.onSave,
        places: widget.places,
        pinned: widget.pinned.contains(row),
        onPin: widget.onPinStop == null ? null : () => widget.onPinStop!(row),
        picking: widget.picking,
      );
    }
    if (row is Place) {
      return _Row(
        title: row.name,
        under: '',
        saved: true,
        onTap: () => widget.onPick(PlaceHit(row.at, row.name)),
      );
    }
    final p = row as Found;
    return _Row(
      title: p.name,
      under: p.where,
      onTap: () => widget.onPick(PlaceHit(p.at, p.name, where: p.where)),
      onSave: () => _save(p.name, p.at),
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

/// A toggle's empty list: what it lacks, and what fills it.
class _Empty extends StatelessWidget {
  const _Empty(this.text, this.how);

  final String text;
  final String how;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: 4),
        Text(how, style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
  );
}

/// A row of small print after the rows, saying what is missing from them.
class _Quiet extends StatelessWidget {
  const _Quiet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    child: Row(
      children: [
        Icon(
          Icons.info_outline,
          size: 16,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodySmall),
        ),
      ],
    ),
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
    required this.title,
    required this.under,
    required this.onTap,
    this.onSave,
    this.saved = false,
    this.onPin,
    this.pinned = false,
    this.routes = const [],
    this.code = '',
  });

  /// Whole, on as many lines as it takes: a name cut short may be the half
  /// that tells two stops apart
  final String title;

  /// A stop's code as a muted tag after its name, or empty
  final String code;
  final String under;
  final VoidCallback onTap;

  /// Shown as badges after [under]
  final List<TransitRoute> routes;

  /// Null for a place already saved
  final VoidCallback? onSave;

  /// Already saved as a place: the star stands filled, not as a button
  final bool saved;

  /// Pins or unpins a stop, in place of saving it as a place
  final VoidCallback? onPin;
  final bool pinned;

  /// One line that wraps, as the web's row: the name, a twin's code, the
  /// distance and the routes' badges, with no leading icon - a stop's bus
  /// stood twice, as the icon and as its badges
  @override
  Widget build(BuildContext context) => ListTile(
    title: Wrap(
      spacing: 8,
      runSpacing: _badgeGap,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(title),
        if (code.isNotEmpty)
          Semantics(
            label: '${txt.stopCode} $code',
            excludeSemantics: true,
            child: DecoratedBox(
              decoration: const ShapeDecoration(
                color: raised,
                shape: StadiumBorder(),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                child: Text(
                  code,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        if (under.isNotEmpty)
          Text(under, style: Theme.of(context).textTheme.bodySmall),
        if (routes.isNotEmpty)
          Wrap(
            spacing: _badgeGap,
            runSpacing: _badgeGap,
            children: [
              for (final r in routes) RouteBadge(route: r, fontSize: 10),
            ],
          ),
      ],
    ),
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
        : saved
        ? Icon(
            Icons.star,
            color: Theme.of(context).colorScheme.primary,
            semanticLabel: txt.savedToggle,
          )
        : onSave == null
        ? null
        : IconButton(
            icon: const Icon(Icons.star_outline),
            tooltip: txt.savePlace,
            onPressed: onSave,
          ),
  );
}
