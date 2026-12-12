package io.github.quentinemusee.zeni

import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ResolveInfo
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Links leaving the consent web view (lib/core/platform/external_links.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zeni/external_links")
            .setMethodCallHandler { call, result ->
                val arg = call.arguments as? String
                when {
                    arg == null -> result.success(null)
                    call.method == "open" -> result.success(open(Uri.parse(arg)))
                    call.method == "openOpenByDefault" ->
                        result.success(openOpenByDefault(arg))
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Opens [uri] outside the app. When an app other than a browser (or Zeni)
     * claims the link, opens it in the default browser instead, so that app
     * cannot take the page over, and returns that app's package and label.
     * Returns null when the link went to its usual handler, and
     * `{"error": "no_handler"}` when nothing could open it.
     */
    private fun open(uri: Uri): Map<String, String>? {
        val view = Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE)
        val handler = resolve(view)?.activityInfo?.packageName
        val browsers = browserPackages()
        val claimedByApp = uri.scheme in setOf("http", "https") &&
            handler != null &&
            handler != packageName &&
            handler != "android" &&
            handler !in browsers
        val browser = if (claimedByApp) defaultBrowser(browsers) else null
        if (handler == null || !claimedByApp || browser == null) {
            return if (start(view)) null else mapOf("error" to "no_handler")
        }
        start(Intent(view).setPackage(browser))
        return mapOf("package" to handler, "label" to label(handler))
    }

    private fun resolve(intent: Intent): ResolveInfo? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.resolveActivity(
                intent,
                PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_DEFAULT_ONLY.toLong()),
            )
        } else {
            @Suppress("DEPRECATION")
            packageManager.resolveActivity(intent, PackageManager.MATCH_DEFAULT_ONLY)
        }

    private fun browserSelector(): Intent =
        Intent.makeMainSelectorActivity(Intent.ACTION_MAIN, Intent.CATEGORY_APP_BROWSER)

    private fun browserPackages(): Set<String> {
        val selector = browserSelector()
        val infos = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.queryIntentActivities(selector, PackageManager.ResolveInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            packageManager.queryIntentActivities(selector, 0)
        }
        return infos.map { it.activityInfo.packageName }.toSet()
    }

    /** The browser the user chose as default, or the only one installed. */
    private fun defaultBrowser(browsers: Set<String>): String? {
        val chosen = resolve(browserSelector())?.activityInfo?.packageName
        return when {
            chosen != null && chosen in browsers -> chosen
            else -> browsers.firstOrNull()
        }
    }

    private fun label(pkg: String): String =
        try {
            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getApplicationInfo(pkg, PackageManager.ApplicationInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                packageManager.getApplicationInfo(pkg, 0)
            }
            packageManager.getApplicationLabel(info).toString()
        } catch (e: PackageManager.NameNotFoundException) {
            pkg
        }

    private fun start(intent: Intent): Boolean =
        try {
            startActivity(intent)
            true
        } catch (e: Exception) {
            false
        }

    /** Opens the "Open by default" settings of [pkg] (app details before Android 12). */
    private fun openOpenByDefault(pkg: String): Boolean {
        val uri = Uri.fromParts("package", pkg, null)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            start(Intent(Settings.ACTION_APP_OPEN_BY_DEFAULT_SETTINGS, uri))
        ) {
            return true
        }
        return start(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, uri))
    }
}
