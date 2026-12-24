/// The Lines tab: every route, to watch or to open one line of, and the one
/// line open, over the map.
library;

import 'dart:async' show unawaited;
import 'dart:math' show max, min;

import 'package:flutter/material.dart' hide Theme;
import 'package:flutter/material.dart' as material show Theme;

import 'api.dart';
import 'eta.dart';
import 'explain.dart';
import 'here.dart';
import 'lines.dart';
import 'live.dart';
import 'models.dart';
import 'route_badge.dart';
import 'route_chip.dart';
import 'search_field.dart';
import 'sheets.dart' show SaveSet, SetSaving, showFloatingSheet;
import 'strings.dart';
import 'theme.dart';
import 'toast.dart';

/// What the map watches, in one row at the panel's foot - a box that watches
/// every route or none, the saved sets, and saving the routes ticked as one -
/// kept apart from the list of routes above, which its own filters only narrow.
/// Sets live on the server, or on this device while a guest or in private
/// mode; the current ticks are local until saved as one.
/// Renaming and deleting a set is in the Mine tab.
class LinesTab extends StatefulWidget {
  const LinesTab({
    super.key,
    required this.api,
    required this.catalog,
    required this.sets,
    required this.local,
    required this.picked,
    required this.onToggle,
    required this.onActivated,
    required this.onSets,
    required this.onOpen,
    this.username,
    required this.recent,
    required this.here,
  });

  final Api api;

  /// Null for a guest; names the account whose local lists this is.
  final String? username;
  final Catalog catalog;
  final Sets? sets;

  /// While a guest or in private mode the sets are kept on this device, with
  /// the same names and behaviour, and nothing syncs.
  final bool local;

  /// Route positions, the screen's own live set.
  final Set<int> picked;
  final void Function(int route) onToggle;

  /// The set now watched, or null for every route, which is no saved set.
  final void Function(RouteSet? set, Iterable<int> routes) onActivated;

  final void Function(Sets sets) onSets;

  /// The line, from a chip's body or a recently opened row.
  final void Function(int route) onOpen;

  /// Route ids of the lines opened lately, latest first.
  final List<String> recent;

  /// Asked for a fix only once "Near me" is turned on.
  final Here here;

  @override
  State<LinesTab> createState() => _LinesTabState();
}

class _LinesTabState extends State<LinesTab> {
  /// The space between two route chips
  static const _gap = 6.0;

  String _query = '';
  final _filter = TextEditingController();
  bool _nearOnly = false;
  bool _watchedOnly = false;

  /// Why the last change to the sets did not go through
  String? _failed;

  List<String> get _ids => [
    for (final i in widget.picked) widget.catalog.routes[i].id,
  ];

  /// Runs [change], saying under the buttons why it failed if it does.
  Future<void> _guard(Future<void> Function() change) async {
    setState(() => _failed = null);
    try {
      await change();
    } on Exception catch (e) {
      if (mounted) setState(() => _failed = widget.api.failure(e));
    }
  }

  Future<void> _reload() async {
    if (widget.local) {
      widget.onSets(widget.api.localSets(user: widget.username));
      return;
    }
    final sets = await widget.api.sets();
    if (mounted) widget.onSets(sets);
  }

  /// As a new set, or over [shown] once the lines watched differ from it, or
  /// over the set already saved under the name typed.
  Future<void> _save(RouteSet? shown) async {
    // The filter would take the keyboard back once the sheet closes
    FocusManager.instance.primaryFocus?.unfocus();
    final sets = widget.sets?.sets ?? const <RouteSet>[];
    final saving = await showFloatingSheet<SetSaving>(
      context,
      (_) => SaveSet(
        over: shown?.name,
        empty: _ids.isEmpty,
        taken: [for (final s in sets) s.name],
      ),
      scrollControlled: true,
    );
    if (saving == null || !mounted) return;
    if (saving.over) return _update(shown!);
    final name = saving.name;
    final same = sets.where((s) => s.name == name).firstOrNull;
    if (same != null) return _update(same);
    if (widget.local) {
      final made = await widget.api.createLocalSet(
        name,
        _ids,
        user: widget.username,
      );
      await widget.api.activateLocalSet(made.id, user: widget.username);
      if (mounted) await _reload();
      _saved(name);
      return;
    }
    final made = await widget.api.createSet(name, _ids);
    try {
      await widget.api.activateSet(made.id);
    } finally {
      // made, the set belongs in the list even if it could not be activated
      if (mounted) await _reload();
    }
    _saved(name);
  }

  /// Saved, it says so, as the web does: the pill's name alone was missed
  void _saved(String name) {
    if (mounted) showToast(context, txt.savedSet(name));
  }

  Future<void> _update(RouteSet set) async {
    if (widget.local) {
      await widget.api.updateLocalSet(
        set.id,
        set.name,
        _ids,
        user: widget.username,
      );
    } else {
      await widget.api.updateSet(set.id, set.name, _ids);
    }
    await _reload();
    _saved(set.name);
  }

  Future<void> _activate(RouteSet set) async {
    if (widget.local) {
      await widget.api.activateLocalSet(set.id, user: widget.username);
    } else {
      await widget.api.activateSet(set.id);
    }
    if (mounted) {
      widget.onActivated(set, widget.catalog.routesAt(set.routes));
    }
  }

  /// Every route watched, or none: either way no saved set is.
  Future<void> _pick(bool all) async {
    if (widget.local) {
      await widget.api.activateLocalSet(null, user: widget.username);
    } else {
      await widget.api.activateSet(null);
    }
    if (mounted) {
      widget.onActivated(null, [
        if (all)
          for (var i = 0; i < widget.catalog.routes.length; i++) i,
      ]);
    }
  }

  void _toggleNear(bool on) {
    setState(() => _nearOnly = on);
    if (on) unawaited(widget.here.start(gpsOnly: widget.api.gpsOnly));
  }

  /// A panel over the map, as the planner's: the list on top, to read, and
  /// at the foot, where the thumb is, the filter and what the map watches
  @override
  Widget build(BuildContext context) => Material(
    elevation: 8,
    color: panel,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(panelRadius),
      side: const BorderSide(color: hair),
    ),
    clipBehavior: Clip.antiAlias,
    child: AnimatedBuilder(
      animation: widget.here,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  ..._recent(context),
                  const SizedBox(height: 12),
                  if (_why() case final why?) _Note(why),
                  // Nothing passes: the way back is one tap, not three
                  if (_why() == txt.noLinesMatch)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.tonalIcon(
                          onPressed: _clearFilters,
                          icon: const Icon(
                            Icons.filter_alt_off_outlined,
                            size: 18,
                          ),
                          label: Text(txt.clearFilter),
                        ),
                      ),
                    ),
                  _grid(),
                ],
              ),
            ),
            const SizedBox(height: 6),
            SearchField(
              controller: _filter,
              hint: txt.filterRoutes,
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 6),
            Align(alignment: Alignment.centerLeft, child: _narrowing()),
            _toolbar(context),
            if (_failed case final failed?)
              Text(
                failed,
                style: material.Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: material.Theme.of(context).colorScheme.error,
                ),
              ),
          ],
        ),
      ),
    ),
  );

  /// Filters on the list alone, each on or off. The near chip keeps its icon
  /// either way; the tick is the on state, so it is there only while on.
  Widget _narrowing() => Wrap(
    spacing: 6,
    children: [
      FilterChip(
        avatar: const Icon(Icons.near_me_outlined),
        label: Text(txt.nearLines),
        showCheckmark: false,
        selected: _nearOnly,
        onSelected: _toggleNear,
      ),
      FilterChip(
        // The tick is the on state, so it is there only while on
        avatar: _watchedOnly ? const Icon(Icons.check) : null,
        label: Text(txt.onlyWatched),
        showCheckmark: false,
        selected: _watchedOnly,
        onSelected: (on) => setState(() => _watchedOnly = on),
      ),
    ],
  );

  /// The nearby routes once there is a fix; null while there is none.
  Set<int>? get _near => switch (widget.here.fix?.point) {
    final at? => routesNear(widget.catalog, at, nearLinesM),
    null => null,
  };

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  void _clearFilters() {
    _filter.clear();
    setState(() {
      _query = '';
      _watchedOnly = false;
      _nearOnly = false;
    });
  }

  /// What stands in for routes the filters leave out, if anything does.
  String? _why() {
    final nearWhy = _nearOnly ? _nearWhy() : null;
    if (nearWhy != null) return nearWhy;
    if (_watchedOnly && widget.picked.isEmpty) return txt.noneWatchedFiltered;
    if (!_anyKept() &&
        (_query.trim().isNotEmpty || _watchedOnly || _nearOnly)) {
      return txt.noLinesMatch;
    }
    return null;
  }

  /// Whether any route passes the filters, for the empty-filter note
  bool _anyKept() {
    for (var i = 0; i < widget.catalog.routes.length; i++) {
      if (_kept(i)) return true;
    }
    return false;
  }

  String? _nearWhy() {
    if (widget.here.state == Locating.denied) return txt.noLocation;
    final near = _near;
    if (near == null) return txt.locating;
    return near.isEmpty ? txt.nothingNearLines(nearLinesM) : null;
  }

  /// What the map watches, in one row: a box that, as a mail client's
  /// select-all, watches every route when none is and none otherwise, how
  /// many are watched, the saved sets, and saving these as one. Only the box
  /// and its count toggle: the space after them is not a target.
  Widget _toolbar(BuildContext context) {
    final total = widget.catalog.routes.length;
    final n = widget.picked.length;
    final sets = widget.sets?.sets ?? const <RouteSet>[];
    final (set: active, edited: changed) = shownSet(
      sets,
      widget.sets?.active,
      _ids.toSet(),
    );
    // The count is a fact and stays whole; the set's name gives way
    return Row(
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(controlRadius),
          onTap: () => _guard(() => _pick(n == 0)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Tooltip(
                message: n == 0 ? txt.watchAll : txt.watchNone,
                child: Checkbox(
                  tristate: true,
                  value: n == 0 ? false : (n == total ? true : null),
                  onChanged: (_) => _guard(() => _pick(n == 0)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  txt.onMapOf(n, total),
                  softWrap: false,
                  style: material.Theme.of(context).textTheme.labelLarge,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (sets.isNotEmpty)
                Flexible(child: _setPicker(sets, active, changed)),
              IconButton(
                // Opened with nothing watched, the sheet says what to watch
                // first, so a tap is never silent
                tooltip: txt.saveAsSet,
                onPressed: () => _guard(() => _save(changed ? active : null)),
                icon: const Icon(Icons.bookmark_add_outlined),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// The saved sets, one of which may be what the map watches: a pill with
  /// the watched set's name, opening the list with that one ticked. When
  /// what is watched no longer matches it, [changed], the pill marks it
  /// edited, as the name alone would claim the map shows that set, and the
  /// list offers Update first. The web's `SetPicker`.
  Widget _setPicker(List<RouteSet> sets, RouteSet? active, bool changed) =>
      UpMenu(
        tooltip: txt.setsMenu,
        items: (close) => [
          if (active != null && changed) ...[
            _menuRow(
              onTap: widget.picked.isEmpty
                  ? null
                  : () {
                      close();
                      _guard(() => _update(active));
                    },
              lead: const Icon(Icons.bookmark_add_outlined, size: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(txt.updateSet(active.name)),
                  // Off with nothing watched: why, in sight
                  if (widget.picked.isEmpty)
                    Text(
                      txt.saveNeedsLine,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.white.withValues(alpha: 0.62),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 9),
          ],
          for (final s in sets)
            _menuRow(
              onTap: () {
                close();
                _guard(() => _activate(s));
              },
              selected: s.id == active?.id,
              lead: s.id == active?.id
                  ? const Icon(Icons.check, size: 20, color: accent)
                  : const SizedBox(width: 20),
              child: Text(s.name),
            ),
        ],
        // A full touch target, drawn 36 tall
        button: SizedBox(
          height: kMinInteractiveDimension,
          child: Center(
            child: Container(
              height: 36,
              padding: const EdgeInsets.only(left: 12, right: 6),
              decoration: ShapeDecoration(color: raised, shape: stadium),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // The name takes the row's free width; the edited mark is
                  // an icon, so the name stays readable beside it
                  Flexible(
                    child: Text(
                      active?.name ?? txt.setsMenu,
                      overflow: TextOverflow.ellipsis,
                      softWrap: false,
                    ),
                  ),
                  if (active != null && changed) ...[
                    const SizedBox(width: 4),
                    Icon(
                      Icons.edit_outlined,
                      size: 16,
                      color: Colors.white.withValues(alpha: 0.62),
                      semanticLabel: txt.setChanged,
                    ),
                  ],
                  const Icon(Icons.arrow_drop_down),
                ],
              ),
            ),
          ),
        ),
      );

  /// One row of the set menu: [lead], then [child]; off without [onTap].
  Widget _menuRow({
    required VoidCallback? onTap,
    required Widget lead,
    required Widget child,
    bool selected = false,
  }) => Semantics(
    button: true,
    selected: selected,
    enabled: onTap != null,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: DefaultTextStyle.merge(
            style: onTap == null
                ? TextStyle(color: Colors.white.withValues(alpha: 0.38))
                : null,
            child: Row(
              children: [
                lead,
                const SizedBox(width: 12),
                Flexible(child: child),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  /// Whether the filters keep route [i]: watched-only, near, and the typed
  /// filter on its number or name. The grid and the lines opened lately
  /// are narrowed by this alike.
  bool _kept(int i) {
    final r = widget.catalog.routes[i];
    final needle = _fold(_query.trim());
    return (!_watchedOnly || widget.picked.contains(i)) &&
        (!_nearOnly || (_near ?? const {}).contains(i)) &&
        (needle.isEmpty ||
            _fold(r.short).contains(needle) ||
            _fold(r.long).contains(needle));
  }

  /// The lines opened lately, as the chips the grid has, narrowed by the
  /// same filters as the grid: a recent line the filter leaves out is not
  /// offered either.
  List<Widget> _recent(BuildContext context) {
    final recent = [
      for (final i in widget.catalog.routesAt(widget.recent))
        if (_kept(i)) i,
    ];
    if (recent.isEmpty) return const [];
    return [
      const SizedBox(height: 10),
      Text(
        txt.recentLines,
        style: material.Theme.of(context).textTheme.labelMedium,
      ),
      const SizedBox(height: 4),
      Wrap(
        spacing: _gap,
        runSpacing: 4,
        children: [
          for (final i in recent)
            RouteChip(
              route: widget.catalog.routes[i],
              watched: widget.picked.contains(i),
              onWatch: () => widget.onToggle(i),
              onLine: () => widget.onOpen(i),
            ),
        ],
      ),
    ];
  }

  /// Grouped by vehicle type, in catalog order: tram 1 and bus 1 are
  /// different lines that would otherwise sit in one undivided grid
  Map<String, List<int>> _groups() {
    final catalog = widget.catalog;
    final groups = <String, List<int>>{};
    for (var i = 0; i < catalog.routes.length; i++) {
      if (_kept(i)) groups.putIfAbsent(catalog.routes[i].type, () => []).add(i);
    }
    return groups;
  }

  Widget _grid() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final MapEntry(key: type, value: shown) in _groups().entries)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                container: true,
                header: true,
                child: Text(
                  txt.kinds[type] ?? type,
                  style: material.Theme.of(context).textTheme.labelMedium,
                ),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: _gap,
                runSpacing: 4,
                children: [for (final i in shown) _chip(i)],
              ),
            ],
          ),
        ),
    ],
  );

  Widget _chip(int i) => RouteChip(
    route: widget.catalog.routes[i],
    watched: widget.picked.contains(i),
    onWatch: () => widget.onToggle(i),
    onLine: () => widget.onOpen(i),
  );
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: material.Theme.of(context).textTheme.bodySmall),
  );
}

/// One line, over the map: its stops one way, with what this route has due at
/// each and where its vehicles are.
class LinePanel extends StatelessWidget {
  const LinePanel({
    super.key,
    required this.catalog,
    required this.live,
    required this.route,
    required this.ways,
    required this.way,
    required this.onWay,
    required this.onStop,
    required this.onBack,
    required this.folded,
    required this.onFold,
    this.departures = _noDepartures,
  });

  static Future<List<int>> _noDepartures(int route, int stop) async => [];

  final Catalog catalog;
  final Live live;
  final int route;

  /// The route's timetabled departures from a stop today, for its hours.
  final Future<List<int>> Function(int route, int stop) departures;

  /// Down to its title alone, so the map shows the line.
  final bool folded;
  final ValueChanged<bool> onFold;

  /// Each way the line runs; empty until the shapes are in.
  final List<Direction> ways;
  final int way;
  final void Function(int way) onWay;
  final void Function(int stop) onStop;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = material.Theme.of(context);
    final line = catalog.routes[route];
    final shown = ways.elementAtOrNull(way);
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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 12, 0),
            child: Row(
              children: [
                IconButton(
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  onPressed: onBack,
                  icon: const Icon(Icons.arrow_back),
                ),
                // Folded, the title opens it again, as a folded journey's
                // strip does
                Expanded(
                  child: InkWell(
                    onTap: folded ? () => onFold(false) : null,
                    borderRadius: BorderRadius.circular(controlRadius),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: kMinInteractiveDimension,
                      ),
                      child: Row(
                        children: [
                          RouteBadge(route: line),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              line.long,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // At the bottom, like the journey: down folds, up opens
                IconButton(
                  tooltip: folded ? txt.showStops : txt.hideStops,
                  onPressed: () => onFold(!folded),
                  icon: Icon(folded ? Icons.expand_less : Icons.expand_more),
                ),
              ],
            ),
          ),
          if (!folded) ..._body(context, shown),
        ],
      ),
    );
  }

  /// Below the title: when it runs, the way, and the stops in order.
  List<Widget> _body(BuildContext context, Direction? shown) {
    final theme = material.Theme.of(context);
    final from = shown?.stops.firstOrNull;
    return [
      if (from != null)
        LineHours(
          key: ValueKey((route, from)),
          load: () => departures(route, from),
        ),
      if (shown?.stops.lastOrNull case final last?)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            // The way named by its last stop, without the stop's code; the
            // swap glyph says a tap turns it, and is gone on a one-way line
            child: Tooltip(
              message: txt.otherWay,
              child: ActionChip(
                avatar: ways.length < 2 ? null : const Icon(Icons.swap_vert),
                label: Text(
                  txt.towards(withoutCode(catalog.stops[last].name)),
                  overflow: TextOverflow.ellipsis,
                ),
                onPressed: ways.length < 2
                    ? null
                    : () => onWay((way + 1) % ways.length),
              ),
            ),
          ),
        ),
      if (ways.isNotEmpty && (shown?.stops.isEmpty ?? true))
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(txt.noLineStops, style: theme.textTheme.bodySmall),
        ),
      if (shown != null)
        Flexible(
          child: AnimatedBuilder(
            animation: live,
            builder: (context, _) => _rows(context, shown.stops),
          ),
        ),
    ];
  }

  Widget _rows(BuildContext context, List<int> stops) {
    final rows = lineRows(stops, live.arrivals, route);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 8),
      children: [
        // A label with its reason behind an ⓘ, not a sentence over the list
        // A heading over times, so none while no row has one
        if (rows.any((r) => r.next != null))
          Align(
            alignment: Alignment.centerLeft,
            // Its own context, so the bubble hangs from the label
            child: Builder(
              builder: (context) => InkWell(
                onTap: () =>
                    explain(context, txt.nextAtStop, txt.nextAtStopWhy),
                borderRadius: BorderRadius.circular(controlRadius),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: kMinInteractiveDimension,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            txt.nextAtStop,
                            style: material.Theme.of(context)
                                .textTheme
                                .bodySmall,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.info_outline, size: infoIconSize),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        // Only a live feed knows nothing more comes: without one the times
        // are missing, not over
        if (rows.isNotEmpty &&
            live.connection == Connection.live &&
            rows.every((r) => r.next == null))
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
            child: Text(
              txt.noMoreToday,
              style: material.Theme.of(context).textTheme.bodySmall,
            ),
          ),
        for (final (:stop, :next, :vehs, :ends) in rows)
          ListTile(
            dense: true,
            visualDensity: VisualDensity.compact,
            // Compact to read down the line, yet a full target to tap
            minTileHeight: kMinInteractiveDimension,
            leading: SizedBox(
              width: 24,
              child: vehs.isEmpty
                  ? const Icon(Icons.circle, size: 6, color: Colors.white38)
                  : Semantics(
                      label: txt.vehicleHere,
                      child: ModeIcon(
                        type: catalog.routes[route].type,
                        size: 18,
                        colour: accent,
                      ),
                    ),
            ),
            title: Text(
              catalog.stops[stop].name,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: next == null
                ? (ends
                      ? Text(
                          txt.lineEnds,
                          style: material.Theme.of(context).textTheme.bodySmall,
                        )
                      : null)
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // A timetable time is greyer, and the clock says why:
                      // still readable, never struck through by faintness
                      if (next.planned)
                        Icon(
                          Icons.schedule,
                          size: 14,
                          color: Colors.white.withValues(alpha: 0.62),
                        ),
                      Text(
                        countdown(next.t),
                        style: TextStyle(
                          color: next.planned
                              ? Colors.white.withValues(alpha: 0.62)
                              : null,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
            onTap: () => onStop(stop),
          ),
      ],
    );
  }
}

/// When a line runs and how often, as plain chips: nothing to tap. Shows
/// nothing until [load] answers, and nothing if it fails.
class LineHours extends StatefulWidget {
  const LineHours({super.key, required this.load});

  final Future<List<int>> Function() load;

  @override
  State<LineHours> createState() => _LineHoursState();
}

class _LineHoursState extends State<LineHours> {
  List<int> _dep = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_fetch());
  }

  Future<void> _fetch() async {
    try {
      final dep = await widget.load();
      if (mounted) setState(() => _dep = dep);
    } catch (_) {
      // without them the line is shown as before, its hours left out
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final h = lineHours(_dep, now);
    if (h == null) return const SizedBox.shrink();
    final style = material.Theme.of(context).textTheme.bodySmall;
    final chips = [
      txt.firstDeparture(clockTime(h.first)),
      txt.lastDeparture(clockTime(h.last), nextDay: lastNextDay(h)),
      if (h.every case final every?) txt.everyMinutes(spanMinutes(every)),
    ];
    return Tooltip(
      message: txt.lineHoursHint,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
        child: Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final c in chips)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  border: Border.all(color: hair),
                  borderRadius: BorderRadius.circular(controlRadius),
                ),
                child: Text(c, style: style),
              ),
          ],
        ),
      ),
    );
  }
}

/// A stop's name without the code the timetable puts after it, "(0123)"
String withoutCode(String name) =>
    name.replaceFirst(RegExp(r'\s*\(\d+\)$'), '');

/// Cyrillic letters that read as Latin ones, folded to the Latin letter: a
/// rider typing the number they were given, on either keyboard layout,
/// finds the line either way
String _fold(String s) {
  var out = s.toLowerCase();
  for (final MapEntry(key: from, value: to) in _lookalikes.entries) {
    out = out.replaceAll(from, to);
  }
  return out;
}

const _lookalikes = {
  'а': 'a',
  'в': 'b',
  'с': 'c',
  'е': 'e',
  'н': 'h',
  'к': 'k',
  'м': 'm',
  'о': 'o',
  'р': 'p',
  'т': 't',
  'х': 'x',
  'і': 'i',
};

/// A menu that opens upward from [button], clear of it and of the tab bar
/// below, as the web's set menu does; it moves nothing. A tap outside or Back
/// closes it. [items] get the way to close it, for a pick.
class UpMenu extends StatefulWidget {
  const UpMenu({
    super.key,
    required this.tooltip,
    required this.items,
    required this.button,
  });

  final String tooltip;
  final List<Widget> Function(VoidCallback close) items;
  final Widget button;

  @override
  State<UpMenu> createState() => _UpMenuState();
}

class _UpMenuState extends State<UpMenu> {
  final _menu = OverlayPortalController();
  final _anchor = GlobalKey();

  /// As wide as the web's, `w-64`
  static const _width = 256.0;

  void _close() {
    if (_menu.isShowing) setState(_menu.hide);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_menu.isShowing,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _close();
    },
    child: OverlayPortal(
      controller: _menu,
      overlayChildBuilder: (context) {
        final box = _anchor.currentContext!.findRenderObject()! as RenderBox;
        final at = box.localToGlobal(Offset.zero) & box.size;
        final screen = MediaQuery.sizeOf(context);
        final top = MediaQuery.paddingOf(context).top + floatingGap;
        final double left = at.left.clamp(
          8.0,
          max(8.0, screen.width - 8 - _width),
        );
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _close,
              ),
            ),
            Positioned(
              left: left,
              bottom: screen.height - at.top + 4,
              width: min(_width, screen.width - 16),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: at.top - 4 - top),
                child: Material(
                  color: panel,
                  elevation: 4,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(controlRadius),
                    side: const BorderSide(color: hair),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: widget.items(_close),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      child: Tooltip(
        message: widget.tooltip,
        child: Semantics(
          button: true,
          expanded: _menu.isShowing,
          child: InkWell(
            key: _anchor,
            customBorder: stadium,
            onTap: () => setState(_menu.isShowing ? _menu.hide : _menu.show),
            child: widget.button,
          ),
        ),
      ),
    ),
  );
}
