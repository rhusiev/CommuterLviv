/// The layers sheet, where you are, zoom, a compass that appears once the map
/// is off north, and the gesture settings those share limits with.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import 'here.dart';
import 'strings.dart';
import 'theme.dart';

/// The city fits one screen at 9; the basemap says nothing more past 18.
const minZoom = 9.0;
const maxZoom = 18.0;

/// flutter_map's tiles are 256 px where MapLibre's are 512, so the web app's zoom
/// z shows the ground at the scale this app's z + 1 does. A threshold the two
/// share is the web's number plus this.
const webZoomOffset = 1.0;

/// Where the map comes in to on where you are, close enough to read the streets
/// around you: the web's `NEAR_ZOOM`.
const nearZoom = 14.0 + webZoomOffset;

/// The thresholds below only apply with the gesture race on: without it every
/// gesture runs at once and a pinch's incidental twist turns the map.
const mapInteraction = InteractionOptions(
  enableMultiFingerGestureRace: true,
  rotationThreshold: 12, // degrees
  pinchZoomThreshold: 0.35, // zoom levels
  // A won rotation must not lock zooming out for the rest of the touch, as the
  // package's default would
  rotationWinGestures: MultiFingerGesture.all,
);

/// How tall the buttons stand without the compass: each a 48 dp target below
/// an 8 dp gap. A card at the foot keeps below them.
const mapControlsHeight = 4 * (8 + kMinInteractiveDimension);

class MapControls extends StatefulWidget {
  const MapControls({
    super.key,
    required this.map,
    required this.here,
    required this.gpsOnly,
    required this.onLayers,
    required this.layered,
    this.onLocate,
  });

  final MapController map;

  final Here here;

  /// Whether a press starts the location GPS-only, on Android.
  final bool gpsOnly;

  /// Run once the button has moved to the dot.
  final VoidCallback? onLocate;

  /// Opens the layers sheet.
  final VoidCallback onLayers;

  /// Whether anything inside the layers sheet is on: the only sign the map
  /// gives that the sheet is holding something.
  final bool layered;

  @override
  State<MapControls> createState() => _MapControlsState();
}

class _MapControlsState extends State<MapControls> {
  StreamSubscription<MapEvent>? _events;

  @override
  void initState() {
    super.initState();
    // The buttons read the camera, so a gesture has to rebuild them too
    _events = widget.map.mapEventStream.listen((_) {
      if (mounted) setState(() {});
    });
    widget.here.addListener(_redraw);
  }

  @override
  void dispose() {
    _events?.cancel();
    widget.here.removeListener(_redraw);
    super.dispose();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  Future<void> _locate() async {
    final at = await widget.here.start(gpsOnly: widget.gpsOnly);
    if (!mounted) return;
    if (at == null) {
      // Refused, or location is off: say so instead of doing nothing
      if (widget.here.state == Locating.denied) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(txt.noLocation)));
      }
      return;
    }
    widget.map.move(at, nearZoom);
    widget.onLocate?.call();
  }

  void _zoom(double by) {
    final camera = widget.map.camera;
    final to = (camera.zoom + by).clamp(minZoom, maxZoom);
    if (to != camera.zoom) widget.map.move(camera.center, to);
  }

  @override
  Widget build(BuildContext context) {
    final camera = widget.map.camera;
    final locating = widget.here.state;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _MapButton(
          tooltip: txt.layers,
          onPressed: widget.onLayers,
          child: Icon(
            Icons.layers_outlined,
            color: widget.layered
                ? Theme.of(context).colorScheme.primary
                : null,
          ),
        ),
        _MapButton(
          tooltip: switch (locating) {
            Locating.denied => txt.noLocation,
            Locating.waiting => txt.locating,
            _ => txt.whereAmI,
          },
          onPressed: locating == Locating.denied ? null : _locate,
          // Waiting for the first fix shows that it waits, as the first tap
          // otherwise seemed to do nothing
          child: locating == Locating.waiting
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(
                  locating == Locating.on
                      ? Icons.my_location
                      : Icons.location_searching,
                  color: locating == Locating.on
                      ? Theme.of(context).colorScheme.primary
                      : null,
                ),
        ),
        if (camera.rotation != 0)
          _MapButton(
            tooltip: txt.faceNorth,
            onPressed: () => widget.map.rotate(0),
            // Counter-rotate with the camera to keep pointing at north
            child: Transform.rotate(
              angle: camera.rotationRad,
              child: const Icon(Icons.navigation_outlined),
            ),
          ),
        _MapButton(
          tooltip: txt.zoomIn,
          onPressed: camera.zoom < maxZoom ? () => _zoom(1) : null,
          child: const Icon(Icons.add),
        ),
        _MapButton(
          tooltip: txt.zoomOut,
          onPressed: camera.zoom > minZoom ? () => _zoom(-1) : null,
          child: const Icon(Icons.remove),
        ),
      ],
    );
  }
}

class _MapButton extends StatelessWidget {
  const _MapButton({
    required this.tooltip,
    required this.onPressed,
    required this.child,
  });

  final String tooltip;
  final VoidCallback? onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: RoundButton(tooltip: tooltip, onPressed: onPressed, child: child),
  );
}
