/// A route, the same chip wherever one is shown.
library;

import 'package:flutter/material.dart';

import 'map_theme.dart' show routeNumber;
import 'models.dart';
import 'route_badge.dart';
import 'strings.dart';
import 'theme.dart';

/// How tall the chip is drawn: a full touch target, as both its halves are
/// targets.
const _height = kMinInteractiveDimension;

/// How round the one pill is drawn; each half's ink takes its outer half
const _round = Radius.circular(_height / 2);

/// One pill: its body opens [route]'s line, and the eye segment beside
/// it, divided by a hairline, watches the route on the map or stops
/// watching it. Opening is what a tap on a line is for, so watching gets
/// its own explicit target instead of hiding behind the whole chip. The
/// `›` drawn in the body only says the tap opens. [trailing] follows the
/// badge in the body, such as a countdown. With a [width] the body takes
/// what the eye leaves; without one the chip is as wide as what it
/// holds, so a row of them flows.
class RouteChip extends StatelessWidget {
  const RouteChip({
    super.key,
    required this.route,
    required this.watched,
    required this.onWatch,
    required this.onLine,
    this.trailing,
    this.width,
    this.fontSize = 12,
  });

  final TransitRoute route;
  final bool watched;
  final VoidCallback onWatch;
  final VoidCallback onLine;
  final Widget? trailing;
  final double? width;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final body = Semantics(
      button: true,
      label: txt.lineOf(route.type, routeNumber(route.short)),
      child: InkWell(
        borderRadius: const BorderRadius.horizontal(left: _round),
        onTap: onLine,
        child: Padding(
          padding: const EdgeInsets.only(left: 6, right: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              RouteBadge(route: route, muted: !watched, fontSize: fontSize),
              // The watch state as a mark, not only a colour, as the web's
              if (watched) ...[
                const SizedBox(width: 4),
                Icon(
                  Icons.check,
                  size: 14,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ],
              if (trailing != null) ...[const SizedBox(width: 6), trailing!],
              const SizedBox(width: 1),
              const Icon(Icons.chevron_right, size: 16, color: Colors.white54),
            ],
          ),
        ),
      ),
    );
    final watch = Semantics(
      button: true,
      toggled: watched,
      label: watched
          ? txt.unwatchRoute(route.type, routeNumber(route.short))
          : txt.watchRoute(route.type, routeNumber(route.short)),
      child: InkWell(
        borderRadius: const BorderRadius.horizontal(right: _round),
        onTap: onWatch,
        // A full tap target, 48 wide and 48 tall
        child: SizedBox(
          width: kMinInteractiveDimension,
          child: Center(
            child: Icon(
              watched ? Icons.visibility : Icons.visibility_off_outlined,
              size: 18,
              color: watched
                  ? Theme.of(context).colorScheme.primary
                  : Colors.white70,
            ),
          ),
        ),
      ),
    );
    return SizedBox(
      width: width,
      height: kMinInteractiveDimension,
      child: Center(
        widthFactor: 1,
        child: Material(
          color: raised,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            height: _height,
            child: Row(
              mainAxisSize: width == null ? MainAxisSize.min : MainAxisSize.max,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (width == null) body else Expanded(child: body),
                Container(
                  width: 1,
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  color: hair,
                ),
                watch,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
