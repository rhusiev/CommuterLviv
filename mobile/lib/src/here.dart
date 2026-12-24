/// Where the phone thinks it is. No permission is asked for and no fix is
/// watched until the button is pressed; the opening map only reads a fix the
/// phone already holds ([Here.known]). Following sends no fix, but planning
/// from here, rebuilding a followed way and route updates do send it to the
/// server.
///
/// The platform half is hand-written (`MainActivity.kt`, `ios/Runner/Here.swift`)
/// rather than `geolocator`, which would pull Play services and bar F-Droid.
/// Both answer the same two channels; elsewhere the channel is missing, which
/// reads as a refusal.
///
/// Fixes stop when the app leaves the screen, unless [away] asked for them to
/// go on: then Android runs a foreground service with a notification, and iOS
/// keeps its updates with the location indicator up.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

const _channel = MethodChannel('nl.r1a.commuterlviv/here');
const _fixes = EventChannel('nl.r1a.commuterlviv/here/fixes');

enum Locating {
  off,

  waiting,

  on,

  /// Refused, or location is switched off.
  denied,
}

/// How old a fix the phone holds may be to open the map around: chosen, not
/// derived. A rider seldom crosses more than a district in that time, so the
/// map still opens on the streets they are in or next to.
const openingFixAge = Duration(minutes: 10);

class Fix {
  const Fix(this.point, this.accuracy, this.t);

  final LatLng point;

  /// Metres, as the phone reports it.
  final double accuracy;

  /// When the phone took it, in milliseconds since the epoch. Not when it
  /// arrived: the first may be the last one known, from long before.
  final int t;
}

class Here extends ChangeNotifier {
  Here({required this.onFirstFix});

  /// Only the first fix moves the camera.
  final void Function(LatLng at) onFirstFix;

  Locating state = Locating.off;
  Fix? fix;

  StreamSubscription<dynamic>? _stream;
  bool _first = true;

  /// Asks the platform for fixes. With [gpsOnly] the Android half listens to
  /// the GPS provider alone; elsewhere it listens to GPS and network.
  /// CoreLocation has no provider choice, so the iOS half always starts as
  /// now. Takes effect on the next start: an ongoing subscription keeps the
  /// providers it began with.
  Future<LatLng?> start({bool gpsOnly = false}) async {
    if (state == Locating.on) return fix?.point;
    if (_stream != null) return null;

    state = Locating.waiting;
    notifyListeners();

    // Subscribe before asking: the platform side answers `start` only once it
    // has somewhere to send fixes
    _stream = _fixes.receiveBroadcastStream().listen(
      _arrived,
      onError: (_) {
        _deny();
      },
    );

    if (!await _call('start', {'gpsOnly': gpsOnly})) return _deny();
    return null;
  }

  /// Where the phone already knows it is, without asking: a fix it holds
  /// from before, taken at most [openingFixAge] ago, where location is
  /// already granted. Null otherwise, and on a platform with no answer. No
  /// permission dialog, no watch, no dot: only the opening map uses it.
  Future<LatLng?> known() async {
    final Object? f;
    try {
      f = await _channel.invokeMethod<Object?>('known', {
        'maxAgeMs': openingFixAge.inMilliseconds,
      });
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
    if (f is! Map) return null;
    final lat = f['lat'];
    final lon = f['lon'];
    return lat is double && lon is double ? LatLng(lat, lon) : null;
  }

  /// Whether fixes go on with the app off the screen. [channel] and [alerts]
  /// name the notification channels where the phone lists them. False when
  /// that is refused, or the platform has no way to.
  Future<bool> away(
    bool on, {
    required String channel,
    required String alerts,
  }) => _call('away', {'on': on, 'channel': channel, 'alerts': alerts});

  /// Says [title] and [text] on the notification [away] keeps up, and with
  /// [alert] makes the phone sound for it.
  Future<bool> notice(String title, String text, {bool alert = false}) =>
      _call('notice', {'title': title, 'text': text, 'alert': alert});

  Future<bool> _call(String method, [Map<String, Object>? args]) async {
    try {
      return await _channel.invokeMethod<bool>(method, args) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  void _arrived(dynamic event) {
    final f = (event as Map).cast<String, double>();
    final t = f['t']!.toInt();
    // Older than the fix held: the two providers interleave out of order,
    // and a last-known fix handed over on a resumed listen must not
    // overwrite a fresher one. How fresh a last-known may be to be handed
    // over at all is the platform halves' call (a minute, on Android and
    // iOS alike)
    if (fix != null && t <= fix!.t) return;
    final at = LatLng(f['lat']!, f['lon']!);
    fix = Fix(at, f['accuracy']!, t);
    state = Locating.on;
    if (_first) {
      _first = false;
      onFirstFix(at);
    }
    notifyListeners();
  }

  Null _deny() {
    _stop();
    fix = null;
    state = Locating.denied;
    notifyListeners();
    return null;
  }

  void _stop() {
    _stream?.cancel();
    _stream = null;
    _channel.invokeMethod<void>('stop').catchError((_) {});
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }
}
