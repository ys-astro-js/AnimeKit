package com.stratocanvas.animekit.core.analysis

import android.content.pm.ServiceInfo
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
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
    fun deniedForegroundPromotionIsNotRetriedForTheSameWorker() = runBlocking {
        var promotionAttempts = 0
        var denialReports = 0
        val updater = ForegroundProgressUpdater(
            promote = { _, _ ->
                promotionAttempts += 1
                throw IllegalStateException("background start denied")
            },
            isStartNotAllowed = { true },
            onStartNotAllowed = { denialReports += 1 },
        )

        updater.update(completed = 0, total = 7)
        updater.update(completed = 1, total = 7)

        assertEquals(1, promotionAttempts)
        assertEquals(1, denialReports)
    }

    @Test(expected = IllegalStateException::class)
    fun unexpectedForegroundFailureIsNotHidden() = runBlocking {
        val updater = ForegroundProgressUpdater(
            promote = { _, _ -> throw IllegalStateException("unexpected") },
            isStartNotAllowed = { false },
            onStartNotAllowed = {},
        )

        updater.update(completed = 0, total = 7)
    }

}
