/// Door to door: two points, and the ways between them. A ride not resting on a
/// tracked vehicle says so, and why that matters.
library;

export 'end_field.dart' show End;
export 'journey_option.dart' show legNote;

import 'dart:async';

import 'package:flutter/material.dart' hide Theme;
import 'package:flutter/material.dart' as material show Theme;
import 'package:latlong2/latlong.dart';

import 'api.dart';
import 'backups_dialog.dart';
import 'end_field.dart';
import 'eta.dart';
import 'journey_option.dart';
import 'models.dart';
import 'planner.dart';
import 'point_label.dart';
import 'route_badge.dart';
import 'sheets.dart';
import 'strings.dart';
import 'theme.dart';
import 'walk_speed.dart';

class JourneyPanel extends StatefulWidget {
  const JourneyPanel({
    super.key,
    required this.api,
    required this.planner,
    required this.catalog,
    required this.from,
    this.aboard,
    required this.to,
    required this.picking,
    required this.onPick,
    required this.folded,
    required this.onFold,
    required this.onSwap,
    required this.onHere,
    required this.onStop,
    required this.onLine,
    required this.places,
    this.named = const {},
    this.pinned = const [],
    this.onPinStop,
    required this.onSave,
    required this.onPlace,
    required this.onShow,
    required this.onFollow,
    required this.ask,
    required this.onAsked,
  });

  final Api api;

  /// Answers the searches, from the server or from the offline bundle
  final Planner planner;

  final Catalog catalog;
  final LatLng? from;

  /// The journey starts on board this vehicle, in place of [from]; it leaves
  /// now, so there is no time to leave at
  final Aboard? aboard;
  final LatLng? to;

  /// The end waiting on a tap on the map; the panel folds out of its way
  final End? picking;
  final void Function(End? which) onPick;

  /// Folded down to a strip, the map and the option on it in view
  final bool folded;
  final void Function(bool folded) onFold;
  final VoidCallback onSwap;
  final void Function(End which) onHere;
  final void Function(int stop) onStop;

  final void Function(int route) onLine;

  final List<Place> places;

  /// What ends were called where they were chosen, outside the panel
  final Map<LatLng, String> named;

  /// Stops pinned already, for the fields' search rows
  final List<int> pinned;
  final void Function(int stop)? onPinStop;
  final void Function(String name, LatLng at) onSave;
  final void Function(End end, LatLng at) onPlace;

  /// The option picked to be drawn on the map, or null once none is
  final void Function(Journey? journey) onShow;
  final void Function(Journey journey) onFollow;

  /// Search as soon as both ends are set, once, then say so through [onAsked]
  final bool ask;
  final VoidCallback onAsked;

  @override
  State<JourneyPanel> createState() => _JourneyPanelState();
}

class _JourneyPanelState extends State<JourneyPanel>
    with WidgetsBindingObserver {
  List<Journey>? _options;

  /// The ends folded to one summary row: results get the panel's height
  /// and a tap brings the fields back
  bool _editEnds = false;
  Journey? _shown;
  bool _busy = false;
  int _searchVersion = 0;
  String? _failed;

  /// The id to report the options shown by, and what came of reporting them
  String? _report;
  String? _reportSaid;

  /// The answer shown, which names its backups while the server or the bundle
  /// still holds it; the backups fetched as options of their own, by the
  /// option, leg and backup they came from; and the option of the answer's
  /// each was built from
  PlanAnswer? _answer;
  Map<String, Journey> _built = {};
  Map<Journey, int> _from = {};

  /// What the points picked by name were called, so they keep reading so
  final _names = <LatLng, String>{};

  String? _nameOf(LatLng? at) => _names[at] ?? widget.named[at];

  /// What an end is called in the folded summary, resolved as the field
  /// resolves it: a saved place's name, then the name it was given, then
  /// the point's own label - a name held only in [_names] is lost on
  /// reopen, while the end itself is kept
  String _endName(LatLng? at) {
    if (at == null) return txt.findStop;
    for (final p in widget.places) {
      if (p.isAt(at)) return p.name;
    }
    return _nameOf(at) ?? pointLabel(widget.catalog, at);
  }

  /// Unix seconds to leave at; null is now, which is what the server assumes.
  late int? _at = widget.api.leave.open(DateTime.now());

  late Prefer _prefer = widget.api.prefer;
  late Set<String> _avoid = widget.api.avoid;
  late bool _timetable = widget.api.useTimetable;

  /// The order and filters cards in the panel, open one at a time: they stand
  /// above the Find row in the panel's flow instead of closing per tap
  bool _orderOpen = false;
  bool _filtersOpen = false;

  /// km/h on the level, starting from the one kept as the usual.
  late double _speed = widget.api.walkSpeed;

  /// A search asked for is waiting for the frame to end
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _askIfReady();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.api.leave.leftAt(DateTime.now());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final now = DateTime.now();
    if (state == AppLifecycleState.paused) widget.api.leave.leftAt(now);
    if (state == AppLifecycleState.resumed && widget.api.leave.back(now)) {
      _leave(null);
    }
  }

  @override
  void didUpdateWidget(JourneyPanel old) {
    super.didUpdateWidget(old);
    if (old.from != widget.from ||
        old.aboard != widget.aboard ||
        old.to != widget.to ||
        old.catalog != widget.catalog) {
      _forget();
    }
    _askIfReady();
  }

  bool get _ready =>
      (widget.from != null || widget.aboard != null) && widget.to != null;

  /// Searching changes the parent's state, which a build may not do
  void _askIfReady() {
    if (!widget.ask || _asking) return;
    _asking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _asking = false;
      if (!mounted || !widget.ask || !_ready) return;
      widget.onAsked();
      unawaited(_search());
    });
  }

  void _forget() {
    // An answer for the old ends is dropped, and with it any search still
    // running for them: nothing may stay busy for a search that cannot land
    _searchVersion++;
    _busy = false;
    _options = null;
    _failed = null;
    _report = _reportSaid = null;
    _answer = null;
    _built = {};
    _from = {};
    _show(null);
  }

  void _show(Journey? journey) {
    if (journey == _shown) return;
    _shown = journey;
    widget.onShow(journey);
  }

  /// The last day any time of which the server still plans, 30 days ahead
  static const _lastDay = 29;

  DateTime get _leaving => _at == null
      ? DateTime.now()
      : DateTime.fromMillisecondsSinceEpoch(_at! * 1000);

  void _leave(DateTime? at) => setState(() {
    _at = at == null ? null : at.millisecondsSinceEpoch ~/ 1000;
    widget.api.leave.hold(_at);
    _forget();
  });

  /// Keeps the time of day, or leaves now on a day that is today by then.
  Future<void> _pickDay() async {
    final now = DateTime.now();
    final was = _leaving;
    final day = await showDatePicker(
      context: context,
      initialDate: was,
      firstDate: DateUtils.dateOnly(now),
      lastDate: DateUtils.addDaysToDate(now, _lastDay),
    );
    if (day == null) return;
    final at = DateTime(day.year, day.month, day.day, was.hour, was.minute);
    _leave(at.isAfter(now) ? at : null);
  }

  /// A time already past is meant for the next day.
  Future<void> _pickTime() async {
    final was = _leaving;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(was),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null) return;
    var at = DateTime(was.year, was.month, was.day, picked.hour, picked.minute);
    if (at.isBefore(DateTime.now())) at = at.add(const Duration(days: 1));
    _leave(at);
  }

  String _dayName(DateTime at) {
    final today = DateUtils.dateOnly(DateTime.now());
    return switch (DateUtils.dateOnly(at).difference(today).inDays) {
      0 => txt.today,
      1 => txt.tomorrow,
      _ => txt.shortDay(at),
    };
  }

  void _orderBy(Prefer p) {
    setState(() => _prefer = p);
    widget.api.setPrefer(p);
  }

  void _toggleTimetable(bool on, {bool byNote = false}) {
    setState(() => _timetable = on);
    // The same switch as in Settings: one state, kept in both
    unawaited(widget.api.setUseTimetable(on));
    // Shown options may rest on what is now left out: ask again, and
    // supersede a search still in flight that was asked with it on
    if (_options != null || _busy) unawaited(_search(byNote: byNote));
  }

  void _toggleMode(String mode) {
    final next = {..._avoid};
    if (!next.remove(mode)) next.add(mode);
    setState(() => _avoid = next);
    unawaited(widget.api.setAvoid(next));
    // Shown options rode what is now left out: ask again
    if (_options != null) unawaited(_search());
  }

  Future<void> _search({bool byNote = false}) async {
    final from = widget.from;
    final aboard = widget.aboard;
    final to = widget.to;
    if ((from == null && aboard == null) || to == null) return;
    // Both ends the same place: a journey from a place to itself is not one
    if (from != null &&
        (from.latitude - to.latitude).abs() < 0.0001 &&
        (from.longitude - to.longitude).abs() < 0.0001) {
      setState(() {
        _options = const [];
        _editEnds = false;
        _busy = false;
        _failed = null;
      });
      return;
    }
    final mine = ++_searchVersion;
    setState(() {
      _busy = true;
      _failed = null;
      _isAskedByNote = byNote;
      // Set before it passed, it is no time to leave at any more
      if (_at != null && !_leaving.isAfter(DateTime.now())) {
        _at = null;
        widget.api.leave.hold(null);
      }
      _isTooFar =
          aboard == null && _leaving.difference(DateTime.now()) > _tracked;
    });
    try {
      final got = await widget.planner.plan(
        from,
        to,
        aboard: aboard,
        at: aboard == null ? _at : null,
        speed: _speed,
        hurry: widget.api.hurrySpeed,
        avoid: _avoid,
        close: widget.api.closeOptions,
        timetable: _timetable,
      );
      if (!mounted || mine != _searchVersion) return;
      setState(() {
        _options = got.options;
        _editEnds = false;
        _report = got.report;
        _reportSaid = null;
        _answer = got;
        _built = {};
        _from = {};
      });
      _show(null);
    } catch (e) {
      if (!mounted || mine != _searchVersion) return;
      final preparing = e is ApiError && e.preparing;
      // Options the failed search was to replace must not stay selectable
      // under the settings the failed search ran with
      setState(() {
        _failed = preparing ? txt.plannerPreparing : widget.api.failure(e);
        _options = null;
        _answer = null;
        _built = {};
        _from = {};
      });
      _show(null);
    } finally {
      if (mounted && mine == _searchVersion) setState(() => _busy = false);
    }
  }

  /// Draws [pick] of option [j]: the journey itself, the option riding the
  /// same, or else that way fetched and listed as an option of its own.
  /// Answers what went wrong, if anything did.
  Future<String?> _takeWay(Journey j, WayPick? pick) async {
    if (pick == null) return _showNow(j);
    final options = _options ?? const <Journey>[];
    final riding = j.legs[pick.leg].backups[pick.n].option;
    if (riding >= 0) return _showNow(options[riding]);
    final kept = _answer;
    final option = _from[j] ?? options.indexOf(j);
    final way = '$option ${pick.leg} ${pick.n}';
    var got = _built[way];
    if (got == null) {
      if (kept == null) return txt.searchAgain;
      try {
        got = await widget.planner.backup(kept, option, pick.leg, pick.n);
      } catch (e) {
        return widget.api.failure(e);
      }
      // a search made meanwhile has options of its own
      if (!mounted || !identical(_answer, kept)) return null;
      _built[way] = got;
      _from[got] = option;
      _options = [...options, got];
    }
    return _showNow(got);
  }

  /// Shows [j], folding the panel out of the way of it on the map.
  String? _showNow(Journey j) {
    setState(() => _show(j));
    widget.onFold(true);
    return null;
  }

  Future<void> _sendReport() async {
    final id = _report!;
    final note = await askName(context, txt.reportNote, action: txt.send);
    if (note == null) return;
    String? failed;
    try {
      await widget.api.reportPlan(id, note);
    } catch (e) {
      failed = widget.api.failure(e);
    }
    if (!mounted || id != _report) return;
    setState(() {
      if (failed == null) _report = null;
      _reportSaid = failed ?? txt.reported;
    });
  }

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
    child: switch (widget.picking) {
      final End end => _Picking(end: end, onCancel: () => widget.onPick(null)),
      null when widget.folded => _Folded(
        shown: _shown,
        catalog: widget.catalog,
        onOpen: () => widget.onFold(false),
      ),
      null => _open(context),
    },
  );

  Widget _open(BuildContext context) {
    final aboard = widget.aboard;
    final ready = _ready;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_options != null && !_editEnds)
            _endsSummary(context)
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    children: [
                      for (final end in End.values)
                        EndField(
                          end: end,
                          at: end == End.from ? widget.from : widget.to,
                          aboard: end == End.from ? aboard : null,
                          api: widget.api,
                          catalog: widget.catalog,
                          onPick: () => widget.onPick(end),
                          onHere: () => widget.onHere(end),
                          name: _nameOf(
                            end == End.from ? widget.from : widget.to,
                          ),
                          places: widget.places,
                          pinned: widget.pinned,
                          onPinStop: widget.onPinStop,
                          onPlace: (at, name) {
                            if (name != null) _names[at] = name;
                            widget.onPlace(end, at);
                          },
                          onSave: widget.onSave,
                        ),
                    ],
                  ),
                ),
                Column(
                  children: [
                    if (_options != null)
                      IconButton(
                        onPressed: () => setState(() => _editEnds = false),
                        icon: const Icon(Icons.check),
                        tooltip: txt.done,
                      )
                    else
                      IconButton(
                        onPressed: () => widget.onFold(true),
                        icon: const Icon(Icons.expand_more),
                        tooltip: txt.hidePanel,
                      ),
                    IconButton(
                      onPressed: aboard == null ? widget.onSwap : null,
                      icon: const Icon(Icons.swap_vert),
                      tooltip: txt.swap,
                    ),
                  ],
                ),
              ],
            ),
            _when(),
          ],
          if (_failed != null)
            _said(
              Text(
                _failed!,
                style: TextStyle(
                  color: material.Theme.of(context).colorScheme.error,
                ),
              ),
            ),
          if (_options != null) Flexible(child: _results()),
          if (_orderOpen) _orderCard(),
          if (_filtersOpen) _filtersCard(),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: ready && !_busy ? _search : null,
                  child: Text(
                    _busy ? txt.searching : txt.findJourney,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: _filtersTrigger(),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 150),
                child: _orderTrigger(),
              ),
            ],
          ),

          if (_options != null && _reportSaid != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _reportSaid!,
                style: material.Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (_options != null && _report != null)
            TextButton.icon(
              onPressed: _sendReport,
              icon: const Icon(Icons.flag_outlined),
              label: Text(txt.report),
            ),
        ],
      ),
    );
  }

  /// The ends in one row once results stand: the options get the
  /// panel's height, and a tap brings the fields back
  Widget _endsSummary(BuildContext context) {
    final from = widget.aboard != null ? txt.aboard : _endName(widget.from);
    final to = _endName(widget.to);
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: () => setState(() => _editEnds = true),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                '$from → $to',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: material.Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ),
        ),
        IconButton(
          onPressed: () => setState(() => _editEnds = true),
          icon: const Icon(Icons.edit_outlined),
          tooltip: txt.editEnds,
        ),
        IconButton(
          onPressed: () => widget.onFold(true),
          icon: const Icon(Icons.expand_more),
          tooltip: txt.hidePanel,
        ),
      ],
    );
  }

  /// The chips' shape, the same as the fields' above them
  static const _pill = StadiumBorder();

  /// When to set off - unless already on board - and how to rank the options.
  Widget _when() => Row(
    children: [
      if (widget.aboard == null) ...[
        SizedBox(
          width: 76,
          child: RowLabel(text: txt.departAt, icon: Icons.schedule),
        ),
        Tooltip(
          message: txt.leaveOn,
          child: ActionChip(
            label: Text(_dayName(_leaving)),
            onPressed: _pickDay,
            shape: _pill,
          ),
        ),
        const SizedBox(width: 8),
        InputChip(
          label: Text(_at == null ? txt.now : clockTime(_at!)),
          shape: _pill,
          onPressed: _pickTime,
          // The ✕ clears the time only: the day it was set for stays picked
          onDeleted: _at == null
              ? null
              : () {
                  final now = DateTime.now();
                  final day = _leaving;
                  final kept = DateTime(
                    day.year,
                    day.month,
                    day.day,
                    now.hour,
                    now.minute,
                  );
                  _leave(kept.isAfter(now) ? kept : null);
                },
        ),
      ],
    ],
  );

  /// How the options are ordered - and nothing else. What may be ridden
  /// (the timetable, the vehicle types, the walking pace) lives in the card
  /// beside it, open at a time in the panel's flow rather than a popup that
  /// closes on every tap: mixing the two made the sort button a grab-bag
  /// nobody could predict.
  void _toggleOrderCard() => setState(() {
    _orderOpen = !_orderOpen;
    if (_orderOpen) _filtersOpen = false;
  });

  void _toggleFiltersCard() => setState(() {
    _filtersOpen = !_filtersOpen;
    if (_filtersOpen) _orderOpen = false;
  });

  /// The filters trigger's one word for what is left out, so the state reads
  /// without opening the card; the full sentence stays in its tooltip
  String _filtersWord() {
    if (!_timetable) return txt.noTimetable;
    if (_avoid.isEmpty) return txt.filtersAll;
    if (_avoid.length == 1) return txt.kinds[_avoid.first] ?? _avoid.first;
    return txt.leftOutCount(_avoid.length);
  }

  void _setSpeed(double v) {
    setState(() {
      _speed = v;
      _forget();
    });
    // The planner's pace is the setting's pace: kept, not per search
    unawaited(widget.api.setWalkSpeed(v));
  }

  Widget _card(Widget child) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: material.Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Material(type: MaterialType.transparency, child: child),
    ),
  );

  Widget _orderTrigger() => Tooltip(
    message: '${txt.preferBy}: ${txt.prefer(_prefer)}',
    child: TextButton.icon(
      onPressed: _toggleOrderCard,
      icon: Badge(
        isLabelVisible: _prefer != Prefer.fastest,
        smallSize: 6,
        backgroundColor: Colors.amber,
        child: const Icon(Icons.sort),
      ),
      label: Text(txt.prefer(_prefer), overflow: TextOverflow.ellipsis),
    ),
  );

  Widget _filtersTrigger() => Tooltip(
    message: [
      txt.modesHeading,
      if (_avoid.isNotEmpty)
        txt.leftOut([for (final m in _avoid) txt.kinds[m] ?? m].join(', ')),
      if (!_timetable) '${txt.useTimetable}: ${txt.off}',
    ].join('. '),
    child: TextButton.icon(
      onPressed: _toggleFiltersCard,
      icon: Badge(
        isLabelVisible: _avoid.isNotEmpty || !_timetable,
        smallSize: 6,
        backgroundColor: Colors.amber,
        child: const Icon(Icons.tune),
      ),
      label: Text(_filtersWord(), overflow: TextOverflow.ellipsis),
    ),
  );

  Widget _orderCard() => _card(
    Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final p in Prefer.values)
          ListTile(
            dense: true,
            title: Text(txt.prefer(p)),
            trailing: p == _prefer ? const Icon(Icons.check) : null,
            selected: p == _prefer,
            onTap: () {
              _orderBy(p);
              setState(() => _orderOpen = false);
            },
          ),
      ],
    ),
  );

  Widget _filtersCard() => _card(
    Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          dense: true,
          title: Text(txt.useTimetable),
          value: _timetable,
          onChanged: _toggleTimetable,
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Text(
            txt.modesHeading,
            style: material.Theme.of(context).textTheme.labelMedium,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final m in modes)
                FilterChip(
                  label: Text(txt.kinds[m] ?? m),
                  selected: !_avoid.contains(m),
                  // The last type left cannot go: there would be nothing to ride
                  onSelected:
                      (_avoid.contains(m) || _avoid.length < modes.length - 1)
                      ? (_) => _toggleMode(m)
                      : null,
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
          child: Row(
            children: [
              RowLabel(text: txt.walkSpeed, icon: Icons.directions_walk),
              SpeedStepper(kmh: _speed, onChanged: _setSpeed),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: Text(
            txt.savedForNextTime,
            style: material.Theme.of(context).textTheme.bodySmall?.copyWith(
              color: material.Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    ),
  );

  /// How far ahead a tracked vehicle is predicted (`replay.HORIZON`)
  static const _tracked = Duration(minutes: 45);

  /// The last search left later than any vehicle is tracked
  bool _isTooFar = false;

  /// The last search was asked for by the warning's button
  bool _isAskedByNote = false;

  /// Why nothing to ride was found, if there is more to say than that. With
  /// the timetable off, also the way out: it is never turned on unasked.
  /// Nothing is known to be missing until the search running answers, so the
  /// warning hides meanwhile, and keeps its room for the options not to jump
  Widget? _note() {
    if (_options!.any((j) => j.rides > 0)) return null;
    final without = _avoid.isEmpty
        ? ''
        : '. ${txt.leftOut([for (final m in _avoid) txt.kinds[m] ?? m].join(', '))}';
    if (_timetable) {
      return _isAskedByNote && !_busy
          ? _said(Text('${txt.onNoRide}$without'))
          : null;
    }
    const amber = TextStyle(color: Colors.amber);
    return Visibility(
      visible: !_busy,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: _said(
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Row(
              spacing: 8,
              children: [
                const Icon(Icons.warning_amber, color: Colors.amber, size: 20),
                Expanded(
                  child: Text(
                    '${_isTooFar ? txt.offTooFar : txt.offNoRide}$without',
                    style: amber,
                  ),
                ),
              ],
            ),
            TextButton(
              onPressed: () => _toggleTimetable(true, byNote: true),
              child: Text(txt.useTimetable),
            ),
          ],
        ),
      ),
    );
  }

  /// [child], read out as it appears
  Widget _said(Widget child) => Semantics(
    liveRegion: true,
    child: Padding(padding: const EdgeInsets.only(top: 8), child: child),
  );

  Widget _results() {
    final options = _options!;
    if (options.isEmpty) {
      final from = widget.from;
      final to = widget.to;
      final sameEnd =
          from != null &&
          to != null &&
          (from.latitude - to.latitude).abs() < 0.0001 &&
          (from.longitude - to.longitude).abs() < 0.0001;
      if (sameEnd) return _said(Text(txt.alreadyThere));
      return SingleChildScrollView(
        child:
            _note() ??
            (_busy ? const SizedBox.shrink() : _said(Text(txt.noJourney))),
      );
    }
    final ranked = _prefer.ranked(options);
    final note = _note();
    return ListView.builder(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      itemCount: ranked.length + (note == null ? 0 : 1),
      itemBuilder: (_, n) {
        if (note != null && n == 0) return note;
        final i = note == null ? n : n - 1;
        return JourneyOption(
          key: ObjectKey(ranked[i]),
          journey: ranked[i],
          shown: ranked[i] == _shown,
          onShow: () =>
              setState(() => _show(ranked[i] == _shown ? null : ranked[i])),
          prefer: _prefer,
          place: (i) => ranked.indexOf(options[i]) + 1,
          catalog: widget.catalog,
          onStop: widget.onStop,
          onLine: widget.onLine,
          onWay: (pick) => _takeWay(ranked[i], pick),
          onFollow: () => widget.onFollow(ranked[i]),
        );
      },
    );
  }
}

/// The panel while an end waits on a tap on the map.
class _Picking extends StatelessWidget {
  const _Picking({required this.end, required this.onCancel});

  final End end;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
    child: Row(
      children: [
        SizedBox(
          width: 76,
          child: RowLabel(text: endLabel(end), icon: endIcon(end)),
        ),
        Expanded(child: Text(txt.tapMap)),
        IconButton(
          onPressed: onCancel,
          icon: const Icon(Icons.close),
          tooltip: MaterialLocalizations.of(context).cancelButtonLabel,
        ),
      ],
    ),
  );
}

/// The panel folded to a strip: the option on the map, if one is, in brief.
class _Folded extends StatelessWidget {
  const _Folded({
    required this.shown,
    required this.catalog,
    required this.onOpen,
  });

  final Journey? shown;
  final Catalog catalog;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = material.Theme.of(context).textTheme;
    final j = shown;
    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        child: Row(
          children: [
            if (j == null)
              Expanded(child: Text(txt.plan, style: theme.titleMedium))
            else ...[
              Text(
                txt.minutes(shownSpanMinutes(j.dep, j.arr)),
                style: theme.titleMedium,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final leg in j.legs)
                        if (catalog.routeAt(leg.route) case final route?)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: RouteBadge(route: route, fontSize: 11),
                          ),
                    ],
                  ),
                ),
              ),
            ],
            IconButton(
              onPressed: onOpen,
              icon: const Icon(Icons.expand_less),
              tooltip: txt.showPanel,
            ),
          ],
        ),
      ),
    );
  }
}
