/// The vehicles and the stops, painted over the basemap: one [CustomPaint] for
/// the whole city, driven by a ticker rather than by the socket. Route badges
/// are laid out once per route into a [ui.Paragraph] and reused, since laying
/// out text dominates the frame budget.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'here.dart';
import 'live.dart';
import 'map_controls.dart' show webZoomOffset;
import 'map_theme.dart';
import 'models.dart';
import 'theme.dart';

/// Logical pixels.
const badgeRadius = 13.0;

/// Below this stops overlap into mush, so none are drawn: the web's `STOPS_ZOOM`.
const stopsZoom = 13.4 + webZoomOffset;

/// From here every stop is drawn and can be tapped, the ones no route on the
/// map calls at faint: the web's `ALL_STOPS_ZOOM`.
const allStopsZoom = 14 + webZoomOffset;

/// How strongly a stop no route on the map calls at is drawn.
/// Strong enough to find on the basemap at a glance: at 0.35 three
/// first-time riders saw no stops at all (2026-12-23).
const _faintAlpha = 0.7;

/// The stops a tap can pick at [zoom]: none below [stopsZoom], the ones on the
/// map's routes, and from [allStopsZoom] every other one too. An open line's
/// stops, [always], at every zoom, as the line is framed whole.
List<int> pickableStops(
  double zoom,
  List<int> stops,
  List<int> faint, {
  bool always = false,
}) => zoom < stopsZoom
    ? (always ? stops : const [])
    : zoom < allStopsZoom
    ? stops
    : [...stops, ...faint];

/// Large enough to see and aim at over the basemap's own dots
const _stopRadius = 5.0;

/// A pinned stop is ringed at every zoom, a saved place is a dot with its name.
/// The ring is the quieter of the two: a pin marks a stop that is already drawn,
/// while a place is the only thing marking itself.
const _pinRadius = 6.0;
const _placeRadius = 5.0;

/// Below this a name is more clutter than help, so places are dots alone: the
/// web's `LABEL_ZOOM`.
const _labelZoom = 12.5 + webZoomOffset;

/// Pixels between chevrons along a line. Measured on screen rather than on the
/// ground, so they stay this far apart at every zoom without being respaced.
const _arrowSpacing = 90.0;

/// Below this a chevron is a speck, so direction is skipped.
const _arrowZoom = 13.0;

/// Half the gap between the two tracks of chevrons on a two-way stretch.
const _twoWayOffset = 3.5;

/// How faint a vehicle is when its position is stale.
const _fadedAlpha = 0.55;

/// Where a low-floor vehicle's mark sits on its badge's rim, as a share of the
/// radius along the diagonal, and the size of its disc.
const _chairAt = 0.75;
const _chairRadius = 7.0;

/// The wheelchair glyph, laid out once.
final ui.Paragraph _chair =
    (ui.ParagraphBuilder(
            ui.ParagraphStyle(
              textAlign: TextAlign.center,
              fontFamily: Icons.accessible.fontFamily,
              fontSize: _chairRadius * 1.6,
            ),
          )
          ..pushStyle(ui.TextStyle(color: plate))
          ..addText(String.fromCharCode(Icons.accessible.codePoint)))
        .build()
      ..layout(const ui.ParagraphConstraints(width: _chairRadius * 2));

/// How far a ridden vehicle's ring stands off its badge, and how thick it is.
const _riddenRingGap = 3.0;
const _riddenRingWidth = 3.0;

class VehicleLayer extends StatefulWidget {
  const VehicleLayer({
    super.key,
    required this.catalog,
    required this.live,
    required this.stops,
    required this.faint,
    this.stopsAlways = false,
    required this.selected,
    required this.theme,
    required this.here,
    required this.shapes,
    required this.lines,
    required this.arrowed,
    required this.pins,
    required this.places,
    this.ridden = const {},
    this.lowFloor = false,
  });

  final Catalog catalog;
  final Live live;

  /// The vehicles the drawn journey rides, ringed.
  final Set<int> ridden;

  /// Mark the vehicles the feed calls low floor.
  final bool lowFloor;

  final Shapes? shapes;

  /// Which routes get a line; [arrowed] alone gets direction arrows.
  final List<int> lines;
  final int? arrowed;

  final List<int> stops;

  /// Every other stop: drawn faint from [allStopsZoom].
  final List<int> faint;

  /// [stops] drawn at every zoom: an open line's, framed whole.
  final bool stopsAlways;
  final int? selected;
  final MapTheme theme;

  /// What the account kept: pinned stops as catalog positions, places as they
  /// were saved. Drawn whatever else is on the map, so the map says where they
  /// are without being asked.
  final List<int> pins;
  final List<Place> places;

  final Here here;

  @override
  State<VehicleLayer> createState() => _VehicleLayerState();
}

class _VehicleLayerState extends State<VehicleLayer>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<int> _frame = ValueNotifier(0);
  final Map<int, ui.Paragraph> _badges = {};
  final Map<String, ui.Paragraph> _labels = {};

  /// Frames are drawn only while a vehicle eases to its last report: between
  /// reports nothing moves, and a repaint would only re-blur what floats above.
  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    widget.live.moves.addListener(_moved);
    _moved();
  }

  void _moved() {
    if (!_ticker.isActive) _ticker.start();
  }

  void _tick(Duration _) {
    _frame.value++;
    if (widget.live.nowMs >= widget.live.easingUntil) _ticker.stop();
  }

  @override
  void didUpdateWidget(VehicleLayer old) {
    super.didUpdateWidget(old);
    if (old.catalog != widget.catalog) _badges.clear();
    if (old.live != widget.live) {
      old.live.moves.removeListener(_moved);
      widget.live.moves.addListener(_moved);
      _moved();
    }
  }

  @override
  void dispose() {
    widget.live.moves.removeListener(_moved);
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  ui.Paragraph _badge(int route) => _badges.putIfAbsent(route, () {
    final label = routeNumber(widget.catalog.routes[route].short);
    final short = label.length > 4 ? label.substring(0, 4) : label;
    final size = short.length > 3 ? 9.0 : (short.length > 2 ? 11.0 : 13.0);
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              textAlign: TextAlign.center,
              fontSize: size,
              fontWeight: FontWeight.w600,
            ),
          )
          ..pushStyle(ui.TextStyle(color: plate))
          ..addText(short);
    return builder.build()
      ..layout(const ui.ParagraphConstraints(width: badgeRadius * 2));
  });

  ui.Paragraph _label(String name, Color colour) =>
      _labels.putIfAbsent('$name|${colour.toARGB32()}', () {
        final builder =
            ui.ParagraphBuilder(
                ui.ParagraphStyle(fontSize: 11, fontWeight: FontWeight.w600),
              )
              ..pushStyle(ui.TextStyle(color: colour))
              ..addText(name);
        return builder.build()
          ..layout(const ui.ParagraphConstraints(width: 140));
      });

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _Painter(
          // A fix is read at paint time, so its arrival must paint too
          repaint: Listenable.merge([_frame, widget.here]),
          camera: camera,
          catalog: widget.catalog,
          live: widget.live,
          stops: widget.stops,
          faint: widget.faint,
          stopsAlways: widget.stopsAlways,
          selected: widget.selected,
          here: widget.here,
          shapes: widget.shapes,
          lines: widget.lines,
          arrowed: widget.arrowed,
          pins: widget.pins,
          places: widget.places,
          ridden: widget.ridden,
          lowFloor: widget.lowFloor,
          ink: Palette.of(widget.theme.dark),
          badge: _badge,
          label: _label,
        ),
      ),
    );
  }
}

class _Painter extends CustomPainter {
  _Painter({
    required Listenable repaint,
    required this.camera,
    required this.catalog,
    required this.live,
    required this.stops,
    required this.faint,
    this.stopsAlways = false,
    required this.selected,
    required this.here,
    required this.shapes,
    required this.lines,
    required this.arrowed,
    required this.pins,
    required this.places,
    required this.ridden,
    required this.lowFloor,
    required this.ink,
    required this.badge,
    required this.label,
  }) : super(repaint: repaint);

  final MapCamera camera;
  final Catalog catalog;
  final Live live;
  final List<int> stops;

  /// Every other stop: drawn faint from [allStopsZoom].
  final List<int> faint;

  /// [stops] drawn at every zoom: an open line's, framed whole.
  final bool stopsAlways;
  final int? selected;
  final Shapes? shapes;
  final List<int> lines;
  final int? arrowed;
  final List<int> pins;
  final List<Place> places;
  final Set<int> ridden;
  final bool lowFloor;

  /// Read at paint time: a fix arriving between builds must still be drawn.
  final Here here;
  final Palette ink;
  final ui.Paragraph Function(int route) badge;
  final ui.Paragraph Function(String name, Color colour) label;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    // Under everything else: a line over a badge hides the number
    _paintLines(canvas, bounds);
    if (camera.zoom >= allStopsZoom) {
      _paintStops(canvas, bounds, faint, _faintAlpha);
    }
    if (stopsAlways || camera.zoom >= stopsZoom) {
      _paintStops(canvas, bounds, stops, 1);
    }
    _paintSaved(canvas, bounds);
    _paintHere(canvas);
    _paintVehicles(canvas, bounds);
  }

  void _paintLines(Canvas canvas, Rect bounds) {
    final geometry = shapes;
    if (geometry == null) return;
    final casing = Paint()
      ..color = ink.edge.withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    for (final i in lines) {
      if (i >= geometry.routes.length) continue;
      final route = catalog.routes[i];
      final path = ui.Path();
      for (final line in geometry.routes[i].lines) {
        var first = true;
        for (final p in line.pts) {
          final at = camera.latLngToScreenOffset(p);
          first ? path.moveTo(at.dx, at.dy) : path.lineTo(at.dx, at.dy);
          first = false;
        }
      }
      canvas.drawPath(path, casing);
      canvas.drawPath(
        path,
        Paint()
          ..color = routeColour(
            route.short,
            route.type,
          ).withValues(alpha: lines.length > 1 ? 0.75 : 1)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
    }

    final one = arrowed;
    if (one == null || one >= geometry.routes.length) return;
    if (camera.zoom < _arrowZoom) return;
    final shape = geometry.routes[one];
    final ridge = Paint()
      ..color = ink.edge
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    for (final line in shape.lines) {
      // A route run both ways draws each direction as its own track of
      // chevrons, pushed to its own side, rather than two sharing one glyph
      final side = shape.twoWay
          ? (line.dir == 1 ? -_twoWayOffset : _twoWayOffset)
          : 0.0;
      _chevronsAlong(canvas, bounds, line.pts, side, ridge);
    }
  }

  /// Chevrons every `_arrowSpacing` pixels along one projected line, pointing
  /// the way it runs. Walking the line on screen rather than on the ground is
  /// what keeps the spacing even at every zoom, and lets a stretch off screen
  /// be skipped a point at a time.
  void _chevronsAlong(
    Canvas canvas,
    Rect bounds,
    List<LatLng> pts,
    double side,
    Paint paint,
  ) {
    final room = bounds.inflate(24);
    var at = camera.latLngToScreenOffset(pts.first);
    var run = _arrowSpacing / 2;
    for (var k = 1; k < pts.length; k++) {
      final next = camera.latLngToScreenOffset(pts[k]);
      final step = next - at;
      final length = step.distance;
      if (length > 0) {
        final cos = step.dx / length;
        final sin = step.dy / length;
        for (run += length; run >= _arrowSpacing; run -= _arrowSpacing) {
          final on = next - Offset(cos, sin) * (run - _arrowSpacing);
          final push = Offset(-sin * side, cos * side);
          if (room.contains(on)) _chevron(canvas, on + push, cos, sin, paint);
        }
      }
      at = next;
    }
  }

  /// One chevron on the line, its point along `(cos, sin)` and its arms
  /// trailing behind, in the page's ink so it reads as a notch on the line.
  void _chevron(Canvas canvas, Offset at, double cos, double sin, Paint paint) {
    const reach = 4.0;
    const wide = 4.0;
    canvas.drawPath(
      ui.Path()
        ..moveTo(
          at.dx - cos * reach - sin * wide,
          at.dy - sin * reach + cos * wide,
        )
        ..lineTo(at.dx + cos * reach, at.dy + sin * reach)
        ..lineTo(
          at.dx - cos * reach + sin * wide,
          at.dy - sin * reach - cos * wide,
        ),
      paint,
    );
  }

  void _paintHere(Canvas canvas) {
    final fix = here.fix;
    if (fix == null) return;
    final at = camera.latLngToScreenOffset(fix.point);
    // The accuracy ring is measured by projecting a point that far north, so
    // it follows the zoom without arithmetic of its own
    final north = camera.latLngToScreenOffset(
      LatLng(fix.point.latitude + fix.accuracy / 111320, fix.point.longitude),
    );
    final ring = (at - north).distance;
    if (ring > _stopRadius * 2) {
      canvas.drawCircle(
        at,
        ring,
        Paint()..color = ink.here.withValues(alpha: 0.12),
      );
    }
    // The halo keeps the dot findable when the ring is too small to draw
    canvas.drawCircle(
      at,
      15,
      Paint()..color = ink.here.withValues(alpha: 0.22),
    );
    canvas.drawCircle(
      at,
      15,
      Paint()
        ..color = ink.here.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    canvas.drawCircle(
      at,
      9,
      Paint()
        ..color = ink.edge
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawCircle(at, 8, Paint()..color = ink.edge);
    canvas.drawCircle(at, 6, Paint()..color = ink.here);
  }

  void _paintStops(Canvas canvas, Rect bounds, List<int> which, double alpha) {
    final fill = Paint()..color = ink.stop.withValues(alpha: alpha);
    final edge = Paint()
      ..color = ink.edge.withValues(alpha: alpha)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final i in which) {
      final s = catalog.stops[i];
      final at = camera.latLngToScreenOffset(LatLng(s.lat, s.lon));
      if (!bounds.inflate(_stopRadius).contains(at)) continue;
      canvas.drawCircle(at, _stopRadius, fill);
      canvas.drawCircle(at, _stopRadius, edge);
      if (i == selected) {
        canvas.drawCircle(
          at,
          _stopRadius + 5,
          Paint()
            ..color = ink.nub
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
    }
  }

  void _paintSaved(Canvas canvas, Rect bounds) {
    final ring = Paint()
      ..color = ink.saved.withValues(alpha: 0.8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final i in pins) {
      final s = catalog.stops.elementAtOrNull(i);
      if (s == null) continue;
      final at = camera.latLngToScreenOffset(LatLng(s.lat, s.lon));
      if (!bounds.inflate(_pinRadius).contains(at)) continue;
      canvas.drawCircle(at, _pinRadius, ring);
    }

    final named = camera.zoom >= _labelZoom;
    final edge = Paint()
      ..color = ink.edge
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final fill = Paint()..color = ink.saved;
    for (final place in places) {
      final at = camera.latLngToScreenOffset(place.at);
      if (!bounds.inflate(_placeRadius).contains(at)) continue;
      canvas.drawCircle(at, _placeRadius, fill);
      canvas.drawCircle(at, _placeRadius, edge);
      if (!named) continue;
      final text = label(place.name, ink.saved);
      // The plate keeps the name readable over a street or a route line
      final box = Rect.fromLTWH(
        at.dx + _placeRadius + 4,
        at.dy - text.height / 2 - 1,
        text.longestLine + 8,
        text.height + 2,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(3)),
        Paint()..color = ink.edge.withValues(alpha: 0.72),
      );
      canvas.drawParagraph(text, Offset(box.left + 4, box.top + 1));
    }
  }

  void _paintVehicles(Canvas canvas, Rect bounds) {
    final now = live.nowMs;
    final margin = bounds.inflate(badgeRadius + 8);
    final edge = Paint()
      ..color = const Color(0xd908090e)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final nub = Paint()..color = ink.nub;
    final standing = Paint()
      ..color = ink.nub
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeJoin = StrokeJoin.round;
    final faded = ink.nub.withValues(alpha: _fadedAlpha);
    final ring = Paint()
      ..color = ink.here
      ..style = PaintingStyle.stroke
      ..strokeWidth = _riddenRingWidth;
    for (final MapEntry(key: id, value: v) in live.vehicles.entries) {
      final at = sample(v, now);
      final p = camera.latLngToScreenOffset(LatLng(at.lat, at.lon));
      if (!margin.contains(p)) continue;

      final route = catalog.routes[v.route];
      final fill = Paint()..color = routeColour(route.short, route.type);
      // Faded: nothing has confirmed this position for half a minute
      if (v.stale) {
        fill.color = fill.color.withValues(alpha: _fadedAlpha);
      }
      nub.color = standing.color = v.stale ? faded : ink.nub;
      canvas.drawCircle(p, badgeRadius - 1.5, fill);
      canvas.drawCircle(p, badgeRadius - 1.5, edge);

      // The wedge sits on the rim so the number stays readable. Solid means
      // under way, an outline means standing
      final a = (at.heading - 90 + camera.rotation) * math.pi / 180;
      final cos = math.cos(a);
      final sin = math.sin(a);
      canvas.drawPath(
        ui.Path()
          ..moveTo(
            p.dx + cos * (badgeRadius + 5),
            p.dy + sin * (badgeRadius + 5),
          )
          ..lineTo(
            p.dx + cos * badgeRadius - sin * 5,
            p.dy + sin * badgeRadius + cos * 5,
          )
          ..lineTo(
            p.dx + cos * badgeRadius + sin * 5,
            p.dy + sin * badgeRadius - cos * 5,
          )
          ..close(),
        v.moving ? nub : standing,
      );

      final text = badge(v.route);
      canvas.drawParagraph(text, p - Offset(badgeRadius, text.height / 2));
      if (ridden.contains(id)) {
        canvas.drawCircle(p, badgeRadius + _riddenRingGap, ring);
      }
      if (lowFloor && v.lowFloor) {
        final rim = p + const Offset(badgeRadius, badgeRadius) * _chairAt;
        canvas.drawCircle(rim, _chairRadius, Paint()..color = ink.here);
        canvas.drawParagraph(
          _chair,
          rim - Offset(_chairRadius, _chair.height / 2),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Painter old) => true;
}
