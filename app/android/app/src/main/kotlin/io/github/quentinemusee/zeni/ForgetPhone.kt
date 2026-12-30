package io.github.quentinemusee.zeni

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import com.google.firebase.messaging.FirebaseMessaging

/**
 * Has Firebase forget the phone once it has a network, when it could not at
 * the time: its user signed out without one, and may never open the app
 * again. The alerts of the account would keep showing otherwise.
 */
class ForgetPhone : JobService() {
    override fun onStartJob(job: JobParameters): Boolean {
        unregister { forgotten ->
            // Android tries again later, a little longer each time.
            jobFinished(job, !forgotten)
        }
        return true
    }

    override fun onStopJob(job: JobParameters): Boolean = true

    companion object {
        private const val JOB = 20261230

        /** Asks Firebase, and tells whether it forgot the phone. */
        var unregister: (done: (Boolean) -> Unit) -> Unit = { done ->
            FirebaseMessaging.getInstance().unregister().addOnCompleteListener {
                done(it.isSuccessful)
            }
        }

        /** As soon as the phone has a network, with or without the app. */
        fun later(context: Context) {
            val job = JobInfo.Builder(JOB, ComponentName(context, ForgetPhone::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .build()
            jobs(context).schedule(job)
        }

        /** Someone uses the alerts again, or Firebase forgot the phone meanwhile. */
        fun cancel(context: Context) = jobs(context).cancel(JOB)

        private fun jobs(context: Context) = context.getSystemService(JobScheduler::class.java)
    }
}
