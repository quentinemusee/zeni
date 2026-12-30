package io.github.quentinemusee.zeni

import android.app.Application
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.shadow.api.Shadow

/** Firebase forgets the phone of who signed out without a network. */
@RunWith(RobolectricTestRunner::class)
class ForgetPhoneTest {
    private val context: Application = RuntimeEnvironment.getApplication()
    private val jobs = context.getSystemService(JobScheduler::class.java)
    private val firebase = ForgetPhone.unregister
    private val job = Shadow.newInstanceOf(JobParameters::class.java)

    /** Whether Firebase can be reached. */
    private var reachable = false

    init {
        ForgetPhone.unregister = { done -> done(reachable) }
    }

    @After
    fun leave() {
        ForgetPhone.unregister = firebase
    }

    @Test
    fun itWaitsForANetworkWithoutTheApp() {
        ForgetPhone.later(context)
        val planned = jobs.allPendingJobs.single()
        assertEquals(ForgetPhone::class.java.name, planned.service.className)
        assertEquals(JobInfo.NETWORK_TYPE_ANY, planned.networkType)
        ForgetPhone.later(context)
        assertEquals(1, jobs.allPendingJobs.size)
    }

    @Test
    fun itIsNotNeededOnceSomeoneSignsIn() {
        ForgetPhone.later(context)
        ForgetPhone.cancel(context)
        assertTrue(jobs.allPendingJobs.isEmpty())
    }

    @Test
    fun itTriesAgainUntilFirebaseAnswers() {
        val service = Robolectric.setupService(ForgetPhone::class.java)
        assertTrue(service.onStartJob(job))
        assertTrue(shadowOf(service).isJobFinished)
        assertTrue(shadowOf(service).isRescheduleNeeded)

        reachable = true
        val next = Robolectric.setupService(ForgetPhone::class.java)
        next.onStartJob(job)
        assertTrue(shadowOf(next).isJobFinished)
        assertTrue(!shadowOf(next).isRescheduleNeeded)
    }
}
