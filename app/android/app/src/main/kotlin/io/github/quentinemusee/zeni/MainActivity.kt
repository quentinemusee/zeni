package io.github.quentinemusee.zeni

import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Bank apps that take over the consent page: is one installed, and
        // open its "Open by default" settings (lib/core/platform).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zeni/app_settings")
            .setMethodCallHandler { call, result ->
                val pkg = call.arguments as? String
                when {
                    pkg == null -> result.success(false)
                    call.method == "isInstalled" -> result.success(isInstalled(pkg))
                    call.method == "openOpenByDefault" -> result.success(openOpenByDefault(pkg))
                    else -> result.notImplemented()
                }
            }
    }

    private fun isInstalled(pkg: String): Boolean =
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(pkg, PackageManager.PackageInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(pkg, 0)
            }
            true
        } catch (e: PackageManager.NameNotFoundException) {
            false
        }

    private fun openOpenByDefault(pkg: String): Boolean {
        val uri = Uri.fromParts("package", pkg, null)
        val actions = buildList {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                add(Settings.ACTION_APP_OPEN_BY_DEFAULT_SETTINGS)
            }
            add(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
        }
        for (action in actions) {
            try {
                startActivity(Intent(action, uri))
                return true
            } catch (e: Exception) {
                // Not available on this device: try the next screen.
            }
        }
        return false
    }
}
