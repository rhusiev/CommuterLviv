/// An end of a journey, and the search that sets it.
library;

import 'package:flutter/material.dart' hide Theme;
import 'package:latlong2/latlong.dart';

import 'api.dart';
import 'here.dart';
import 'models.dart';
import 'point_label.dart';
import 'route_badge.dart';
import 'sheets.dart' show askPlaceName;
import 'stop_search.dart';
import 'strings.dart';
import 'theme.dart' show hair, raised;

enum End { from, to }

String endLabel(End end) => end == End.from ? txt.from : txt.to;

IconData endIcon(End end) =>
    end == End.from ? Icons.trip_origin : Icons.place_outlined;

/// A row's name beside its icon, said in words: an icon alone leaves the
/// rider guessing which end is the start, or that the stepper is walking pace.
class RowLabel extends StatelessWidget {
  const RowLabel({super.key, required this.text, required this.icon});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 20),
      const SizedBox(width: 6),
      // Shrunk, not cut, where large text leaves too little room: "Вирушити"
      // read "Вируш…" at 1.3 times the text
      Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(text, maxLines: 1),
        ),
      ),
    ],
  );
}

/// An end of the journey: where it is, a search to change it, and a button
/// putting it where I am.
class EndField extends StatelessWidget {
  const EndField({
    super.key,
    required this.end,
    required this.at,
    this.aboard,
    required this.api,
    required this.catalog,
    required this.onPick,
    required this.onHere,
    this.here,
    required this.name,
    required this.places,
    this.pinned = const [],
    this.onPinStop,
    required this.onPlace,
    required this.onSave,
  });

  final End end;
  final LatLng? at;

  /// The end is on board this vehicle rather than at a point
  final Aboard? aboard;
  final String? name;
  final Api api;
  final Catalog catalog;
  final VoidCallback onPick;
  final VoidCallback onHere;

  /// Where the phone is, for the stops near it, as the map's search offers
  final Here? here;
  final List<Place> places;

  /// Stops pinned already, for the search's stop rows
  final List<int> pinned;
  final void Function(int stop)? onPinStop;
  final void Function(LatLng at, String? name) onPlace;
  final void Function(String name, LatLng at) onSave;

  Place? get _saved =>
      places.where((p) => at != null && p.isAt(at!)).firstOrNull;

  /// A search whose empty query offers where I am and the map next to the
  /// field, then the saved places and recent picks every search offers - the
  /// way to an end that is not typed.
  Future<void> _find(BuildContext context) async {
    final point = at;
    final unsaved = point != null && _saved == null;
    final hit = await searchStops(
      context,
      StopSearch(
        api: api,
        catalog: catalog,
        places: places,
        onSave: onSave,
        pinned: pinned,
        onPinStop: onPinStop,
        here: here,
        onMap: onPick,
        end: (label: endLabel(end), icon: endIcon(end)),
        // A filled end says what it holds while it is changed
        hint: aboard != null
            ? txt.aboard
            : point == null
            ? null
            : _where,
        actions: (_, done) {
          void then(VoidCallback act) {
            done();
            act();
          }

          // Listed from the field outward, so they read as on the web, top
          // down: Where I am, Choose on the map, Save this place, with the
          // web's icons
          return [
            if (unsaved)
              ListTile(
                leading: const Icon(Icons.star_outline),
                title: Text(txt.savePlace),
                onTap: () => then(() => _name(context, point)),
              ),
            ListTile(
              leading: const Icon(Icons.map_outlined),
              title: Text(txt.chooseOnMap),
              onTap: () => then(onPick),
            ),
            ListTile(
              leading: const Icon(Icons.my_location),
              title: Text(txt.useHere),
              onTap: () => then(onHere),
            ),
          ];
        },
      ),
    );
    switch (hit) {
      case StopHit(:final stop):
        final s = catalog.stops[stop];
        onPlace(LatLng(s.lat, s.lon), s.name);
      case PlaceHit(:final at, :final name):
        onPlace(at, name);
      case null:
    }
  }

  Future<void> _name(BuildContext context, LatLng where) async {
    // What it was picked as, else the stop it stands at
    final called = await askPlaceName(
      context,
      was: name ?? stopNameAt(catalog, where),
    );
    if (called != null) onSave(called, where);
  }

  Widget _label(String where) {
    final on = aboard?.route;
    if (aboard == null && at == null) {
      // Nothing set yet: what to do, muted as the time's "Now" is, not white
      // as a value set
      return Text(where, style: const TextStyle(color: Colors.white60));
    }
    if (aboard == null) return _named(where);
    final route = on == null ? null : catalog.routes[on];
    return Row(
      children: [
        if (route != null) ...[
          RouteBadge(route: route, fontSize: 10),
          const SizedBox(width: 6),
        ],
        Flexible(child: Text(txt.aboard)),
      ],
    );
  }

  /// What the end is called: as saved or picked, else by its stop
  String get _where =>
      _saved?.name ??
      name ??
      // The row's label already says which end this is: the field itself
      // says what tapping it does, not the same word twice
      (at == null ? txt.findStop : placeLabel(catalog, at!));

  @override
  Widget build(BuildContext context) {
    final where = _where;
    return Row(
      children: [
        // The end's word and its field read as one, "From, Stop or place":
        // two fields both named "Stop or place" said nothing of which is which
        Expanded(
          child: MergeSemantics(
            child: Row(
              children: [
                SizedBox(
                  width: 76,
                  child: RowLabel(text: endLabel(end), icon: endIcon(end)),
                ),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _find(context),
                    // A field, as on the web and as the search it opens
                    // into: the raised fill and a hairline, not a button's
                    // accent outline
                    style: OutlinedButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      backgroundColor: raised.withValues(alpha: 0.7),
                      foregroundColor: Colors.white,
                      iconColor: Colors.white54,
                      side: const BorderSide(color: hair),
                      minimumSize: const Size(0, kMinInteractiveDimension),
                    ),
                    icon: const Icon(Icons.search, size: 18),
                    label: _label(where),
                  ),
                ),
              ],
            ),
          ),
        ),
        IconButton(
          onPressed: onHere,
          icon: const Icon(Icons.my_location),
          tooltip: txt.useHere,
        ),
      ],
    );
  }
}

/// An end's name, wrapped onto a second line rather than cut ("My locati…"),
/// its clock time kept whole on one line: the time tells a fix's age.
Widget _named(String name) {
  final parts = RegExp(r'^(.*\S)\s+(\d{2}:\d{2})$').firstMatch(name);
  if (parts == null) return Text(name);
  return Text.rich(
    TextSpan(
      children: [
        TextSpan(text: '${parts[1]!} '),
        TextSpan(
          // Digits around a colon never break: the time stays on one line
          text: parts[2]!,
          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
        ),
      ],
    ),
    semanticsLabel: name,
  );
}
