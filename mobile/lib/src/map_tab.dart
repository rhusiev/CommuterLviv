/// The city, the vehicles on it, and nothing that knows where they came from.
library;

import 'dart:async' show unawaited;

import 'package:flutter/material.dart' hide Theme;
import 'package:flutter/material.dart' as material show Theme;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';

import 'api.dart';
import 'here.dart';
import 'journey_layer.dart';
import 'legs.dart' show riddenBy;
import 'live.dart';
import 'map_controls.dart';
import 'map_theme.dart';
import 'map_tiles.dart';
import 'models.dart';
import 'theme.dart';
import 'traffic.dart';
import 'vehicle_layer.dart';
import 'strings.dart';

/// Rynok Square, which the server's place search also ranks from.
const lviv = LatLng(49.8419, 24.0315);

/// Where the map opens in: the web's `START`, close enough that every stop
/// is drawn (`allStopsZoom`)
const startZoom = 14.3 + webZoomOffset;

class MapTab extends StatelessWidget {
  const MapTab({
    super.key,
    required this.api,
    required this.map,
    required this.style,
    this.hasNoBasemap = false,
    required this.traffic,
    required this.catalog,
    required this.live,
    required this.stops,
    required this.faint,
    this.stopsAlways = false,
    required this.selected,
    required this.theme,
    required this.here,
    required this.onLayers,
    required this.layered,
    this.onLocate,
    this.card,
    this.covered = false,
    this.searchPill = false,
    required this.empty,
    required this.marks,
    required this.journey,
    this.walking = false,
    this.journeyNow,
    this.lowFloor = false,
    required this.pins,
    required this.places,
    required this.shapes,
    required this.lines,
    required this.arrowed,
    required this.onTap,
    required this.onHold,
    this.onMapReady,
  });

  final Api api;
  final MapController map;

  /// Null while the basemap is still being read, or if it would not be.
  final Style? style;

  /// The basemap would not be read: the map is drawn without it, and nothing
  /// says it is still on its way.
  final bool hasNoBasemap;

  /// How the streets are running, over the basemap and under everything else.
  /// Only while this is on is anything asked for.
  final bool traffic;
  final Catalog catalog;
  final Live live;
  final List<int> stops;

  /// Every other stop: drawn faint and tappable from close in.
  final List<int> faint;

  /// [stops] drawn at every zoom: an open line's, framed whole.
  final bool stopsAlways;
  final int? selected;
  final MapTheme theme;

  final Here here;

  /// Also run by the locate button, after it has moved to the dot.
  final VoidCallback? onLocate;

  /// The layers button's sheet, and whether anything in it is on.
  final VoidCallback onLayers;
  final bool layered;

  /// Across the bottom, under the map buttons rather than over them. It
  /// brings its own gap above, so that an offstage one leaves the buttons
  /// where they were.
  final Widget? card;

  /// A panel is drawn over the map buttons, so the screen reader must not
  /// offer them.
  final bool covered;

  /// The search pill is drawn across the bottom: the map buttons rise by
  /// its height so the lowest of them is not under it
  final bool searchPill;

  final bool empty;

  /// The ends of a journey being planned, lettered rather than coloured.
  final List<({LatLng at, String label})> marks;
  final Journey? journey;

  /// Whether [journey] starts with a walk under way.
  final bool walking;

  /// Reads [journey] anew on every live tick: while following, the times
  /// still to come move with the arrivals, and the pills must move with
  /// them. Null off a follow, where the journey is the planned one and
  /// ticks only move vehicles.
  final Journey? Function()? journeyNow;

  /// Mark the vehicles the feed calls low floor.
  final bool lowFloor;

  /// What the account kept, always on the map: pinned stops ringed, saved places
  /// as named dots.
  final List<int> pins;
  final List<Place> places;

  /// Every route's geometry; `arrowed` is the one route that gets arrows.
  final Shapes? shapes;
  final List<int> lines;
  final int? arrowed;
  final void Function(LatLng point) onTap;
  final void Function(LatLng point) onHold;

  /// The map widget has rendered and its controller may be used
  final VoidCallback? onMapReady;

  @override
  Widget build(BuildContext context) {
    final style = this.style;
    final ink = Palette.of(theme.dark);
    return Stack(
      children: [
        FlutterMap(
          mapController: map,
          options: MapOptions(
            onMapReady: onMapReady,
            initialCenter: lviv,
            initialZoom: startZoom,
            minZoom: minZoom,
            maxZoom: maxZoom,
            onTap: (_, point) => onTap(point),
            onLongPress: (_, point) => onHold(point),
            interactionOptions: mapInteraction,
          ),
          children: [
            // In private mode the tiles come from the downloaded pack through
            // a PackProvider, so no tile is asked for; elsewhere by URL.
            if (style != null)
              VectorTileLayer(
                tileProviders: style.providers,
                theme: style.theme,
                sprites: style.sprites,
                // The renderer drops detail rather than the frame past this
                maximumZoom: 18,
                // `analyze` resolves the package's conditional export to its
                // web stub, where its `Directory` is a `String`; the compiler
                // picks the `dart:io` one this actually gets
                // ignore: argument_type_not_assignable
                cacheFolder: tileCache,
                fileCacheTtl: tileTtl,
                fileCacheMaximumSizeInBytes: tileDiskBytes,
                memoryTileCacheMaxSize: tileMemoryBytes,
                memoryTileDataCacheMaxSize: tileMemoryCount,
              ),
            if (traffic) TrafficLayer(api: api),
            // The journey under the vehicles: a route line over the ridden
            // vehicle strikes its number out
            if (journey case final journey?)
              journeyNow == null
                  ? JourneyLayer(
                      journey: journey,
                      walking: walking,
                      catalog: catalog,
                      theme: theme,
                      places: places,
                      pins: pins,
                      here: here.fix?.point,
                    )
                  : AnimatedBuilder(
                      animation: live,
                      builder: (context, _) => switch (journeyNow?.call()) {
                        final now? => JourneyLayer(
                          journey: now,
                          walking: walking,
                          catalog: catalog,
                          theme: theme,
                          places: places,
                          pins: pins,
                          here: here.fix?.point,
                        ),
                        _ => const SizedBox.shrink(),
                      },
                    ),
            VehicleLayer(
              catalog: catalog,
              live: live,
              stops: stops,
              faint: faint,
              stopsAlways: stopsAlways,
              selected: selected,
              theme: theme,
              here: here,
              shapes: shapes,
              lines: lines,
              arrowed: arrowed,
              pins: pins,
              places: places,
              ridden: riddenBy(journey),
              lowFloor: lowFloor,
            ),
            // The journey's own pills name its ends while it is drawn.
            if (journey == null && marks.isNotEmpty)
              MarkerLayer(
                markers: [
                  for (final mark in marks)
                    Marker(
                      point: mark.at,
                      width: 26,
                      height: 26,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: ink.nub,
                          border: Border.all(color: ink.edge, width: 2),
                        ),
                        child: Center(
                          child: Text(
                            mark.label,
                            style: TextStyle(
                              color: ink.edge,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            // Above the tab bar, which would otherwise sit on the credits
            Padding(
              padding: EdgeInsets.only(bottom: floatingBottom(context)),
              child: const _Attribution(),
            ),
          ],
        ),
        // Android's own swipes (home, back) start in these strips; left to the
        // map, a swipe up to leave the app also drags it
        ..._gestureStrips(MediaQuery.systemGestureInsetsOf(context)),
        // The map's buttons stand at the middle right, within a thumb's reach
        // (layout rules), in the web's order: layers, where I am, zoom. A card
        // rising off the bottom goes over them, as on the web
        Positioned(
          right: floatingGap,
          top: 0,
          bottom: 0,
          child: Center(
            // Hidden while a panel spans the map, as on the web's phone: half
            // under the panel, they could be neither read nor reached
            child: Visibility(
              visible: !covered,
              maintainState: true,
              child: MapControls(
                map: map,
                here: here,
                gpsOnly: api.gpsOnly,
                onLayers: onLayers,
                layered: layered,
                onLocate: onLocate,
              ),
            ),
          ),
        ),
        if (card != null)
          Positioned(
            left: floatingGap,
            right: floatingGap,
            bottom:
                floatingBottom(context) +
                (searchPill ? topBarHeight + floatingGap : 0),
            child: card!,
          ),
        // The note gives way to a card, which it would cover
        if (empty && card == null)
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.only(
                // Clear of the search pill, which spans floatingBottom up
                // by its own height when the map tab shows it
                bottom: floatingBottom(context) + topBarHeight + floatingGap,
              ),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(txt.pickALine),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

Iterable<Widget> _gestureStrips(EdgeInsets inset) => [
  if (inset.bottom > 0)
    Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      height: inset.bottom,
      child: _absorb,
    ),
  if (inset.left > 0)
    Positioned(left: 0, top: 0, bottom: 0, width: inset.left, child: _absorb),
  if (inset.right > 0)
    Positioned(right: 0, top: 0, bottom: 0, width: inset.right, child: _absorb),
];

const _absorb = AbsorbPointer(child: SizedBox.expand());

/// Map attribution. OpenStreetMap's ODbL guidelines allow the credit to sit
/// one tap inside an icon on a small screen, provided the icon is always
/// visible and the credit is a link.
class _Attribution extends StatelessWidget {
  const _Attribution();

  /// flutter_map's default height for the ⓘ and its row
  static const _badgeSize = 24.0;

  @override
  Widget build(BuildContext context) => RichAttributionWidget(
    alignment: AttributionAlignment.bottomLeft,
    showFlutterMapAttribution: false,
    permanentHeight: _badgeSize,
    // flutter_map's own button, but its tooltip is a fixed English
    // "Attributions" and is what a screen reader says
    openButton: (context, open) => IconButton(
      onPressed: open,
      tooltip: txt.attributions,
      icon: const Icon(
        Icons.info_outlined,
        color: Colors.black,
        size: _badgeSize,
      ),
    ),
    // Shown only while the credits are open, so back closes them first
    // rather than leaving the app from the map
    closeButton: (context, close) => PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) close();
      },
      child: IconButton(
        onPressed: close,
        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        icon: Icon(
          Icons.cancel_outlined,
          color:
              material.Theme.of(context).textTheme.titleSmall?.color ??
              Colors.black,
          size: _badgeSize,
        ),
      ),
    ),
    attributions: [
      TextSourceAttribution(
        'OpenStreetMap',
        onTap: () => _open('https://www.openstreetmap.org/copyright'),
      ),
      TextSourceAttribution(
        'VersaTiles',
        onTap: () => _open('https://versatiles.org/'),
      ),
    ],
  );

  void _open(String url) => unawaited(
    launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
  );
}
