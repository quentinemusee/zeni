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
                when (call.method) {
                    "open" -> {
                        val url = call.argument<String>("url")
                        val inBrowser = call.argument<Boolean>("inBrowser") ?: false
                        result.success(url?.let { open(Uri.parse(it), inBrowser) })
                    }
                    "openOpenByDefault" ->
                        result.success((call.arguments as? String)?.let(::openOpenByDefault))
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Opens [uri] outside the app. With [inBrowser], a web page goes to the
     * default browser explicitly, so an app that claims the link (an App Link,
     * such as a bank app) cannot take it over; otherwise, and for links to
     * Zeni itself and other schemes, it goes to its usual handler. When an app other than a browser is seen claiming
     * the page, returns its package and label (apps are only visible through
     * the manifest `<queries>`, so it is often unseen). Returns null when no
     * app was seen, and `{"error": "no_handler"}` when nothing opened it.
     */
    private fun open(uri: Uri, inBrowser: Boolean): Map<String, String>? {
        val view = Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE)
        val handler = resolve(view)?.activityInfo?.packageName
        val browsers = browserPackages()
        val web = uri.scheme == "http" || uri.scheme == "https"
        val browser =
            if (inBrowser && web && handler != packageName) defaultBrowser(browsers) else null
        val opened = (browser != null && start(Intent(view).setPackage(browser))) || start(view)
        if (!opened) return mapOf("error" to "no_handler")
        val claimedByApp = browser != null &&
            handler != null &&
            handler != "android" &&
            handler !in browsers
        return if (claimedByApp && handler != null) {
            mapOf("package" to handler, "label" to label(handler))
        } else {
            null
        }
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
