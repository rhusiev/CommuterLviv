/// What a point nothing names is called: by the stop near it, else a point
/// on the map - as the web calls it.
library;

import 'package:latlong2/latlong.dart';

import 'models.dart';
import 'stop_search.dart' show nearM, nearest;
import 'strings.dart';

/// The furthest a stop names a point by being near it, about four minutes'
/// walk. Chosen, not derived; the web uses the same.
const namesNearM = 300.0;

/// Within this, a point is that stop, not merely near it.
const atStopM = 50.0;

/// The stop within [namesNearM] nearest [at], by its name without its code,
/// else a point on the map.
String pointLabel(Catalog catalog, LatLng at) {
  if (nearest(catalog, at).firstOrNull case (final stop, final m)
      when m <= atStopM) {
    return catalog.stops[stop].title.name;
  }
  if (nearest(catalog, at).firstOrNull case (final stop, final m)
      when m <= namesNearM) {
    return txt.nearStop(catalog.stops[stop].title.name);
  }
  return txt.pointOnMap;
}

/// The name of the stop [at] stands at, or empty away from every stop: what a
/// place saved there is first proposed to be called.
String stopNameAt(Catalog catalog, LatLng at) {
  if (nearest(catalog, at).firstOrNull case (final stop, final m)
      when m <= atStopM) {
    return catalog.stops[stop].title.name;
  }
  return '';
}

/// What a saved place's row, a journey's end and a point held say:
/// [pointLabel], and past [namesNearM] how far it is from the nearest stop, so a point is never
/// only "a point on the map" while a stop is within [nearM].
String placeLabel(Catalog catalog, LatLng at) {
  final label = pointLabel(catalog, at);
  if (label != txt.pointOnMap) return label;
  if (nearest(catalog, at).firstOrNull case (final stop, final m)) {
    return txt.awayFrom(txt.away(m.round()), catalog.stops[stop].title.name);
  }
  return label;
}
