package io.github.quentinemusee.zeni

import android.app.Application

/** Comes before all the rest, be it a screen or a notification that starts Zeni. */
class ZeniApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        CrashReports(this).keepDataHome()
    }
}
