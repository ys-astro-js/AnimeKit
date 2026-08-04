package com.stratocanvas.animekit.core.analysis

import android.content.pm.ServiceInfo
import com.stratocanvas.animekit.core.domain.AnalysisFailureKind
import com.stratocanvas.animekit.core.domain.AnalysisRun
import com.stratocanvas.animekit.core.domain.AnalysisRunState
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AnalysisWorkerTest {
    @Test
    fun foregroundServiceTypeUsesDataSyncBeforeApi35() {
        assertEquals(
            ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
            analysisForegroundServiceType(34),
        )
    }

    @Test
    fun foregroundServiceTypeUsesMediaProcessingFromApi35() {
        assertEquals(
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROCESSING,
            analysisForegroundServiceType(35),
        )
    }

    @Test
    fun failureIsNotRecordedWhenRunWasNotCreated() = runBlocking {
        var recorded = false

        recordAnalysisRunFailureIfPresent(
            loadRun = { null },
            recordFailure = { recorded = true },
        )

        assertFalse(recorded)
    }

    @Test
    fun failureIsRecordedForExistingRun() = runBlocking {
        var recorded = false

        recordAnalysisRunFailureIfPresent(
            loadRun = { testRun() },
            recordFailure = { recorded = true },
        )

        assertTrue(recorded)
    }

    private fun testRun(): AnalysisRun = AnalysisRun(
        id = "run-id",
        revision = "revision",
        state = AnalysisRunState.Running,
        createdAtMillis = 1L,
        startedAtMillis = 2L,
        finishedAtMillis = null,
        totalPhotos = 1,
        succeededPhotos = 0,
        failedPhotos = 0,
        currentPhotoId = null,
        lastFailureKind = AnalysisFailureKind.Worker,
        lastError = null,
        affectedCharacterIds = emptySet(),
    )
}
