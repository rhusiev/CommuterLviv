/// One stop, in a card over the foot of the map, above the tab bar and with
/// no scrim, as the web's: what is due, and what calls here.
library;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart' hide Theme;
import 'package:flutter/material.dart' as material show Theme;

import 'due.dart';
import 'live.dart';
import 'models.dart';
import 'route_chip.dart';
import 'strings.dart';
import 'theme.dart';

class StopCard extends StatefulWidget {
  const StopCard({
    super.key,
    required this.catalog,
    required this.live,
    required this.stop,
    required this.pinned,
    this.pins,
    required this.watching,
    required this.onPin,
    required this.onRoute,
    required this.onLine,
    this.onFromHere,
    this.onToHere,
    required this.onClose,
    this.lowFloor = false,
  });

  final Catalog catalog;
  final Live live;
  final int stop;

  /// Mark the vehicles the feed calls low floor.
  final bool lowFloor;

  /// Only the initial state: the screen behind cannot rebuild a sheet, so the
  /// card tracks its own taps from here.
  final bool pinned;

  /// The pins as saved after the card opened, when the screen behind has
  /// them: a pin undone elsewhere unpins the card's too
  final ValueListenable<List<int>>? pins;

  /// The routes watched: the screen behind changes this set in place on
  /// [onRoute], and the card rebuilds itself after it.
  final Set<int> watching;
  final VoidCallback onPin;

  /// Watches the route or stops watching it, from a chip's eye.
  final void Function(int route) onRoute;

  /// The line, from a chip's body.
  final void Function(int route) onLine;

  /// Plan from this stop, or to it
  final VoidCallback? onFromHere;
  final VoidCallback? onToHere;

  /// Closes the card, from its close button and from back.
  final VoidCallback onClose;

  @override
  State<StopCard> createState() => _StopCardState();
}

class _StopCardState extends State<StopCard> {
  late bool _pinned = widget.pinned;
  // Drives the scrollbar that shows a card cut off at its foot has more
  final _scroll = ScrollController();

  void _repin() =>
      setState(() => _pinned = widget.pins!.value.contains(widget.stop));

  @override
  void initState() {
    super.initState();
    widget.pins?.addListener(_repin);
  }

  @override
  void dispose() {
    widget.pins?.removeListener(_repin);
    _scroll.dispose();
    super.dispose();
  }

  void _watch(int route) {
    widget.onRoute(route);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final catalog = widget.catalog;
    final stop = widget.stop;
    final s = catalog.stops[stop];
    final title = s.title;
    final theme = material.Theme.of(context);
    // Back closes the card first: it stands on the map, where back would
    // otherwise leave the app
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.onClose();
      },
      child: Floating(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(panelRadius),
          side: const BorderSide(color: hair),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(title.name, style: theme.textTheme.titleMedium),
                        // The code as a secondary tag, named as a code to a
                        // screen reader, as the web's
                        if (title.code.isNotEmpty)
                          Semantics(
                            label: '${txt.stopCode} ${title.code}',
                            excludeSemantics: true,
                            child: _Tag(title.code),
                          ),
                      ],
                    ),
                  ),
                  // An icon rather than a word, whose length would change on
                  // tap and shift the close button beside it
                  IconButton(
                    onPressed: () {
                      setState(() => _pinned = !_pinned);
                      widget.onPin();
                    },
                    isSelected: _pinned,
                    tooltip: _pinned ? txt.unpin : txt.pin,
                    icon: const Icon(Icons.push_pin_outlined),
                    selectedIcon: Icon(
                      Icons.push_pin,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  IconButton(
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close),
                    tooltip: MaterialLocalizations.of(context).closeButtonLabel,
                  ),
                ],
              ),
              // The name and the way out stay; a stop of many lines scrolls
              Flexible(
                // The card's width, so the thumb runs at its edge, not beside
                // the widest row
                child: SizedBox(
                  width: double.infinity,
                  child: Scrollbar(
                    controller: _scroll,
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      controller: _scroll,
                      padding: const EdgeInsets.only(right: 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (widget.onFromHere != null ||
                              widget.onToHere != null)
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                if (widget.onFromHere case final from?)
                                  _Action(
                                    icon: Icons.trip_origin,
                                    label: txt.fromHere,
                                    onPressed: from,
                                  ),
                                if (widget.onToHere case final to?)
                                  _Action(
                                    icon: Icons.place_outlined,
                                    label: txt.toHere,
                                    onPressed: to,
                                  ),
                              ],
                            ),
                          AnimatedBuilder(
                            animation: widget.live,
                            builder: (context, _) {
                              final all =
                                  widget.live.arrivals[stop] ??
                                  const <Arrival>[];
                              final due = nextPerRoute(all);
                              if (due.isEmpty) {
                                return Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Text(
                                    allEnd(all) ? txt.lineEnds : txt.nothingDue,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                );
                              }
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _Heading(txt.dueNext),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
                                      for (final a in due)
                                        Due(
                                          route: catalog.routes[a.route],
                                          arrival: a,
                                          watched: widget.watching.contains(
                                            a.route,
                                          ),
                                          onWatch: () => _watch(a.route),
                                          onLine: () => widget.onLine(a.route),
                                          lowFloor: widget.lowFloor,
                                        ),
                                    ],
                                  ),
                                  Doubts(catalog: catalog, due: due),
                                ],
                              );
                            },
                          ),
                          _Heading(txt.callsHere),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              for (final r in s.routes)
                                RouteChip(
                                  route: catalog.routes[r],
                                  watched: widget.watching.contains(r),
                                  onWatch: () => _watch(r),
                                  onLine: () => widget.onLine(r),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A section's small heading, as the web's
class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 4),
    child: Text(
      text,
      style: material.Theme.of(context).textTheme.labelMedium?.copyWith(
        color: material.Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

/// A secondary fact beside a title, such as a stop's code
class _Tag extends StatelessWidget {
  const _Tag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const ShapeDecoration(color: raised, shape: StadiumBorder()),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Text(
        text,
        style: material.Theme.of(context).textTheme.labelMedium?.copyWith(
          color: material.Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ),
  );
}

/// A quiet pill action with its icon, the web's `btn-quiet`
class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FilledButton.tonalIcon(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      backgroundColor: raised,
      foregroundColor: Colors.white70,
      shape: const StadiumBorder(),
      padding: const EdgeInsets.symmetric(horizontal: 12),
    ),
    icon: Icon(icon, size: 16),
    label: Text(label),
  );
}
