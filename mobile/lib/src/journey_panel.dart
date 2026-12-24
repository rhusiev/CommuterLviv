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
import 'here.dart';
import 'eta.dart';
import 'journey_option.dart';
import 'journey_options.dart';
import 'leave.dart';
import 'leave_picker.dart';
import 'legs.dart' show samePlan, sameRides;
import 'models.dart';
import 'planner.dart';
import 'point_label.dart';
import 'route_badge.dart';
import 'sheets.dart';
import 'strings.dart';
import 'theme.dart';

class JourneyPanel extends StatefulWidget {
  const JourneyPanel({
    super.key,
    required this.api,
    required this.planner,
    required this.catalog,
    required this.from,
    this.aboard,
    required this.to,
    this.inSight = true,
    this.following,
    this.followingLive,
    required this.picking,
    required this.onPick,
    required this.folded,
    required this.onFold,
    required this.onSwap,
    required this.onHere,
    this.here,
    required this.onStop,
    required this.onLine,
    required this.places,
    this.named = const {},
    this.pinned = const [],
    this.onPinStop,
    required this.onSave,
    required this.onPlace,
    required this.onShow,
    this.onFound,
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

  /// Whether its tab is up: it stays built under another tab, and an hour out
  /// of sight there makes the leave time now again, as a closed app does
  final bool inSight;

  /// The journey followed, if any: what is found is kept as it was chosen
  /// from, and its option is marked
  final Journey? following;

  /// [following] with its times made live, as the follow card says them
  final Journey? followingLive;

  /// The end waiting on a tap on the map; the panel folds out of its way
  final End? picking;
  final void Function(End? which) onPick;

  /// Folded down to a strip, the map and the option on it in view
  final bool folded;
  final void Function(bool folded) onFold;
  final VoidCallback onSwap;
  final void Function(End which) onHere;

  /// Where the phone is, for the stops near it in an end's search
  final Here? here;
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

  /// Options were found and none is open: the map frames them all
  final void Function(List<Journey> options)? onFound;

  /// Follows [journey], walked at [speed] km/h, the pace it was planned at
  final void Function(Journey journey, double speed, bool timetable) onFollow;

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
    return _nameOf(at) ?? placeLabel(widget.catalog, at);
  }

  /// The day and time to leave as set; null is now.
  late Leaving? _leaving = widget.api.leave.open(DateTime.now());

  /// What that comes to: unix seconds to leave at, or null for now - which
  /// is what the server assumes - unless it waits for a time to be set.
  int? get _at => switch (leaveAt(_leaving, DateTime.now())) {
    LeaveAtTime(:final at) => at,
    _ => null,
  };

  /// The time field holds what is not a time.
  bool _badTime = false;

  /// No search goes while the leave time is not one yet.
  bool get _timeWaits =>
      widget.aboard == null &&
      (_badTime ||
          switch (leaveAt(_leaving, DateTime.now())) {
            LeaveNeedsTime() || LeavePassed() => true,
            _ => false,
          });

  /// Find waits for what the foot says: a time mistyped is said at its field.
  bool get _footWaits => _timeWaits && !_badTime;

  late Prefer _prefer = widget.api.prefer;
  late Set<String> _avoid = widget.api.avoid;

  /// Whether this journey may ride the timetable alone. As the pace, it
  /// starts as the settings say and never changes them: turned off for one
  /// journey, it went on leaving rides out of every later one
  late bool _timetable = widget.api.useTimetable;

  /// km/h on the level for this journey. It starts at the usual pace from
  /// the settings and never changes it: the usual pace is how the rider
  /// walks, this one how they feel now. It lasts while the planner is open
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
    // Under another tab it is out of sight already, counted from then
    if (!widget.inSight) return;
    if (state == AppLifecycleState.paused) widget.api.leave.leftAt(now);
    if (state == AppLifecycleState.resumed) _back(now);
  }

  /// How long the panel may be out of sight before options found to leave now
  /// are asked for again: chosen, not derived - a wait read off them is a
  /// minute out by then
  static const _renewAfter = Duration(minutes: 1);

  /// In sight again: long away, it starts over; a minute away, options found
  /// to leave now are found again, as their waits no longer hold - unless one
  /// is followed, which a new list would lose among others. [later]
  /// while the parent builds, as either is a setState of its own
  void _back(DateTime now, {bool later = false}) {
    final gone = widget.api.leave.gone(now);
    final long = widget.api.leave.back(now);
    void act() {
      if (long) {
        _away();
      } else if (widget.following == null &&
          leaveAt(_leaving, now) is LeaveNow &&
          _options != null &&
          gone >= _renewAfter) {
        unawaited(_search(reopen: _shown));
      }
    }

    if (!later) return act();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) act();
    });
  }

  @override
  void didUpdateWidget(JourneyPanel old) {
    super.didUpdateWidget(old);
    if (old.inSight != widget.inSight) {
      final now = DateTime.now();
      if (!widget.inSight) {
        widget.api.leave.leftAt(now);
      } else {
        _back(now, later: true);
      }
    }
    if (old.from != widget.from ||
        old.aboard != widget.aboard ||
        old.to != widget.to ||
        old.catalog != widget.catalog) {
      // The parent is building the new props: its reaction to the shown
      // journey changes is a setState of its own, which a build may not do
      _forget(deferNotify: true);
      if (_swapped && _ready) {
        // A build may not search, as above
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _ready) unawaited(_search());
        });
      }
    }
    _swapped = false;
    _askIfReady();
  }

  /// Set by a swap while options stood: the reversed journey is searched at
  /// once, not left for Find
  bool _swapped = false;

  bool get _ready =>
      (widget.from != null || widget.aboard != null) && widget.to != null;

  /// Both ends the same place: Find waits and says so, rather than going
  /// grey with no reason
  bool get _sameEnds {
    final from = widget.from;
    final to = widget.to;
    return from != null &&
        to != null &&
        widget.aboard == null &&
        (from.latitude - to.latitude).abs() < 0.0001 &&
        (from.longitude - to.longitude).abs() < 0.0001;
  }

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

  void _forget({bool deferNotify = false}) {
    // An answer for the old ends is dropped, and with it any search still
    // running for them: nothing may stay busy for a search that cannot land
    _searchVersion++;
    _busy = false;
    _isAskedByNote = false;
    _options = null;
    _failed = null;
    _report = _reportSaid = null;
    _answer = null;
    _built = {};
    _from = {};
    if (!deferNotify) {
      _show(null);
      return;
    }
    final wasShown = _shown != null;
    _shown = null;
    if (!wasShown) return;
    // The parent is told once the frame that rebuilt these props has ended
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // A journey shown meanwhile has already told it what is drawn now
      if (mounted && _shown == null) widget.onShow(null);
    });
  }

  void _show(Journey? journey) {
    if (journey == _shown) return;
    _shown = journey;
    widget.onShow(journey);
  }

  /// When the search leaves, as a time: now when none is set
  DateTime get _leaveTime => _at == null
      ? DateTime.now()
      : DateTime.fromMillisecondsSinceEpoch(_at! * 1000);

  /// Long out of sight: the leave time is now again, and this journey's own
  /// pace and timetable choice go back to the usual ones in Settings
  void _away() {
    _speed = widget.api.walkSpeed;
    _timetable = widget.api.useTimetable;
    _leave(null);
  }

  void _leave(Leaving? leaving) => setState(() {
    _leaving = leaving;
    widget.api.leave.hold(leaving);
    _forget();
  });

  String _dayName(DateTime at) {
    final today = DateUtils.dateOnly(DateTime.now());
    return switch (DateUtils.dateOnly(at).difference(today).inDays) {
      0 => txt.today,
      1 => txt.tomorrow,
      _ => txt.shortDay(at),
    };
  }

  void _toggleTimetable(bool on, {bool byNote = false}) {
    setState(() => _timetable = on);
    // Shown options may rest on what is now left out: ask again, and
    // supersede a search still in flight that was asked with it on
    if (_options != null || _busy) unawaited(_search(byNote: byNote));
  }

  void _setAvoid(Set<String> next) {
    setState(() => _avoid = next);
    unawaited(widget.api.setAvoid(next));
    // Shown options rode what is now left out: ask again
    if (_options != null) unawaited(_search());
  }

  /// [reopen] is the option open before: an option riding the same in the
  /// answer opens in its place
  Future<void> _search({bool byNote = false, Journey? reopen}) async {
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
      // Once the timetable was turned on for nothing to ride, a search again
      // with it on still says so: a second Find left a bare "Walk all the way"
      _isAskedByNote = byNote || (_isAskedByNote && _timetable);
      // Set before it passed, it is no time to leave at any more
      if (_leaving?.time != null && _at == null) {
        _leaving = null;
        widget.api.leave.hold(null);
      }
      _isTooFar =
          aboard == null && _leaveTime.difference(DateTime.now()) > _tracked;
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
      final same = reopen == null
          ? null
          : got.options.where((o) => sameRides(o, reopen)).firstOrNull;
      setState(() => _show(same));
      if (same == null && got.options.isNotEmpty) {
        widget.onFound?.call(got.options);
      }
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
        ends: _ready
            ? '${widget.aboard != null ? txt.aboard : _endName(widget.from)} '
                  '→ ${_endName(widget.to)}'
            : null,
        catalog: widget.catalog,
        onOpen: () => widget.onFold(false),
      ),
      null => _open(context),
    },
  );

  Widget _open(BuildContext context) {
    final aboard = widget.aboard;
    final ready = _ready && !_sameEnds;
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
                          here: widget.here,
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
                      onPressed: aboard == null
                          ? () {
                              _swapped = _options != null;
                              widget.onSwap();
                            }
                          : null,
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
          // Editing the ends hides the options: the fields drop to the
          // panel's foot, within reach, instead of standing above the list
          if (_options != null && !_editEnds) Flexible(child: _results()),
          const SizedBox(height: 8),
          // The options over Find, a row of their own: beside it, the
          // order's name and the tags of what is changed were cut
          _optionsTrigger(),
          const SizedBox(height: 4),
          SizedBox(
            width: double.infinity,
            // Disabled, it says what enables it; once results stand,
            // searching again is the quiet act and following leads
            child: Tooltip(
              message: ready && !_timeWaits || _busy ? '' : _waitsFor,
              child: FilledButton.icon(
                onPressed: ready && !_busy && !_timeWaits ? _search : null,
                // Once options stand it is the quiet act, as on the web:
                // the raised fill, its text white and its glyph, apart
                // from a disabled grey
                style: _options != null ? _quiet : null,
                icon: _options != null
                    ? const Icon(Icons.search, size: 18)
                    : null,
                label: Text(
                  _busy ? txt.searching : txt.findJourney,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
          // Disabled, Find keeps its name and this says what enables it
          // Its row is kept until options stand, so setting the second end
          // moves nothing under a tap: Find stayed put for the eye but not the
          // finger
          if (_options == null || (!ready && !_busy) || _timeWaits)
            Visibility(
              visible: (!ready || _footWaits) && !_busy,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _waitsFor,
                  style: material.Theme.of(context).textTheme.bodySmall
                      ?.copyWith(
                        color: widget.aboard != null
                            ? null
                            : leaveAt(_leaving, DateTime.now()) is LeavePassed
                            ? Colors.amber.shade300
                            : null,
                      ),
                ),
              ),
            ),

          if (_options != null && _reportSaid != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _reportSaid!,
                style: material.Theme.of(context).textTheme.bodySmall,
              ),
            ),
          // A button that says what it sends and to whom, as the web's
          if (_options != null && _report != null)
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                onPressed: _sendReport,
                icon: const Icon(Icons.flag_outlined),
                label: Text(txt.report),
              ),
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
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: kMinInteractiveDimension,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '$from → $to',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: material.Theme.of(context).textTheme.bodyMedium,
                    ),
                    // A time set earlier must not pass for now: a journey two
                    // days off read as today's
                    if (widget.aboard == null && _at != null)
                      Row(
                        spacing: 4,
                        children: [
                          Icon(
                            Icons.schedule,
                            size: 14,
                            color: material.Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.color,
                          ),
                          Flexible(
                            child: Text(
                              '${_dayName(_leaveTime)} ${clockTime(_at!)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: material.Theme.of(context)
                                  .textTheme
                                  .bodySmall,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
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

  /// Every act but the one the panel leads to: the web's `btn-quiet`.
  static final _quiet = FilledButton.styleFrom(
    backgroundColor: raised.withValues(alpha: 0.7),
    foregroundColor: Colors.white,
  );

  /// Why Find waits, said under it: what is wrong with the time first, as it
  /// is just set, then the ends, both set to one place, then a time still to
  /// set. A time mistyped is
  /// said under its field.
  String get _waitsFor =>
      widget.aboard == null && leaveAt(_leaving, DateTime.now()) is LeavePassed
      ? txt.pastTimeFirst
      : !_ready
      ? txt.setBothEnds
      : _sameEnds
      ? txt.sameEnds
      : switch (leaveAt(_leaving, DateTime.now())) {
          LeaveNeedsTime() => txt.setTimeFirst,
          LeavePassed() => txt.pastTimeFirst,
          _ => txt.setBothEnds,
        };

  /// When to set off, unless already on board.
  Widget _when() => widget.aboard != null
      ? const SizedBox.shrink()
      : LeavePicker(
          leaving: _leaving,
          onLeaving: _leave,
          onBad: (bad) {
            if (mounted && bad != _badTime) setState(() => _badTime = bad);
          },
          label: SizedBox(
            width: 76,
            child: RowLabel(text: txt.departAt, icon: Icons.schedule),
          ),
        );

  /// What the options trigger and a screen reader say of the choices: the
  /// order, what is ridden, the timetable when it is off, and the pace when
  /// it is not the usual one
  String _optionsSaid() => [
    txt.prefer(_prefer),
    if (_avoid.isNotEmpty) _ridden(),
    if (!_timetable) txt.noTimetable,
    if (_speed != widget.api.walkSpeed) txt.kmh(_speed),
  ].join('. ');

  /// What is ridden, by what is included: "Trams only", "All but buses"
  String _ridden() {
    final ridden = [
      for (final m in modes)
        if (!_avoid.contains(m)) m,
    ];
    if (ridden.length == 1) return txt.onlyKind(ridden.single);
    return txt.allBut([
      for (final m in modes)
        if (_avoid.contains(m)) m,
    ]);
  }

  void _setSpeed(double v) {
    setState(() => _speed = v);
    // Shown options were walked at the old pace: ask again
    if (_options != null || _busy) unawaited(_search());
  }

  void _setPrefer(Prefer p) {
    setState(() => _prefer = p);
    widget.api.setPrefer(p);
  }

  Future<void> _openOptions() => showFloatingSheet<void>(
    context,
    (_) => JourneyOptions(
      prefer: _prefer,
      onPrefer: _setPrefer,
      avoid: _avoid,
      onAvoid: _setAvoid,
      timetable: _timetable,
      onTimetable: _toggleTimetable,
      speed: _speed,
      usualSpeed: widget.api.walkSpeed,
      onSpeed: _setSpeed,
    ),
    scrollControlled: true,
  );

  /// The order by name, the types still ridden by their icons once some are
  /// left out, and a pace off the usual and the timetable off each as a
  /// short tag in words, where a dot only said "something". The sentence is
  /// the tooltip and what a screen reader says. The web's
  /// `JourneyOptionsButton` is the same
  Widget _optionsTrigger() => Tooltip(
    message: _optionsSaid(),
    excludeFromSemantics: true,
    child: Semantics(
      label: '${txt.journeyOptions}: ${_optionsSaid()}',
      excludeSemantics: true,
      button: true,
      // The label replaces the button's own, so its action must be given too
      onTap: _openOptions,
      child: FilledButton(
        onPressed: _openOptions,
        style: _quiet.copyWith(
          alignment: Alignment.centerLeft,
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 14),
          ),
        ),
        child: Row(
          spacing: 6,
          children: [
            const Icon(Icons.tune, size: 20),
            Flexible(
              child: Text(
                txt.prefer(_prefer),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (_avoid.isNotEmpty)
              for (final m in modes)
                if (!_avoid.contains(m)) ModeIcon(type: m, size: 18),
            if (_speed != widget.api.walkSpeed) _Tag(txt.kmh(_speed)),
            if (!_timetable) _Tag(txt.noTimetable),
          ],
        ),
      ),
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
      if (_busy) return null;
      if (_isAskedByNote) return _said(Text('${txt.onNoRide}$without'));
      // Only a walk: said above it, so the walk does not read as the plan
      // for a ride that was missed. Nothing at all is "No journey found"
      return _options!.isEmpty ? null : _said(Text('${txt.noRideNow}$without'));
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
            // A button, as on the web: bare text read as a note
            FilledButton(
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
    // A long list puts the ends' Edit, at its head, out of a thumb's reach:
    // the foot has it too, under the list rather than at its end, so an
    // option open never scrolls it out of sight
    final edit = ranked.length > 2 || _shown != null;
    final list = ListView.builder(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      itemCount: ranked.length + (note == null ? 0 : 1),
      itemBuilder: (_, n) {
        if (note != null && n == 0) return note;
        final i = note == null ? n : n - 1;
        final listed = listedAs(
          ranked[i],
          widget.following,
          widget.followingLive,
        );
        // Searching again, the times found before no longer hold: they keep
        // their room, so nothing moves, but are not shown
        return Visibility(
          key: ObjectKey(ranked[i]),
          visible: !_busy,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: JourneyOption(
            journey: listed.journey,
            followed: listed.followed,
            shown: ranked[i] == _shown,
            onShow: () =>
                setState(() => _show(ranked[i] == _shown ? null : ranked[i])),
            prefer: _prefer,
            place: (i) => ranked.indexOf(options[i]) + 1,
            catalog: widget.catalog,
            onStop: widget.onStop,
            onLine: widget.onLine,
            onWay: (pick) => _takeWay(ranked[i], pick),
            onFollow: () => widget.onFollow(ranked[i], _speed, _timetable),
            destination: _endName(widget.to),
          ),
        );
      },
    );
    if (!edit) return list;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(child: list),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: FilledButton.icon(
            onPressed: () => setState(() => _editEnds = true),
            style: _quiet,
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: Text(txt.editEnds),
          ),
        ),
      ],
    );
  }
}

/// How option [j] is listed while [following] is followed: as the journey
/// followed, with the live times the follow card says rather than those it
/// was planned with, when it is that journey; else as it was found
({Journey journey, bool followed}) listedAs(
  Journey j,
  Journey? following,
  Journey? followingLive,
) {
  final followed =
      following != null && (identical(j, following) || samePlan(j, following));
  return (journey: followed ? (followingLive ?? j) : j, followed: followed);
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
    required this.ends,
    required this.catalog,
    required this.onOpen,
  });

  final Journey? shown;

  /// The ends in brief, when both are set and no option is shown
  final String? ends;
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
              Expanded(
                child: Text(
                  ends ?? txt.plan,
                  style: theme.titleMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              )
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

/// A choice off its default, named on the options' trigger.
class _Tag extends StatelessWidget {
  const _Tag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Colors.white24),
    ),
    child: Text(
      text,
      maxLines: 1,
      softWrap: false,
      style: material.Theme.of(context).textTheme.labelSmall,
    ),
  );
}
