package nl.r1a.commuterlviv

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Where the phone is, over `android.location.LocationManager`.
 *
 * This is hand-written rather than `geolocator` because that package pulls
 * `com.google.android.gms:play-services-location`, and F-Droid takes no build
 * with a proprietary SDK in it. LocationManager is AOSP, and all this needs of
 * it is a fix every couple of seconds.
 *
 * The permission is asked for on the first `start`, never at launch. The iOS
 * half is `ios/Runner/Here.swift`, on the same channels.
 *
 * The fixes stop when the app leaves the screen, unless `away` asked for them
 * to go on: then `FollowService` holds them up, on a notification `notice`
 * keeps current.
 */
private const val CHANNEL = "nl.r1a.commuterlviv/here"
private const val FIXES = "nl.r1a.commuterlviv/here/fixes"
private const val REQUEST = 4711
private const val NOTIFY_REQUEST = 4712

/** A last-known fix older than this is not where the phone now is, so it is
 * not handed over on a resumed listen; the iOS half holds its cached fixes
 * to the same bound */
private const val LAST_KNOWN_MS = 60_000L

/** Both are AOSP; the coarse one is what a user may downgrade the grant to */
private val PERMISSIONS =
    arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)

class MainActivity : FlutterActivity(), LocationListener {
    private var fixes: EventChannel.EventSink? = null
    private var asking: MethodChannel.Result? = null
    private var listening = false

    /** The newest fix handed over, so the providers' interleaved fixes and
     * their last-knowns reach Dart in the order they were taken */
    private var lastT = 0L

    /// The `gpsOnly` the last `start` asked for, kept so a re-listen after
    /// the permission dialog uses the same providers
    private var gpsOnly = false

    /** Following a journey with the app off the screen was asked for */
    private var away = false

    private val locations by lazy { getSystemService(LOCATION_SERVICE) as LocationManager }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val messenger = engine.dartExecutor.binaryMessenger

        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "start" ->
                    if (granted()) {
                        gpsOnly = call.argument<Boolean>("gpsOnly") == true
                        result.success(listen())
                    } else {
                        // One request at a time: a second tap while the system
                        // dialog is up must not leave the first call unanswered.
                        // The choice is kept, so the re-listen after the grant
                        // uses the providers this start asked for
                        gpsOnly = call.argument<Boolean>("gpsOnly") == true
                        asking?.success(false)
                        asking = result
                        ActivityCompat.requestPermissions(this, PERMISSIONS, REQUEST)
                    }
                // The opening map's centre: a fix the phone already holds,
                // never a permission request or a watch
                "known" -> result.success(known(call.argument<Number>("maxAgeMs")?.toLong() ?: 0L))
                "stop" -> {
                    unlisten()
                    result.success(null)
                }
                "away" -> {
                    away = call.argument<Boolean>("on") == true
                    if (away) {
                        Notices.channels(
                            this,
                            call.argument<String>("channel") ?: "",
                            call.argument<String>("alerts") ?: "",
                        )
                        askToNotify()
                    } else {
                        stopFollowing()
                    }
                    result.success(!away || follow())
                }
                "notice" -> {
                    if (away) {
                        Notices.say(
                            this,
                            call.argument<String>("title") ?: "",
                            call.argument<String>("text") ?: "",
                            call.argument<Boolean>("alert") == true,
                        )
                    }
                    result.success(away)
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, FIXES).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) {
                    fixes = sink
                }

                override fun onCancel(arguments: Any?) {
                    fixes = null
                }
            }
        )
    }

    private fun granted() =
        PERMISSIONS.any {
            ActivityCompat.checkSelfPermission(this, it) == PackageManager.PERMISSION_GRANTED
        }

    /**
     * Starts `FollowService`, which needs the location grant first: Android 14
     * refuses a location service to an app without it. False if it cannot run.
     */
    private fun follow(): Boolean {
        if (!granted()) return false
        return try {
            ContextCompat.startForegroundService(this, Intent(this, FollowService::class.java))
            true
        } catch (_: IllegalStateException) {
            // Android 12 refuses a start from the background
            false
        }
    }

    /** The service and its notification go, and so does an alert left in the shade */
    private fun stopFollowing() {
        stopService(Intent(this, FollowService::class.java))
        Notices.clear(this)
    }

    /** Without the grant the service still runs; only its notification is hidden */
    private fun askToNotify() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        val notify = Manifest.permission.POST_NOTIFICATIONS
        if (ActivityCompat.checkSelfPermission(this, notify) == PackageManager.PERMISSION_GRANTED) {
            return
        }
        ActivityCompat.requestPermissions(this, arrayOf(notify), NOTIFY_REQUEST)
    }

    /**
     * The newest fix any provider holds, taken at most `maxAgeMs` ago, as a
     * `{lat, lon}` map; null without the grant or without such a fix
     */
    private fun known(maxAgeMs: Long): Map<String, Double>? {
        if (!granted()) return null
        val newest =
            try {
                locations.allProviders.mapNotNull { locations.getLastKnownLocation(it) }.maxByOrNull { it.time }
            } catch (_: SecurityException) {
                null
            } ?: return null
        if (System.currentTimeMillis() - newest.time > maxAgeMs) return null
        return mapOf("lat" to newest.latitude, "lon" to newest.longitude)
    }

    /** True if anything is now feeding the stream */
    private fun listen(): Boolean {
        if (listening) return true
        // Location switched off entirely: no provider will ever answer, so
        // fail at once instead of leaving the caller waiting on a spinner
        val enabled =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                locations.isLocationEnabled
            } else {
                Settings.Secure.getInt(
                    contentResolver,
                    Settings.Secure.LOCATION_MODE,
                    Settings.Secure.LOCATION_MODE_OFF,
                ) != Settings.Secure.LOCATION_MODE_OFF
            }
        if (!enabled) return false
        // Both providers, because the one that answers first differs indoors
        // and out, and a fix from either is better than a blank map - unless
        // GPS-only was asked for, which listens to GPS alone
        val want =
            if (gpsOnly) {
                listOf(LocationManager.GPS_PROVIDER)
            } else {
                listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
            }
        val providers = want.filter { locations.allProviders.contains(it) }
        if (providers.isEmpty()) return false
        try {
            for (provider in providers) {
                locations.requestLocationUpdates(provider, 2000L, 5f, this)
                locations.getLastKnownLocation(provider)?.let {
                    if (System.currentTimeMillis() - it.time <= LAST_KNOWN_MS) onLocationChanged(it)
                }
            }
        } catch (_: SecurityException) {
            return false
        }
        listening = true
        return true
    }

    private fun unlisten() {
        if (!listening) return
        locations.removeUpdates(this)
        listening = false
    }

    override fun onLocationChanged(fix: Location) {
        if (fix.time <= lastT) return
        lastT = fix.time
        fixes?.success(
            mapOf(
                "lat" to fix.latitude,
                "lon" to fix.longitude,
                "accuracy" to fix.accuracy.toDouble(),
                "t" to fix.time.toDouble(),
            )
        )
    }

    override fun onRequestPermissionsResult(
        code: Int,
        permissions: Array<out String>,
        results: IntArray,
    ) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code != REQUEST) return
        val waiting = asking ?: return
        asking = null
        val on = granted() && listen()
        // `away` came while the location dialog was still up
        if (on && away) follow()
        waiting.success(on)
    }

    override fun onDestroy() {
        unlisten()
        stopFollowing()
        super.onDestroy()
    }

    override fun onPause() {
        // Nothing on this map is worth a fix taken while it is not on screen,
        // unless a journey is followed with it off
        if (!away) unlisten()
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        if (fixes != null && granted()) listen()
    }
}
