package io.github.quentinemusee.zeni

import java.io.IOException
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** What Crashlytics and Android are told of a crash of the Kotlin code. */
class CrashReportsTest {
    private val before = Thread.getDefaultUncaughtExceptionHandler()
    private val reported = mutableListOf<Throwable>()

    @Before
    fun listen() = Thread.setDefaultUncaughtExceptionHandler { _, error -> reported += error }

    @After
    fun leave() = Thread.setDefaultUncaughtExceptionHandler(before)

    private fun crash(error: Throwable) = Thread.getDefaultUncaughtExceptionHandler()!!
        .uncaughtException(Thread.currentThread(), error)

    @Test
    fun theTextsStayOnThePhone() {
        val error = IllegalStateException("Rent, 1 234,56 €", IOException("Camille"))
        CrashReports.hideTexts()
        crash(error)

        val report = reported.single()
        assertEquals("java.lang.IllegalStateException", report.message)
        assertEquals("java.io.IOException", report.cause?.message)
        assertArrayEquals(error.stackTrace, report.stackTrace)
        assertArrayEquals(error.cause?.stackTrace, report.cause?.stackTrace)
        val text = report.stackTraceToString()
        for (secret in listOf("Rent", "234", "€", "Camille")) {
            assertTrue(secret, secret !in text)
        }
    }

    @Test
    fun anErrorThatCausesItselfHasAnEnd() {
        val error = IllegalStateException()
        error.initCause(IOException(error))
        CrashReports.hideTexts()
        crash(error)
        assertEquals(9, generateSequence(reported.single()) { it.cause }.count())
    }
}
