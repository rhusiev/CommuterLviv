/// One way the planner found, as a card. Unpicked, the whole card is one tap
/// target that picks it, and says in words what is worth knowing. Picked, its
/// summary folds it again, and below it the legs open: a stop is a row with a
/// chevron, a line a ringed badge with a map, and every note is said in full.
library;

import 'package:flutter/material.dart';

import 'backups_dialog.dart';
import 'eta.dart';
import 'explain.dart';
import 'follow.dart' show followable, plannedKmh;
import 'hurry_pill.dart';
import 'legs.dart' show Part, PlanRowKind, partMinutes, waitBefore, waitMinS;
import 'map_theme.dart' show routeColour;
import 'models.dart';
import 'route_badge.dart';
import 'strings.dart';

/// A word on a ride not resting on a tracked vehicle, and what it means; null
/// on one that is.
(String, String)? legNote(Confidence confidence) => switch (confidence) {
  Confidence.live => null,
  Confidence.terminus => (txt.terminusPart, txt.terminusWhy),
  Confidence.schedule => (txt.schedulePart, txt.scheduleWhy),
  Confidence.quiet => (txt.quietPart, txt.quietWhy),
};

/// A ride's note, and none on a walk
(String, String)? _noteOn(Leg leg) =>
    leg.walking ? null : legNote(leg.confidence);

/// What leads a row, before what it names: a walk's minutes, a ride's clock
const _leadWidth = 64.0;
const _gap = 8.0;
const _smallIconSize = 16.0;
const _cornerRadius = 12.0;
const _shownBorderWidth = 2.0;

/// The height of a row nothing on it is tapped in
const _quietRow = 32.0;

/// The backups count, the same open or closed, so it is seen before opening
const _backupColour = Colors.greenAccent;

/// An option caught only by hurrying: what its pill says, with the pace that
/// catches it, and why
(String, String) _hurried(Journey journey) {
  final kmh = plannedKmh(journey);
  return kmh == null
      ? (txt.hurry, txt.hurryHint)
      : (txt.hurryAt(txt.kmh(kmh)), '${txt.hurryHint}. ${txt.paceHint}');
}

/// How loudly a note is said: a line unseen in the error colour, a ride on
/// timetable times in amber, a tracked ride quiet
Color? _noteColour(ThemeData theme, Confidence confidence) =>
    confidence == Confidence.quiet
    ? theme.colorScheme.error
    : confidence == Confidence.live
    ? theme.textTheme.bodySmall?.color
    : Colors.amber.shade300;

class JourneyOption extends StatelessWidget {
  const JourneyOption({
    super.key,
    required this.journey,
    required this.shown,
    required this.onShow,
    required this.prefer,
    required this.place,
    required this.catalog,
    required this.onStop,
    required this.onLine,
    required this.onWay,
    required this.onFollow,
    this.followed = false,
    this.destination,
  });

  final Journey journey;

  /// What the journey's end is called, which its last walk names.
  final String? destination;

  /// The journey followed now: marked so, and not offered to follow again
  final bool followed;

  /// Whether this is the option drawn on the map, and opened
  final bool shown;
  final VoidCallback onShow;
  final Prefer prefer;

  /// Where an option, by its index in the plan, is in the list, from 1.
  final int Function(int option) place;
  final Catalog catalog;
  final void Function(int stop) onStop;
  final void Function(int route) onLine;
  final Future<String?> Function(WayPick? pick) onWay;
  final VoidCallback onFollow;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(top: _gap),
    clipBehavior: Clip.antiAlias,
    shape: shown
        ? RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(_cornerRadius),
            side: BorderSide(
              color: Theme.of(context).colorScheme.primary,
              width: _shownBorderWidth,
            ),
          )
        : null,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: shown,
          child: InkWell(
            onTap: onShow,
            // Open, the summary is one line: it stays a full-size target
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: kMinInteractiveDimension + 8,
              ),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: _Summary(
                  journey: journey,
                  catalog: catalog,
                  shown: shown,
                  followed: followed,
                ),
              ),
            ),
          ),
        ),
        if (shown)
          _Opened(
            journey: journey,
            catalog: catalog,
            onStop: onStop,
            onLine: onLine,
            onBackups: () => showBackups(
              context,
              journey: journey,
              prefer: prefer,
              catalog: catalog,
              place: place,
              onWay: onWay,
            ),
            onFollow: onFollow,
            followed: followed,
            destination: destination,
          ),
      ],
    ),
  );
}

/// What a tap on folds or opens: the length, the legs in a line, and while
/// folded what is worth knowing, said in words
class _Summary extends StatelessWidget {
  const _Summary({
    required this.journey,
    required this.catalog,
    required this.shown,
    required this.followed,
  });

  final Journey journey;
  final Catalog catalog;
  final bool shown;
  final bool followed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final changes = journey.rides - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            // A wrap: at a large font the changes take a line of their own
            // rather than cutting the times short
            Expanded(
              child: Wrap(
                spacing: _gap,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    txt.minutes(shownSpanMinutes(journey.dep, journey.arr)),
                    style: theme.textTheme.titleMedium,
                  ),
                  Text('${clockTime(journey.dep)} - ${clockTime(journey.arr)}'),
                  // A direct ride says nothing: only a change is news
                  if (journey.rides == 0)
                    Text(txt.wholeWalk, style: small)
                  else if (changes > 0)
                    Text(txt.changeCount(changes), style: small),
                ],
              ),
            ),
            Icon(
              shown ? Icons.expand_less : Icons.expand_more,
              color: small?.color,
            ),
          ],
        ),
        // Open, the rows below say each leg: the strip would say it twice
        if (!shown) ...[
          const SizedBox(height: 6),
          _Strip(journey: journey, catalog: catalog),
          _Flags(journey: journey, followed: followed),
        ],
      ],
    );
  }
}

/// The legs in a line: a walk by its minutes, a ride by the minutes waited for
/// it, its line's badge and the minutes ridden, with a dot where a ride rests
/// on more than a tracked vehicle
class _Strip extends StatelessWidget {
  const _Strip({required this.journey, required this.catalog});

  final Journey journey;
  final Catalog catalog;

  static const _dotSize = 6.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final parts = partMinutes(journey);
    int walkMinutes(int i, Leg leg) =>
        _partAt(parts, i, PlanRowKind.walk) ?? spanMinutes(leg.arr - leg.dep);
    // A walk of no minutes, from a stop or within one, says nothing here
    final shown = [
      for (final (i, leg) in journey.legs.indexed)
        if (!leg.walking || walkMinutes(i, leg) > 0) (i, leg),
    ];
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (n, (i, leg)) in shown.indexed) ...[
          if (n > 0)
            Icon(
              Icons.chevron_right,
              size: _smallIconSize,
              color: _dimmed(small),
            ),
          if (leg.walking)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.directions_walk,
                  size: _smallIconSize,
                  color: small?.color,
                ),
                Text(txt.minutes(walkMinutes(i, leg)), style: small),
              ],
            )
          else
            _StripRide(
              leg: leg,
              wait: waitBefore(journey, i),
              waitMinutes: _partAt(parts, i, PlanRowKind.wait),
              rideMinutes:
                  _partAt(parts, i, PlanRowKind.ride) ??
                  spanMinutes(leg.arr - leg.dep),
              catalog: catalog,
            ),
          if (_noteOn(leg) case (_, final why))
            Tooltip(
              message: why,
              child: Container(
                width: _dotSize,
                height: _dotSize,
                decoration: BoxDecoration(
                  color: _noteColour(theme, leg.confidence),
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// A ride in the strip: the minutes waited for it, by a clock, then its line's
/// badge and the minutes ridden
class _StripRide extends StatelessWidget {
  const _StripRide({
    required this.leg,
    required this.wait,
    required this.waitMinutes,
    required this.rideMinutes,
    required this.catalog,
  });

  final Leg leg;
  final int wait;
  final int? waitMinutes;
  final int rideMinutes;
  final Catalog catalog;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    final ride = rideMinutes;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        if (waitMinutes case final w? when wait >= waitMinS)
          Tooltip(
            message: txt.waitLeg(w),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.schedule, size: _smallIconSize, color: small?.color),
                // In words: three first-time riders read a bare clock and
                // minutes as a walk, a ride or nothing at all
                Text(txt.waitLeg(w), style: small),
              ],
            ),
          ),
        if (catalog.routeAt(leg.route) case final route?)
          RouteBadge(route: route, fontSize: 11),
        Tooltip(
          message: txt.rideLeg(ride),
          child: Text(txt.minutes(ride), style: small),
        ),
      ],
    );
  }
}

/// A dimmer shade of a text style's colour, for what only separates
Color? _dimmed(TextStyle? style) => style?.color?.withValues(alpha: 0.5);

/// The shown minutes of one part of leg [leg], or null when the part
/// is not listed (a wait too short to show)
int? _partAt(List<Part> parts, int leg, PlanRowKind kind) {
  for (final p in parts) {
    if (p.leg == leg && p.kind == kind) return p.minutes;
  }
  return null;
}

/// The mark of the journey followed now: a state, not a control
class _Following extends StatelessWidget {
  const _Following({this.small = false});

  final bool small;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colour = theme.colorScheme.primary;
    final style =
        (small ? theme.textTheme.bodySmall : theme.textTheme.bodyMedium)
            ?.copyWith(color: colour, fontWeight: FontWeight.w500);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        Icon(
          Icons.center_focus_strong,
          size: small ? _smallIconSize : 18,
          color: colour,
        ),
        Flexible(child: Text(txt.followingIt, style: style)),
      ],
    );
  }
}

/// What a folded card says beyond its legs, only as words: the hurry, the
/// loudest note, and the backups
class _Flags extends StatelessWidget {
  const _Flags({required this.journey, required this.followed});

  final Journey journey;
  final bool followed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final noted = journey.legs.where((l) => _noteOn(l) != null);
    final loudest =
        noted.where((l) => l.confidence == Confidence.quiet).firstOrNull ??
        noted.firstOrNull;
    final backups = journey.rides > 0 && journey.backup > 0;
    if (!followed && !journey.hurry && loudest == null && !backups) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: _gap,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (followed) const _Following(small: true),
          if (journey.hurry)
            switch (_hurried(journey)) {
              (final text, final hint) => HurryPill(
                text: text,
                hint: hint,
                explains: false,
              ),
            },
          if (loudest != null)
            switch (legNote(loudest.confidence)) {
              (final text, final hint) => NotePill(
                text: text,
                hint: hint,
                colour: _noteColour(theme, loudest.confidence)!,
                explains: false,
              ),
              _ => const SizedBox.shrink(),
            },
          if (backups)
            Text(
              txt.backupCount(journey.backup),
              style: small?.copyWith(color: _backupColour),
            ),
        ],
      ),
    );
  }
}

/// The picked card's legs, each control drawn as one, and what it leads to
class _Opened extends StatelessWidget {
  const _Opened({
    required this.journey,
    required this.catalog,
    required this.onStop,
    required this.onLine,
    required this.onBackups,
    required this.onFollow,
    required this.followed,
    this.destination,
  });

  final Journey journey;
  final Catalog catalog;
  final void Function(int stop) onStop;
  final void Function(int route) onLine;
  final VoidCallback onBackups;
  final VoidCallback onFollow;
  final bool followed;
  final String? destination;

  @override
  Widget build(BuildContext context) {
    final legs = journey.legs;
    final parts = partMinutes(journey);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          if (journey.hurry)
            switch (_hurried(journey)) {
              (final text, final hint) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: HurryPill(text: text, hint: hint),
                ),
              ),
            },
          for (final (i, leg) in legs.indexed) ...[
            if (!leg.walking)
              _Wait(minutes: _partAt(parts, i, PlanRowKind.wait)),
            leg.walking
                ? _Walk(
                    leg: leg,
                    minutes:
                        _partAt(parts, i, PlanRowKind.walk) ??
                        spanMinutes(leg.arr - leg.dep),
                    // Consecutive walks are folded before they are sent, so a
                    // walk with a ride either side is the change itself
                    change: i > 0 && i < legs.length - 1,
                    destination: destination,
                    catalog: catalog,
                    onStop: onStop,
                  )
                : _Ride(
                    leg: leg,
                    minutes:
                        _partAt(parts, i, PlanRowKind.ride) ??
                        spanMinutes(leg.arr - leg.dep),
                    catalog: catalog,
                    onStop: onStop,
                    onLine: onLine,
                  ),
          ],
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                if (journey.rides > 0 && journey.backup > 0)
                  TextButton(
                    onPressed: onBackups,
                    style: TextButton.styleFrom(
                      foregroundColor: _backupColour,
                      minimumSize: const Size.square(kMinInteractiveDimension),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(txt.backupCount(journey.backup)),
                        const Icon(Icons.chevron_right, size: 18),
                      ],
                    ),
                  ),
                // Followed already, it says so where Follow stood
                if (followed)
                  const Expanded(
                    child: SizedBox(
                      height: kMinInteractiveDimension,
                      child: Center(child: _Following()),
                    ),
                  ),
                if (!followed && followable(journey)) ...[
                  Expanded(
                    // Solid, the one strong action of an open option: the
                    // tint read as disabled
                    child: FilledButton(
                      onPressed: onFollow,
                      child: Text(txt.follow),
                    ),
                  ),
                  // What following keeps on the device and what it sends,
                  // beside the button rather than as a paragraph under it
                  HintTap(
                    title: txt.follow,
                    why: txt.followHint,
                    builder: (open) => IconButton(
                      tooltip: txt.followAbout,
                      onPressed: open,
                      icon: const Icon(Icons.info_outline),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Walk extends StatelessWidget {
  const _Walk({
    required this.leg,
    required this.minutes,
    required this.change,
    required this.catalog,
    required this.onStop,
    this.destination,
  });

  final Leg leg;
  final int minutes;

  /// What the end walked to is called: a stop or a place by its name, not
  /// "To the destination"
  final String? destination;

  /// Whether it is the walk between two rides
  final bool change;
  final Catalog catalog;
  final void Function(int stop) onStop;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    // A walk of no minutes keeps its row for the stop, without "0 min"
    final Widget lead = minutes > 0
        ? _MinutesLead(
            icon: Icons.directions_walk,
            minutes: minutes,
            said: txt.walkLeg(minutes),
          )
        : const SizedBox.shrink();
    if (leg.b < 0) {
      // A walk of no minutes to the door ends where the ride above it says
      if (minutes == 0) return const SizedBox.shrink();
      return _Row(
        lead: lead,
        minHeight: _quietRow,
        child: Text(destination ?? txt.toDoor, style: small),
      );
    }
    final name = catalog.stopName(leg.b);
    return _StopRow(
      lead: lead,
      name: change ? txt.changeAt(name) : name,
      onTap: () => onStop(leg.b),
    );
  }
}

/// The minutes stood at the stop before a ride, once there are any
class _Wait extends StatelessWidget {
  const _Wait({required this.minutes});

  final int? minutes;

  @override
  Widget build(BuildContext context) {
    final minutes = this.minutes;
    if (minutes == null) return const SizedBox.shrink();
    return _Row(
      minHeight: _quietRow,
      lead: _MinutesLead(
        icon: Icons.schedule,
        minutes: minutes,
        said: txt.waitLeg(minutes),
      ),
      child: Text(txt.wait, style: Theme.of(context).textTheme.bodySmall),
    );
  }
}

/// A row's lead: minutes after an icon, said in full by its tooltip
class _MinutesLead extends StatelessWidget {
  const _MinutesLead({
    required this.icon,
    required this.minutes,
    required this.said,
  });

  final IconData icon;
  final int minutes;
  final String said;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    return Tooltip(
      message: said,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: _smallIconSize, color: small?.color),
          Text(txt.minutes(minutes), style: small, softWrap: false),
        ],
      ),
    );
  }
}

class _Ride extends StatelessWidget {
  const _Ride({
    required this.leg,
    required this.minutes,
    required this.catalog,
    required this.onStop,
    required this.onLine,
  });

  final Leg leg;
  final int minutes;
  final Catalog catalog;
  final void Function(int stop) onStop;
  final void Function(int route) onLine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final note = _noteOn(leg);
    final route = catalog.routeAt(leg.route);
    // The ride is set apart by a rail in its line's colour, the way a route
    // map draws it, rather than by a card inside the option's card
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(
            color: route == null
                ? theme.colorScheme.outlineVariant
                : routeColour(route.short, route.type),
            width: 3,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Row(
            lead: Text(clockTime(leg.dep)),
            // A wrap, not a row: at a large font the note takes a line of
            // its own rather than running past the card's edge
            child: Wrap(
              spacing: _gap,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (route != null)
                  _LineButton(route: route, onTap: () => onLine(leg.route!)),
                Tooltip(
                  message: txt.rideLeg(minutes),
                  child: Text(txt.minutes(minutes), style: small),
                ),
                // The word, and why on a tap: not a sentence on every ride
                if (note case (final part, final why))
                  NotePill(
                    text: part,
                    hint: why,
                    colour: _noteColour(theme, leg.confidence)!,
                  ),
              ],
            ),
          ),
          _StopRow(
            // When the ride gets there, as the ride's row says when it leaves
            lead: Text(clockTime(leg.arr)),
            name: catalog.stopName(leg.b),
            onTap: () => onStop(leg.b),
          ),
        ],
      ),
    );
  }
}

/// A ride's line, in a ring with a map, which shows the line
class _LineButton extends StatelessWidget {
  const _LineButton({required this.route, required this.onTap});

  final TransitRoute route;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: txt.showLine,
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: kMinInteractiveDimension,
            minHeight: kMinInteractiveDimension,
          ),
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: const EdgeInsets.fromLTRB(3, 3, _gap, 3),
              decoration: ShapeDecoration(
                shape: StadiumBorder(
                  side: BorderSide(color: scheme.outlineVariant),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RouteBadge(route: route, fontSize: 11),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.map_outlined,
                    size: _smallIconSize,
                    color: scheme.onSurfaceVariant,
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

/// A row that opens a stop's card, by its chevron
class _StopRow extends StatelessWidget {
  const _StopRow({required this.lead, required this.name, required this.onTap});

  final Widget lead;
  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(_gap),
    child: _Row(
      lead: lead,
      child: Row(
        children: [
          Expanded(child: Text(name, overflow: TextOverflow.ellipsis)),
          Icon(
            Icons.chevron_right,
            size: 18,
            color: Theme.of(context).textTheme.bodySmall?.color,
          ),
        ],
      ),
    ),
  );
}

/// A leg's row, as tall as a finger needs: what leads it, then what it names
class _Row extends StatelessWidget {
  const _Row({
    required this.lead,
    required this.child,
    this.minHeight = kMinInteractiveDimension,
  });

  final Widget lead;
  final Widget child;

  /// A target's row is as tall as a finger needs; one only read, [_quietRow]
  final double minHeight;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: minHeight),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: _gap),
      child: Row(
        children: [
          // At least the column's width, so leads line up; wider where a
          // large font needs it, rather than cutting "11 min" to "11 mi"
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: _leadWidth),
            // A gap kept where the lead fills the column
            child: Padding(
              padding: const EdgeInsets.only(right: _gap),
              child: lead,
            ),
          ),
          Expanded(child: child),
        ],
      ),
    ),
  );
}
