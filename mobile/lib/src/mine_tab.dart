/// Everything that is the account's own: the pinned stops with what is due
/// there, the saved places and the route sets, one at a time under a switch,
/// with the account itself beside it. Each list goes up as a whole, so a
/// rename is the same one write as a reorder - which is what keeps a rename
/// atomic, since the name is the identity server-side.
library;

import 'package:flutter/material.dart' hide Theme;
import 'package:flutter/material.dart' as material show Theme;

import 'due.dart';
import 'lines.dart' show shownSet;
import 'live.dart';
import 'models.dart';
import 'point_label.dart';
import 'route_badge.dart';
import 'sheets.dart' show askName, askNameBelow, manage;
import 'strings.dart';
import 'theme.dart';

/// How many routes a pinned stop shows at most, each with its next calls.
const _dueShown = 6;

/// How many calls of one route its chip shows.
const _timesShown = 3;

/// Which of the account's lists is shown.
enum MineSection { stops, places, sets }

class MineTab extends StatefulWidget {
  const MineTab({
    super.key,
    required this.catalog,
    required this.live,
    required this.pins,
    required this.onPins,
    required this.onStop,
    required this.watching,
    required this.onWatch,
    required this.onLine,
    required this.places,
    required this.onPlaces,
    required this.onPlace,
    required this.sets,
    required this.onActivate,
    required this.onRename,
    required this.onDelete,
    required this.username,
    required this.onAccount,
  });
  final Catalog catalog;
  final Live live;

  /// Catalog positions, as the map holds them.
  final List<int> pins;
  final void Function(List<int> pins) onPins;
  final void Function(int stop) onStop;

  final Set<int> watching;
  final void Function(int route) onWatch;
  final void Function(int route) onLine;

  final List<Place> places;
  final void Function(List<Place> places) onPlaces;
  final void Function(Place place) onPlace;

  final Sets? sets;
  final void Function(RouteSet set) onActivate;
  final Future<void> Function(RouteSet set, String name) onRename;
  final Future<void> Function(RouteSet set) onDelete;

  /// Null for a guest: everything stays on this device and nothing syncs.
  final String? username;
  final VoidCallback onAccount;

  @override
  State<MineTab> createState() => _MineTabState();
}

class _MineTabState extends State<MineTab> {
  /// The order just dragged to, shown until the screen hands the saved list
  /// back, so a row does not jump back while the write is under way.
  List<Place>? _placed;
  var _section = MineSection.stops;

  /// The set whose delete is being asked on its row
  String? _confirming;

  @override
  void didUpdateWidget(MineTab old) {
    super.didUpdateWidget(old);
    if (old.places != widget.places) _placed = null;
  }

  List<Place> get _places => _placed ?? widget.places;

  void _putPlaces(List<Place> next) {
    setState(() => _placed = next);
    widget.onPlaces(next);
  }

  Future<void> _renamePlace(Place p) async {
    final name = await askName(context, txt.rename, was: p.name);
    if (name == null || name.isEmpty || name == p.name) return;
    // Names compared as the server keys them, trimmed: the other place of
    // that name would be dropped there
    if (_places.any((q) => q.name != p.name && q.name.trim() == name)) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(txt.placeNameTaken)));
      }
      return;
    }
    _putPlaces([
      for (final q in _places)
        if (q.name == p.name) Place(name: name, at: q.at) else q,
    ]);
  }

  Future<void> _renameSet(RouteSet set) async {
    final name = await askNameBelow(
      context,
      txt.renameSetNamed(set.name),
      was: set.name,
    );
    if (name == null) return;
    await widget.onRename(set, name);
  }

  @override
  Widget build(BuildContext context) {
    // A panel over the map, as the Lines tab's and the web's: as tall as what
    // it holds, the list on top, to read, and the sections and the account at
    // its foot, where the thumb is
    return Material(
      elevation: 8,
      color: panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(panelRadius),
        side: const BorderSide(color: hair),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: CustomScrollView(
              shrinkWrap: true,
              slivers: [
                const SliverPadding(padding: EdgeInsets.only(top: 4)),
                ...switch (_section) {
                  MineSection.stops => _stops(),
                  MineSection.places => _placeRows(),
                  MineSection.sets => _setRows(context),
                },
              ],
            ),
          ),
          _switch(context),
        ],
      ),
    );
  }

  Widget _switch(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 2, 4, 6),
    child: Row(
      children: [
        Expanded(
          child: Wrap(
            spacing: 6,
            children: [
              for (final (section, label) in [
                (MineSection.stops, txt.mineStops),
                (MineSection.places, txt.minePlaces),
                (MineSection.sets, txt.sets),
              ])
                ChoiceChip(
                  label: Text(label),
                  showCheckmark: false,
                  selected: _section == section,
                  onSelected: (_) => setState(() => _section = section),
                ),
            ],
          ),
        ),
        // The gear the web shows too, named: riders look for settings, and
        // found them late behind a bare icon
        Tooltip(
          message: '${txt.settings} - ${widget.username ?? txt.guest}',
          child: TextButton.icon(
            onPressed: widget.onAccount,
            icon: const Icon(Icons.settings_outlined),
            label: Text(txt.settings),
          ),
        ),
      ],
    ),
  );

  List<Widget> _stops() {
    final pins = widget.pins;
    if (pins.isEmpty) return [_Hint(txt.pinAStop)];
    return [
      AnimatedBuilder(
        animation: widget.live,
        builder: (context, _) => SliverReorderableList(
          itemCount: pins.length,
          onReorderItem: (from, to) => widget.onPins(_moved(pins, from, to)),
          proxyDecorator: _lifted,
          itemBuilder: (context, i) => _StopTile(
            key: ValueKey(widget.catalog.stops[pins[i]].id),
            index: i,
            catalog: widget.catalog,
            stop: pins[i],
            arrivals: widget.live.arrivals[pins[i]] ?? const [],
            onUnpin: () => widget.onPins([
              for (final p in pins)
                if (p != pins[i]) p,
            ]),
            onOpen: () => widget.onStop(pins[i]),
            watching: widget.watching,
            onWatch: widget.onWatch,
            onLine: widget.onLine,
          ),
        ),
      ),
    ];
  }

  List<Widget> _placeRows() {
    final places = _places;
    if (places.isEmpty) return [_Hint(txt.saveHow)];
    return [
      SliverReorderableList(
        itemCount: places.length,
        onReorderItem: (from, to) => _putPlaces(_moved(places, from, to)),
        proxyDecorator: _lifted,
        itemBuilder: (context, i) {
          final p = places[i];
          return _Row(
            key: ValueKey(p.name),
            index: i,
            icon: Icons.place_outlined,
            title: p.name,
            under: placeLabel(widget.catalog, p.at),
            onTap: () => widget.onPlace(p),
            onRename: () => _renamePlace(p),
            onDelete: () async => _putPlaces([
              for (final q in places)
                if (q.name != p.name) q,
            ]),
          );
        },
      ),
    ];
  }

  List<Widget> _setRows(BuildContext context) {
    final sets = widget.sets;
    if (sets == null || sets.sets.isEmpty) {
      return [_Hint(txt.noSets)];
    }
    // The set the Lines toolbar names, marked as it is there: edited once
    // the lines watched differ from it, so this list never calls a set
    // active that the map no longer shows
    final (set: shown, edited: changed) = shownSet(sets.sets, sets.active, {
      for (final i in widget.watching) widget.catalog.routes[i].id,
    });
    final theme = material.Theme.of(context);
    return [
      SliverList.list(
        children: [
          for (final s in sets.sets)
            ListTile(
              title: Row(
                children: [
                  Flexible(
                    child: Text(s.name, overflow: TextOverflow.ellipsis),
                  ),
                  if (s.id == shown?.id && !changed) ...[
                    const SizedBox(width: 8),
                    Text(
                      txt.activeSet,
                      style: theme.textTheme.bodySmall?.copyWith(color: accent),
                    ),
                  ],
                  if (s.id == shown?.id && changed) ...[
                    const SizedBox(width: 8),
                    Icon(
                      Icons.edit_outlined,
                      size: 16,
                      color: Colors.white.withValues(alpha: 0.62),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      txt.setChanged,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.62),
                      ),
                    ),
                  ],
                ],
              ),
              subtitle: Wrap(
                spacing: 4,
                runSpacing: 2,
                children: [
                  for (final r in widget.catalog.routesAt(s.routes))
                    RouteBadge(route: widget.catalog.routes[r], fontSize: 10),
                ],
              ),
              selected: s.id == shown?.id,
              // Rename and delete as icons on the row, and delete asked on the
              // row itself, as the web's: no menu, no dialog
              trailing: _confirming == s.id
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: material.Theme.of(context)
                                .colorScheme
                                .error,
                          ),
                          onPressed: () {
                            setState(() => _confirming = null);
                            widget.onDelete(s);
                          },
                          child: Text(txt.deleteSet),
                        ),
                        TextButton(
                          onPressed: () => setState(() => _confirming = null),
                          child: Text(txt.cancel),
                        ),
                      ],
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: txt.renameSetNamed(s.name),
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => _renameSet(s),
                        ),
                        IconButton(
                          tooltip: txt.deleteSetNamed(s.name),
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() => _confirming = s.id),
                        ),
                      ],
                    ),
              onTap: () => widget.onActivate(s),
            ),
        ],
      ),
    ];
  }
}

/// [to] is where the row lands once it has been lifted out, which is what
/// `onReorderItem` already accounts for.
List<T> _moved<T>(List<T> list, int from, int to) {
  final next = [...list];
  next.insert(to, next.removeAt(from));
  return next;
}

/// How high a row being dragged floats over the list.
const _liftedElevation = 6.0;

/// A row being dragged is drawn in the overlay, away from the page's
/// [Material], so it is given one of its own - without it a tile cannot paint.
Widget _lifted(Widget row, int index, Animation<double> animation) =>
    Material(elevation: _liftedElevation, child: row);

/// What an empty list says instead of its rows.
class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Text(text, style: material.Theme.of(context).textTheme.bodySmall),
    ),
  );
}

class _StopTile extends StatelessWidget {
  const _StopTile({
    super.key,
    required this.index,
    required this.catalog,
    required this.stop,
    required this.arrivals,
    required this.onUnpin,
    required this.onOpen,
    required this.watching,
    required this.onWatch,
    required this.onLine,
  });

  final int index;
  final Catalog catalog;
  final int stop;
  final List<Arrival> arrivals;
  final VoidCallback onUnpin;
  final VoidCallback onOpen;
  final Set<int> watching;
  final void Function(int route) onWatch;
  final void Function(int route) onLine;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.push_pin),
    // The handle sits beside the name rather than as the tile's trailing, which
    // would narrow the chips under it to one a row on a phone
    title: Row(
      children: [
        Expanded(child: Text(catalog.stopName(stop))),
        ReorderableDragStartListener(
          index: index,
          child: const Icon(Icons.drag_handle),
        ),
      ],
    ),
    subtitle: _byRoute(arrivals).isEmpty
        ? Text(allEnd(arrivals) ? txt.lineEnds : txt.nothingDue)
        : Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final [a, ...later] in _byRoute(arrivals).take(_dueShown))
                Due(
                  route: catalog.routes[a.route],
                  arrival: a,
                  later: later,
                  watched: watching.contains(a.route),
                  onWatch: () => onWatch(a.route),
                  onLine: () => onLine(a.route),
                ),
            ],
          ),
    onTap: onOpen,
    onLongPress: () => manage(
      context,
      onDelete: () async => onUnpin(),
      deleteLabel: txt.unpin,
      name: catalog.stopName(stop),
    ),
  );
}

/// [arrivals] a route each, in the order the routes first call, with at most
/// [_timesShown] calls a route.
Iterable<List<Arrival>> _byRoute(List<Arrival> arrivals) {
  final byRoute = <int, List<Arrival>>{};
  for (final a in arrivals) {
    if (a.ends) continue;
    final times = byRoute.putIfAbsent(a.route, () => []);
    if (times.length < _timesShown) times.add(a);
  }
  return byRoute.values;
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.index,
    required this.icon,
    required this.title,
    required this.under,
    required this.onTap,
    required this.onRename,
    required this.onDelete,
  });

  final int index;
  final IconData icon;
  final String title;
  final String under;
  final VoidCallback onTap;
  final Future<void> Function() onRename;
  final Future<void> Function() onDelete;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(title, overflow: TextOverflow.ellipsis),
    subtitle: Text(under, overflow: TextOverflow.ellipsis),
    onTap: onTap,
    onLongPress: () =>
        manage(context, onRename: onRename, onDelete: onDelete, name: title),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: const Icon(Icons.more_vert),
          tooltip: txt.moreActions,
          onPressed: () => manage(
            context,
            onRename: onRename,
            onDelete: onDelete,
            name: title,
          ),
        ),
        ReorderableDragStartListener(
          index: index,
          child: const Icon(Icons.drag_handle),
        ),
      ],
    ),
  );
}
