package `in`.buildto.customer

import android.content.Intent
import android.content.pm.PackageManager
import android.location.Geocoder
import java.util.Locale
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var clerkBridge: com.grozo.clerk.GrozoClerkBridge? = null

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        clerkBridge?.onActivityResult(requestCode, resultCode)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        clerkBridge?.detach(); clerkBridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
    @Suppress("DEPRECATION")
    private fun mapsAvailable(): Boolean {
        return try {
            val info = packageManager.getApplicationInfo(packageName, PackageManager.GET_META_DATA)
            val key = info.metaData?.getString("com.google.android.geo.API_KEY")
            if (key.isNullOrBlank()) {
                false
            } else {
                packageManager.getPackageInfo("com.google.android.gms", 0)
                true
            }
        } catch (e: Exception) {
            false
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        clerkBridge = com.grozo.clerk.GrozoClerkBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        // User-initiated, foreground-only address lookup. Never log coordinates.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "in.buildto.customer/location")
            .setMethodCallHandler { call, result ->
                if (call.method != "reverseLocation") {
                    result.notImplemented()
                } else {
                    val lat = call.argument<Double>("latitude")
                    val lng = call.argument<Double>("longitude")
                    if (lat == null || lng == null || !lat.isFinite() || !lng.isFinite() ||
                        lat !in -90.0..90.0 || lng !in -180.0..180.0) {
                        result.error("INVALID_LOCATION", "Invalid location", null)
                    } else {
                        Thread {
                            try {
                                @Suppress("DEPRECATION")
                                val address = Geocoder(this, Locale.getDefault())
                                    .getFromLocation(lat, lng, 1)?.firstOrNull()
                                val value = address?.let {
                                    mapOf(
                                        "city" to it.locality,
                                        "district" to it.subAdminArea,
                                        "locality" to (it.subLocality ?: it.locality),
                                        "postalCode" to it.postalCode,
                                        "countryCode" to it.countryCode
                                    )
                                }
                                runOnUiThread { result.success(value) }
                            } catch (e: Exception) {
                                runOnUiThread {
                                    result.error("LOOKUP_UNAVAILABLE", "Address lookup unavailable", null)
                                }
                            }
                        }.start()
                    }
                }
            }
        // Lets the app send the user to this app's system notification settings when they
        // have turned notifications off (see lib/services/push/system_settings.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "in.buildto.customer/system")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openNotificationSettings" -> {
                        try {
                            val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    // Android 13+ (API 33) shows a notification permission dialog; older versions have none.
                    "hasPermissionDialog" -> result.success(android.os.Build.VERSION.SDK_INT >= 33)
                    // True only when this build carries a Maps key (see MAPS_API_KEY in build.gradle.kts)
                    // and Google Play services are installed; otherwise the app shows its plain map.
                    "mapsAvailable" -> result.success(mapsAvailable())
                    else -> result.notImplemented()
                }
            }
    }
}
