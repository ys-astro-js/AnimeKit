package com.stratocanvas.animekit.core.analysis

import android.content.pm.ServiceInfo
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

}
