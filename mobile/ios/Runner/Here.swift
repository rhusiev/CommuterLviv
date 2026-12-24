import CoreLocation
import Flutter
import UserNotifications

/// Where the phone is, over CoreLocation - the other half of
/// `android/app/src/main/kotlin/nl/r1a/commuterlviv/MainActivity.kt`.
///
/// The two channels and their shapes are the Android ones exactly, because
/// `lib/src/here.dart` talks to both through one code path: `start` answers
/// true once something is feeding fixes, and each fix is one
/// `{lat, lon, accuracy, t}` map. Nothing is asked of the system until `start`
/// (`known` only reads a fix already held, under a grant already given),
/// and the updates stop when the app leaves the screen - unless `away` asked
/// for them to go on while a journey is followed. iOS then keeps them with its
/// location indicator up, and `notice` sounds a local notification for the
/// moments worth taking the phone out for. There is no notification kept up
/// as on Android: the indicator stands for it.
///
/// CoreLocation is part of iOS, so nothing here costs the build its place in
/// F-Droid the way `geolocator` would.
private let channelName = "nl.r1a.commuterlviv/here"
private let fixesName = "nl.r1a.commuterlviv/here/fixes"
private let alertId = "nl.r1a.commuterlviv.alert"

final class Here: NSObject, CLLocationManagerDelegate, FlutterStreamHandler {
  private let locations = CLLocationManager()
  private var fixes: FlutterEventSink?

  /// The `start` that is waiting on the system's permission dialog
  private var asking: FlutterResult?

  private var listening = false

  /// The newest fix handed over, so a cached-old fix delivered on a resumed
  /// listen is not handed over after a fresher one
  private var lastT: TimeInterval = 0

  /// Following a journey with the app off the screen was asked for
  private var away = false

  init(messenger: FlutterBinaryMessenger) {
    super.init()
    locations.delegate = self
    locations.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    // Metres: the Android half filters at five, and a dot that redraws for
    // less than that is only spending battery
    locations.distanceFilter = 5

    FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        guard let self else { return }
        switch call.method {
        // `gpsOnly` is accepted so both halves answer the same channel, but
        // CoreLocation offers no provider choice: the radio is not switched
        // off, and this starts as it always did
        case "start": self.start(result)
        // The opening map's centre: a fix the phone already holds, never a
        // permission request or a watch
        case "known":
          let args = call.arguments as? [String: Any]
          let maxAgeMs = (args?["maxAgeMs"] as? NSNumber)?.doubleValue ?? 0
          result(self.known(maxAgeS: maxAgeMs / 1000))
        case "stop":
          self.unlisten()
          result(nil)
        case "away":
          let args = call.arguments as? [String: Any]
          self.goAway(args?["on"] as? Bool ?? false)
          result(true)
        case "notice":
          let args = call.arguments as? [String: Any]
          if self.away, args?["alert"] as? Bool ?? false {
            self.alert(args?["title"] as? String ?? "", args?["text"] as? String ?? "")
          }
          result(self.away)
        default: result(FlutterMethodNotImplemented)
        }
      }

    FlutterEventChannel(name: fixesName, binaryMessenger: messenger)
      .setStreamHandler(self)
  }

  private func start(_ result: @escaping FlutterResult) {
    switch locations.authorizationStatus {
    case .authorizedWhenInUse, .authorizedAlways:
      result(listen())
    case .notDetermined:
      // One request at a time: a second tap while the dialog is up must not
      // leave the first call unanswered
      asking?(false)
      asking = result
      locations.requestWhenInUseAuthorization()
    default:
      result(false)
    }
  }

  /// The while-in-use grant covers updates kept on from the screen, so no
  /// "always" grant is asked for. Needs `location` in `UIBackgroundModes`.
  private func goAway(_ on: Bool) {
    away = on
    locations.allowsBackgroundLocationUpdates = on
    locations.showsBackgroundLocationIndicator = on
    locations.pausesLocationUpdatesAutomatically = !on
    let notices = UNUserNotificationCenter.current()
    if on {
      notices.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    } else {
      notices.removeDeliveredNotifications(withIdentifiers: [alertId])
    }
  }

  private func alert(_ title: String, _ text: String) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = text
    content.sound = .default
    // One identifier, so each alert replaces the one before
    UNUserNotificationCenter.current().add(
      UNNotificationRequest(identifier: alertId, content: content, trigger: nil))
  }

  /// The fix CoreLocation holds, taken at most `maxAgeS` ago, as a
  /// `{lat, lon}` map; nil without the grant or without such a fix
  private func known(maxAgeS: TimeInterval) -> [String: Double]? {
    switch locations.authorizationStatus {
    case .authorizedWhenInUse, .authorizedAlways: break
    default: return nil
    }
    guard let fix = locations.location, -fix.timestamp.timeIntervalSinceNow <= maxAgeS else {
      return nil
    }
    return ["lat": fix.coordinate.latitude, "lon": fix.coordinate.longitude]
  }

  /// True if anything is now feeding the stream
  private func listen() -> Bool {
    guard !listening else { return true }
    guard CLLocationManager.locationServicesEnabled() else { return false }
    locations.startUpdatingLocation()
    listening = true
    return true
  }

  private func unlisten() {
    guard listening else { return }
    locations.stopUpdatingLocation()
    listening = false
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    guard let waiting = asking else { return }
    switch manager.authorizationStatus {
    case .notDetermined: return  // the dialog is still up
    case .authorizedWhenInUse, .authorizedAlways:
      asking = nil
      waiting(listen())
    default:
      asking = nil
      waiting(false)
    }
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations fixes: [CLLocation]) {
    // A cached fix older than a minute is not where the phone now is, and
    // one older than the last handed over is out of order: neither is sent.
    // The Android half holds its last-known fixes to the same bound
    guard let fix = fixes.last, let sink = self.fixes,
      fix.timestamp.timeIntervalSince1970 > lastT,
      Date().timeIntervalSince(fix.timestamp) <= 60
    else { return }
    lastT = fix.timestamp.timeIntervalSince1970
    sink([
      "lat": fix.coordinate.latitude,
      "lon": fix.coordinate.longitude,
      // Negative means the phone does not know; the Dart side draws a ring
      // from this, and a ring of minus ten metres is worse than none
      "accuracy": max(fix.horizontalAccuracy, 0),
      "t": fix.timestamp.timeIntervalSince1970 * 1000,
    ])
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    // A single failed fix is not a refusal - CoreLocation keeps trying, and
    // the dot simply stays where it was
  }

  func onListen(withArguments arguments: Any?, eventSink: @escaping FlutterEventSink)
    -> FlutterError?
  {
    fixes = eventSink
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    fixes = nil
    unlisten()
    return nil
  }

  /// Nothing on this map is worth a fix taken while it is not on screen,
  /// unless a journey is followed with it off
  func background() {
    if !away { unlisten() }
  }

  func foreground() {
    if fixes != nil { _ = listen() }
  }
}
