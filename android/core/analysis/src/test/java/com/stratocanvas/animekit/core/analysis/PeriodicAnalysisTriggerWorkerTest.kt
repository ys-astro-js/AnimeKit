package com.stratocanvas.animekit.core.analysis

import java.io.IOException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class PeriodicAnalysisTriggerWorkerTest {
    @Test
    fun cancellationIsPropagated() {
        assertThrows(CancellationException::class.java) {
            runBlocking {
                performPeriodicAnalysis(
                    refreshMedia = { throw CancellationException("cancelled") },
                    requestAnalysis = {},
                )
            }
        }
    }

    @Test
    fun ordinaryFailureRequestsRetry() = runBlocking {
        val outcome = performPeriodicAnalysis(
            refreshMedia = { throw IOException("temporary failure") },
            requestAnalysis = {},
        )

        assertEquals(PeriodicAnalysisOutcome.Retry, outcome)
    }

    @Test
    fun successfulRefreshRequestsAnalysis() = runBlocking {
        var requested = false

        val outcome = performPeriodicAnalysis(
            refreshMedia = {},
            requestAnalysis = { requested = true },
        )

        assertEquals(PeriodicAnalysisOutcome.Completed, outcome)
        assertEquals(true, requested)
    }
}
