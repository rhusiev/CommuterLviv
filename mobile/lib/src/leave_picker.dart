/// When to leave: a time typed on the 24 h clock or stepped by quarters, and
/// under it the day as three chips - Today, Tomorrow and a later day from a
/// list. The web's `Leave.tsx` is the same control.
library;

import 'package:flutter/material.dart' hide Theme;
import 'package:flutter/material.dart' as material show Theme;
import 'package:flutter/services.dart';

import 'leave.dart';
import 'sheets.dart';
import 'strings.dart';
import 'theme.dart';

/// The day and the time are set apart: a day picked brings no time, and a
/// time cleared keeps its day. Today with no time is now, which stays the
/// present; a later day with no time waits for one, and says so in the field.
/// Nothing here opens the platform's pickers: their modal dialogs, a dial
/// and a calendar, lost first-time riders. [label] heads the time's row; the
/// chips take the panel's width, as three in the label's column were cut short.
class LeavePicker extends StatefulWidget {
  const LeavePicker({
    super.key,
    required this.leaving,
    required this.onLeaving,
    required this.label,
    this.onBad,
  });

  final Leaving? leaving;
  final ValueChanged<Leaving?> onLeaving;
  final Widget label;

  /// Whether the field holds text left as typed that is not a time.
  final ValueChanged<bool>? onBad;

  @override
  State<LeavePicker> createState() => _LeavePickerState();
}

class _LeavePickerState extends State<LeavePicker> {
  /// Taken by the time field when a later day is picked with no time: the
  /// day alone left riders waiting on a Find that waited on them
  final _timeFocus = FocusNode();

  @override
  void dispose() {
    _timeFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final leaving = widget.leaving;
    final onLeaving = widget.onLeaving;
    final now = DateTime.now();
    final day = settled(leaving, now)?.day ?? DateUtils.dateOnly(now);
    final time = leaving?.time;
    final ahead = daysAhead(day, now);
    final state = leaveAt(leaving, now);
    void setDay(DateTime to) {
      onLeaving(settled(Leaving(to, time), DateTime.now()));
      if (time == null && daysAhead(to, DateTime.now()) > 0) {
        _timeFocus.requestFocus();
      }
    }

    void setTime(int? to) =>
        onLeaving(settled(Leaving(day, to), DateTime.now()));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            widget.label,
            Expanded(
              child: LeaveTime(
                focus: _timeFocus,
                time: time,
                today: ahead <= 0,
                state: state,
                onTime: setTime,
                onBad: widget.onBad,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Semantics(
          container: true,
          label: txt.departAt,
          child: Row(
            children: [
              _DayChip(
                text: txt.today,
                on: ahead <= 0,
                onTap: () => setDay(now),
              ),
              const SizedBox(width: 6),
              _DayChip(
                text: txt.tomorrow,
                on: ahead == 1,
                onTap: () => setDay(dayAhead(now, 1)),
              ),
              const SizedBox(width: 6),
              _DayChip(
                text: ahead > 1 ? txt.shortDay(day) : txt.otherDay,
                on: ahead > 1,
                // Named for what it opens, and for the day once one is picked
                semantics: ahead > 1
                    ? '${txt.shortDay(day)}, ${txt.otherDay}'
                    : null,
                onTap: () async {
                  final picked = await showFloatingSheet<DateTime>(
                    context,
                    (_) => _Days(picked: ahead > 1 ? day : null),
                    scrollControlled: true,
                  );
                  if (picked != null) setDay(picked);
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A day chip shares the row with the others equally, so a day picked, whose
/// name is longer, moves none of them.
class _DayChip extends StatelessWidget {
  const _DayChip({
    required this.text,
    required this.on,
    required this.onTap,
    this.semantics,
  });

  final String text;
  final bool on;
  final VoidCallback onTap;
  final String? semantics;

  @override
  Widget build(BuildContext context) {
    final chip = ChoiceChip(
      // Shrunk, not cut short, where large text leaves a third of the row
      // too narrow for the word: "Сьогод…" was no word at 1.3 times the text
      label: SizedBox(
        width: double.infinity,
        child: FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1)),
      ),
      showCheckmark: false,
      selected: on,
      onSelected: (_) => onTap(),
      shape: const StadiumBorder(),
      labelPadding: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      materialTapTargetSize: MaterialTapTargetSize.padded,
    );
    return Expanded(
      child: semantics == null
          ? chip
          : Semantics(
              label: semantics,
              excludeSemantics: true,
              button: true,
              selected: on,
              onTap: onTap,
              child: chip,
            ),
    );
  }
}

/// The days after tomorrow the server plans for, in a floating sheet under
/// a title and a close button: a grid a week a row from Monday, so the next
/// seven read first and a later one by its date. A tap on one picks it and
/// closes the sheet. Twenty-eight chips in two columns were too many to scan.
/// The web's `OtherDay` in `Leave.tsx` is the same.
class _Days extends StatelessWidget {
  const _Days({required this.picked});

  final DateTime? picked;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final days = [for (var i = 2; i <= lastDay; i++) dayAhead(now, i)];
    final theme = material.Theme.of(context);
    final muted = theme.textTheme.labelSmall?.copyWith(color: Colors.white60);
    return Semantics(
      label: txt.otherDayTitle,
      container: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 8, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      txt.otherDayTitle,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                  tooltip: txt.close,
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _Week(
                children: [
                  for (final w in txt.weekdays)
                    ExcludeSemantics(
                      child: Center(child: Text(w, style: muted)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(right: 8),
                child: _Week(
                  children: [
                    for (var i = 1; i < days.first.weekday; i++)
                      const SizedBox.shrink(),
                    for (final (i, d) in days.indexed)
                      _DayCell(
                        day: d,
                        month: i == 0 || d.day == 1,
                        on: d == picked,
                        onTap: () => Navigator.pop(context, d),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Seven columns of equal width, rows as tall as a finger needs.
class _Week extends StatelessWidget {
  const _Week({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 4.0;
      final cell = (box.maxWidth - 6 * gap) / 7;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final c in children) SizedBox(width: cell, child: c)],
      );
    },
  );
}

/// A day in the grid: its date, and over a month's first day the month.
class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.month,
    required this.on,
    required this.onTap,
  });

  final DateTime day;
  final bool month;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = material.Theme.of(context).colorScheme;
    final chip = material.Theme.of(context).chipTheme;
    return Semantics(
      label: txt.shortDay(day),
      button: true,
      selected: on,
      excludeSemantics: true,
      child: Material(
        color: on ? chip.selectedColor : Colors.transparent,
        shape: StadiumBorder(
          side: on
              ? BorderSide(color: scheme.primary.withValues(alpha: 0.6))
              : const BorderSide(color: Colors.white24),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: kMinInteractiveDimension,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (month)
                    Text(
                      txt.monthShort(day),
                      style: const TextStyle(
                        fontSize: 10,
                        color: Colors.white60,
                      ),
                    ),
                  Text(
                    '${day.day}',
                    style: TextStyle(
                      color: on ? scheme.primary : null,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The time on the 24 h clock: typed, or stepped by its − and +. Empty, it
/// reads "Now" today and asks for a time on a later day, ringed in the accent
/// as the next thing to set. A time passed is ringed in amber, a warning.
/// Text that is not a time stays as typed,
/// ringed in red, for the rider to mend: dropped, a typo went unseen and the
/// search left at another time. The web's `Time` in `Leave.tsx` is the same.
class LeaveTime extends StatefulWidget {
  const LeaveTime({
    super.key,
    required this.focus,
    required this.time,
    required this.today,
    required this.state,
    required this.onTime,
    this.onBad,
  });

  final FocusNode focus;

  /// Minutes after midnight, or null for none.
  final int? time;
  final bool today;

  /// What the time set comes to now.
  final LeaveAt state;
  final ValueChanged<int?> onTime;
  final ValueChanged<bool>? onBad;

  @override
  State<LeaveTime> createState() => _LeaveTimeState();
}

/// What an empty field shows while typed in: the format, not a time
const _timeExample = '07:30';

class _LeaveTimeState extends State<LeaveTime> {
  late final _text = TextEditingController(text: _shown);
  FocusNode get _focus => widget.focus;

  /// The field was left holding what is not a time.
  bool _bad = false;

  /// Ties the error under the field to it, floating over what is below.
  final _link = LayerLink();
  final _error = OverlayPortalController();

  void _mark(bool bad) {
    if (bad == _bad) return;
    setState(() => _bad = bad);
    bad ? _error.show() : _error.hide();
    widget.onBad?.call(bad);
  }

  String get _shown => widget.time == null ? '' : clockOf(widget.time!);

  @override
  void initState() {
    super.initState();
    _focus.addListener(_left);
  }

  void _left() {
    // Typed in, the empty field shows the format rather than "Now"
    setState(() {});
    if (!_focus.hasFocus) _take();
  }

  @override
  void didUpdateWidget(LeaveTime old) {
    super.didUpdateWidget(old);
    // Set from outside - a step, a clear, the hour away - the field follows;
    // while it is typed in, or left marked, what is typed stays
    if (!_focus.hasFocus && !_bad && _text.text != _shown) {
      _text.text = _shown;
    }
  }

  @override
  void dispose() {
    // Gone, the text typed goes with it, and the time set stands
    final onBad = widget.onBad;
    if (_bad && onBad != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onBad(false));
    }
    _focus.removeListener(_left);
    _text.dispose();
    super.dispose();
  }

  /// A time typed is taken and shown on the clock, "07:05"; an empty field
  /// is no time; anything else stays as typed and is marked.
  void _take() {
    final typed = _text.text;
    final time = parseClock(typed);
    if (typed.trim().isNotEmpty && time == null) {
      // Four digits read as a clock, "25:99", as on the web, so the rider
      // sees which half is wrong
      final digits = typed.trim();
      if (RegExp(r'^\d{4}$').hasMatch(digits)) {
        _text.text = '${digits.substring(0, 2)}:${digits.substring(2)}';
      }
      _mark(true);
      return;
    }
    _mark(false);
    widget.onTime(time);
    _text.text = time == null ? '' : clockOf(time);
  }

  void _step(int delta) {
    final next = stepped(widget.time, delta, widget.today, DateTime.now());
    if (next == null) return;
    _mark(false);
    _focus.unfocus();
    widget.onTime(next.to);
    _text.text = next.to == null ? '' : clockOf(next.to!);
  }

  /// [field] with the mistyped-time error over it, floating: it moves
  /// nothing, and leaves the day chips under the field in sight, since
  /// another day may be the fix. The web's alert over its field
  Widget _withError(ThemeData theme, Color error, Widget field) =>
      OverlayPortal(
        controller: _error,
        overlayChildBuilder: (_) => CompositedTransformFollower(
          link: _link,
          targetAnchor: Alignment.topLeft,
          followerAnchor: Alignment.bottomLeft,
          offset: const Offset(0, -4),
          child: Align(
            alignment: Alignment.bottomLeft,
            child: Material(
              color: panel,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(controlRadius),
                side: const BorderSide(color: hair),
              ),
              elevation: 3,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Text(
                  txt.badTime,
                  style: theme.textTheme.bodySmall?.copyWith(color: error),
                ),
              ),
            ),
          ),
        ),
        child: CompositedTransformTarget(link: _link, child: field),
      );

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final theme = material.Theme.of(context);
    final amber = Colors.amber.shade300;
    final error = theme.colorScheme.error;
    final accent = theme.colorScheme.primary;
    final waits = switch (widget.state) {
      LeavePassed() => amber,
      LeaveNeedsTime() => accent,
      _ => null,
    };
    final ring = _bad ? error : waits ?? theme.colorScheme.outlineVariant;
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide(color: color, width: width),
        );
    return Row(
      children: [
        IconButton(
          onPressed: stepped(widget.time, -1, widget.today, now) == null
              ? null
              : () => _step(-1),
          icon: const Icon(Icons.remove),
          tooltip: txt.earlier,
        ),
        // As wide as a hint in either language takes, and narrower only
        // where the row has no more room
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 144),
            child: _withError(
              theme,
              error,
              Semantics(
                label: txt.leaveTime,
                hint: _bad ? txt.badTime : null,
                child: TextField(
                  controller: _text,
                  focusNode: _focus,
                  keyboardType: TextInputType.datetime,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9:.]')),
                    LengthLimitingTextInputFormatter(5),
                  ],
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  onChanged: (typed) {
                    _mark(false);
                    if (wholeClock(typed)) widget.onTime(parseClock(typed));
                  },
                  onSubmitted: (_) => _take(),
                  decoration: InputDecoration(
                    hintText: _focus.hasFocus
                        ? _timeExample
                        : widget.today
                        ? txt.now
                        : txt.timeNeeded,
                    hintStyle: TextStyle(
                      color: widget.state is LeaveNeedsTime ? accent : null,
                      fontSize: 14,
                    ),
                    isDense: true,
                    constraints: const BoxConstraints(
                      minHeight: kMinInteractiveDimension,
                    ),
                    contentPadding: const EdgeInsets.fromLTRB(16, 14, 4, 14),
                    enabledBorder: border(ring, _bad ? 2 : 1),
                    border: border(ring),
                    focusedBorder: border(_bad ? error : waits ?? accent, 2),
                    suffixIcon: widget.time == null && !_bad
                        ? null
                        : IconButton(
                            onPressed: () {
                              _mark(false);
                              _focus.unfocus();
                              widget.onTime(null);
                              _text.text = '';
                            },
                            icon: const Icon(Icons.clear, size: 18),
                            tooltip: txt.clearTime,
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
        IconButton(
          onPressed: stepped(widget.time, 1, widget.today, now) == null
              ? null
              : () => _step(1),
          icon: const Icon(Icons.add),
          tooltip: txt.later,
        ),
      ],
    );
  }
}
