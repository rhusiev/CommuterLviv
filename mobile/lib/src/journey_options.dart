/// What a search may ride and how its options are ordered, in one sheet that
/// floats over the planner: opening it moves nothing in the panel.
library;

import 'package:flutter/material.dart' hide Theme;
import 'package:flutter/material.dart' as material show Theme;

import 'explain.dart';
import 'models.dart';
import 'route_badge.dart';
import 'strings.dart';
import 'walk_speed.dart';

/// The planner's choices for the next search. The sheet is its own route, so
/// it holds what is chosen and reports each change through its callback; the
/// panel owns the values and what changing them means
class JourneyOptions extends StatefulWidget {
  const JourneyOptions({
    super.key,
    required this.prefer,
    required this.onPrefer,
    required this.avoid,
    required this.onAvoid,
    required this.timetable,
    required this.onTimetable,
    required this.speed,
    required this.usualSpeed,
    required this.onSpeed,
  });

  final Prefer prefer;
  final ValueChanged<Prefer> onPrefer;

  /// The vehicle types left out
  final Set<String> avoid;
  final ValueChanged<Set<String>> onAvoid;
  final bool timetable;
  final ValueChanged<bool> onTimetable;

  /// km/h for this journey, and the usual pace from the settings it starts at
  final double speed;
  final double usualSpeed;
  final ValueChanged<double> onSpeed;

  @override
  State<JourneyOptions> createState() => _JourneyOptionsState();
}

class _JourneyOptionsState extends State<JourneyOptions> {
  late Prefer _prefer = widget.prefer;
  late Set<String> _avoid = widget.avoid;
  late bool _timetable = widget.timetable;
  late double _speed = widget.speed;

  void _setTimetable(bool on) {
    setState(() => _timetable = on);
    widget.onTimetable(on);
  }

  void _setSpeed(double kmh) {
    setState(() => _speed = kmh);
    widget.onSpeed(kmh);
  }

  @override
  Widget build(BuildContext context) {
    final theme = material.Theme.of(context);
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Text(text, style: theme.textTheme.titleSmall),
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          heading(txt.preferBy),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final p in Prefer.values)
                  // Chosen is filled and checked: an outline alone was missed
                  ChoiceChip(
                    label: Text(txt.prefer(p)),
                    showCheckmark: true,
                    selected: p == _prefer,
                    onSelected: (_) {
                      setState(() => _prefer = p);
                      widget.onPrefer(p);
                    },
                  ),
              ],
            ),
          ),
          heading(txt.rideHeading),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final m in modes)
                  // The last type left cannot go - there would be nothing to
                  // ride - yet it keeps its chosen look, and a tap says why
                  // rather than greying it into what reads as off
                  Builder(
                    builder: (context) => FilterChip(
                      // The check before the type's icon, as on the web: the
                      // chip's own check is drawn over its avatar
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          if (!_avoid.contains(m))
                            const Icon(Icons.check, size: 18),
                          ModeIcon(type: m, size: 18),
                          Flexible(child: Text(txt.kinds[m] ?? m)),
                        ],
                      ),
                      showCheckmark: false,
                      selected: !_avoid.contains(m),
                      onSelected: (_) {
                        if (!_avoid.contains(m) &&
                            _avoid.length >= modes.length - 1) {
                          return explain(
                            context,
                            txt.kinds[m] ?? m,
                            txt.lastKindWhy,
                          );
                        }
                        final next = {..._avoid};
                        if (!next.remove(m)) next.add(m);
                        setState(() => _avoid = next);
                        widget.onAvoid(next);
                      },
                    ),
                  ),
              ],
            ),
          ),
          // Only the switch and its label act: the row's empty middle does
          // nothing, as on the web
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
            child: Row(
              children: [
                // The label and its hint take the free width, so the label
                // breaks between words only, never inside one
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: InkWell(
                          onTap: () => _setTimetable(!_timetable),
                          borderRadius: BorderRadius.circular(8),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minHeight: kMinInteractiveDimension,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                widthFactor: 1,
                                child: Text(txt.useTimetable),
                              ),
                            ),
                          ),
                        ),
                      ),
                      HintTap(
                        title: txt.useTimetable,
                        why: txt.timetableWhy,
                        builder: (open) => IconButton(
                          onPressed: open,
                          icon: const Icon(Icons.info_outline, size: 18),
                          tooltip: txt.timetableWhy,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(value: _timetable, onChanged: _setTimetable),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 8),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      // "Walk" heads the pace, as "Ride" heads what is
                      // ridden; the stepper says it is a speed
                      Flexible(
                        child: Text(
                          txt.walkHeading,
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                      HintTap(
                        title: txt.walkSpeed,
                        why: txt.paceWhy,
                        builder: (open) => IconButton(
                          onPressed: open,
                          icon: const Icon(Icons.info_outline, size: 18),
                          tooltip: txt.paceWhy,
                        ),
                      ),
                    ],
                  ),
                ),
                SpeedStepper(kmh: _speed, onChanged: _setSpeed),
                // Back to the usual pace, the one way in both clients. Its
                // room is kept while there is nothing to undo, so the row
                // does not shift
                SizedBox.square(
                  dimension: kMinInteractiveDimension,
                  child: _speed == widget.usualSpeed
                      ? null
                      : IconButton(
                          onPressed: () => _setSpeed(widget.usualSpeed),
                          icon: const Icon(Icons.undo),
                          tooltip: txt.backToUsual(txt.kmh(widget.usualSpeed)),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
