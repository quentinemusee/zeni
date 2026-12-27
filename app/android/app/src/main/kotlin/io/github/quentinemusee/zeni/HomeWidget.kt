package io.github.quentinemusee.zeni

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import io.github.quentinemusee.zeni.widget.Widgets

/**
 * The widget of the home screen, for lib/core/platform/home_widget.dart. It
 * shows the texts that Dart gives it: what the app hides, it never knows.
 */
class HomeWidget(
    private val context: Context,
    /** Nothing more comes from an app that only started for the widget. */
    private val done: () -> Unit = {},
) : EventChannel.StreamHandler {
    private val widgets by lazy { Widgets(context) }

    private var channel: MethodChannel? = null

    /** Where to tell what the user touches. */
    private var taps: EventChannel.EventSink? = null

    /** The touch that opened the app, until it can be told. */
    private var tapped: Map<String, String?>? = null

    fun connect(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "zeni/home_widget").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "isPlaced" -> result.success(widgets.ids().isNotEmpty())
                    "add" -> result.success(widgets.add())
                    "show" -> {
                        widgets.show(call.arguments as String)
                        result.success(null)
                    }
                    "done" -> {
                        result.success(null)
                        done()
                    }
                    else -> result.notImplemented()
                }
            }
        }
        EventChannel(messenger, "zeni/home_widget/opened").setStreamHandler(this)
    }

    /** Has Dart show what is new, then tells [done]. */
    fun refresh(done: () -> Unit = {}) {
        val answer = object : MethodChannel.Result {
            override fun success(result: Any?) = done()

            override fun error(code: String, message: String?, details: Any?) = done()

            override fun notImplemented() = done()
        }
        channel?.invokeMethod("refresh", null, answer) ?: done()
    }

    /** Tells the app about the touch [intent] comes from, if it does. */
    fun open(intent: Intent) {
        if (intent.action?.startsWith(OPEN) != true) return
        val tap = listOf(SPACE, BUDGET).associateWith(intent::getStringExtra)
        val taps = taps
        if (taps == null) tapped = tap else taps.success(tap)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        taps = events
        tapped?.let(events::success)
        tapped = null
    }

    override fun onCancel(arguments: Any?) {
        taps = null
    }

    companion object {
        private const val OPEN = "io.github.quentinemusee.zeni.OPEN"
        private const val SPACE = "space"
        private const val BUDGET = "budget"

        /** The one of the app, as long as it has its screens. */
        var app: HomeWidget? = null

        /**
         * Opens the app on [space], or on its [budget]. Android only tells two
         * of these apart by their action.
         */
        fun open(context: Context, space: String?, budget: String?): PendingIntent {
            val intent = Intent(context, MainActivity::class.java)
                .setAction("$OPEN/$space/$budget")
                // What the app may have opened above its pages goes away.
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                .putExtra(SPACE, space)
                .putExtra(BUDGET, budget)
            return PendingIntent.getActivity(context, 0, intent, PendingIntent.FLAG_IMMUTABLE)
        }
    }
}
