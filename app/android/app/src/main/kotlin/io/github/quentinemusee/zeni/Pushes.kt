package io.github.quentinemusee.zeni

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import androidx.activity.result.contract.ActivityResultContracts.RequestPermission
import androidx.activity.result.contract.ActivityResultContracts.StartActivityForResult
import com.google.firebase.FirebaseApp
import com.google.firebase.installations.FirebaseInstallations
import com.google.firebase.messaging.FirebaseMessaging
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * The notifications Zeni receives while it is not on the screen, for
 * lib/core/platform/pushes.dart. Firebase shows them by itself.
 *
 * Not with the plugins of FlutterFire: they keep the texts of the last hundred
 * notifications on the phone, unencrypted, even once the user has signed out.
 */
class Pushes(private val activity: FlutterFragmentActivity) : EventChannel.StreamHandler {
    // Both have to be there before the activity starts.
    private val permission =
        activity.registerForActivityResult(RequestPermission()) {
            rememberRefusal()
            answer()
        }
    private val settings =
        activity.registerForActivityResult(StartActivityForResult()) { answer() }

    private val manager by lazy { activity.getSystemService(NotificationManager::class.java) }
    private val memory by lazy { activity.getPreferences(Context.MODE_PRIVATE) }

    /** Who waits for the answer of the user. */
    private val asking = mutableListOf<MethodChannel.Result>()

    /** Where to tell the notifications the user taps. */
    private var taps: EventChannel.EventSink? = null

    /** The one that opened the app, until it can be told. */
    private var tapped: String? = null

    fun connect(messenger: BinaryMessenger) {
        MethodChannel(messenger, "zeni/pushes").setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(status())
                "ask" -> ask(result)
                "register" -> {
                    ForgetPhone.cancel(activity)
                    createChannel(call.argument("name"), call.argument("description"))
                    val address = FirebaseMessaging.getInstance().register()
                        .onSuccessTask { FirebaseInstallations.getInstance().id }
                    address.addOnCompleteListener {
                        result.success(if (it.isSuccessful) it.result else null)
                    }
                }
                "unregister" ->
                    ForgetPhone.unregister { forgotten ->
                        // The app may never be opened again to try once more.
                        if (forgotten) ForgetPhone.cancel(activity) else ForgetPhone.later(activity)
                        result.success(forgotten)
                    }
                "clear" -> {
                    manager.cancelAll()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(messenger, "zeni/pushes/opened").setStreamHandler(this)
    }

    /** Tells the app about the notification [intent] comes from, if it does. */
    fun open(intent: Intent) {
        val id = intent.getStringExtra("notification_id") ?: return
        val taps = taps
        if (taps == null) tapped = id else taps.success(id)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        taps = events
        tapped?.let(events::success)
        tapped = null
    }

    override fun onCancel(arguments: Any?) {
        taps = null
    }

    private fun status(): String = when {
        // The flavor has no Firebase app (values/firebase.xml).
        FirebaseApp.getApps(activity).isEmpty() -> "unavailable"
        manager.areNotificationsEnabled() &&
            manager.getNotificationChannel(CHANNEL)?.importance !=
            NotificationManager.IMPORTANCE_NONE -> "on"
        else -> "off"
    }

    /** The app creates it again each time: its name follows the language. */
    private fun createChannel(name: String?, description: String?) {
        val channel =
            NotificationChannel(CHANNEL, name, NotificationManager.IMPORTANCE_DEFAULT)
        channel.description = description
        manager.createNotificationChannel(channel)
    }

    private fun ask(result: MethodChannel.Result) {
        asking += result
        if (asking.size > 1) return
        if (status() != "off") return answer()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && androidAsks()) {
            return permission.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
        try {
            settings.launch(
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName),
            )
        } catch (e: ActivityNotFoundException) {
            answer()
        }
    }

    private fun answer() {
        asking.forEach { it.success(status()) }
        asking.clear()
    }

    /**
     * Whether Android asks the user when told to: from Android 13 on, and until
     * they have refused twice. Android tells the first refusal, and answers as
     * if there had been none after the second.
     */
    private fun androidAsks(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return false
        val permission = Manifest.permission.POST_NOTIFICATIONS
        // Then only the channel is off.
        if (activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
            return false
        }
        rememberRefusal()
        return activity.shouldShowRequestPermissionRationale(permission) ||
            !memory.getBoolean(REFUSED, false)
    }

    private fun rememberRefusal() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (activity.shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)) {
            memory.edit().putBoolean(REFUSED, true).apply()
        }
    }

    private companion object {
        /** The one the server names (supabase/functions/_shared/notifications/fcm.ts). */
        const val CHANNEL = "alerts"

        const val REFUSED = "notifications_refused"
    }
}
