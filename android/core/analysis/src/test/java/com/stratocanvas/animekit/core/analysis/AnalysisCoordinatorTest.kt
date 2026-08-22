package com.stratocanvas.animekit.core.analysis

import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import com.stratocanvas.animekit.core.domain.AnalysisRun
import com.stratocanvas.animekit.core.domain.AnalysisRunState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AnalysisCoordinatorTest {
    @Test
    fun analysisRunDerivedStateUsesOneSharedPolicy() {
        val queued = run("queued", AnalysisRunState.Queued)
        val completed = run("completed", AnalysisRunState.Completed)

        assertTrue(queued.isActive)
        assertFalse(queued.isTerminal)
        assertFalse(completed.isActive)
        assertTrue(completed.isTerminal)
    }

    @Test
    fun zeroPhotoProgressOnlyCompletesForCompletedRun() {
        assertEquals(0f, run("queued", AnalysisRunState.Queued, totalPhotos = 0).progressFraction)
        assertEquals(1f, run("completed", AnalysisRunState.Completed, totalPhotos = 0).progressFraction)
    }

    @Test
    fun reanalysisSerializesOnTheExistingUniqueAnalysisChain() {
        assertEquals("animekit.analysis.chain", ANALYSIS_CHAIN_NAME)
        assertEquals(ExistingWorkPolicy.APPEND_OR_REPLACE, ANALYSIS_WORK_POLICY)
    }

    @Test
    fun duplicateScanUsesTheAnalysisChainWithoutDeferrableConstraints() {
        val request = duplicateScanWorkRequest()

        assertEquals(ExistingWorkPolicy.APPEND_OR_REPLACE, DUPLICATE_SCAN_WORK_POLICY)
        assertEquals(DuplicateScanWorker::class.java.name, request.workSpec.workerClassName)
        assertEquals(Constraints.NONE, request.workSpec.constraints)
    }

    private fun run(
        id: String,
        state: AnalysisRunState,
        totalPhotos: Int = 2,
    ): AnalysisRun = AnalysisRun(
        id = id,
        revision = "revision",
        state = state,
        createdAtMillis = 1L,
        startedAtMillis = null,
        finishedAtMillis = null,
        totalPhotos = totalPhotos,
        succeededPhotos = 0,
        failedPhotos = 0,
        currentPhotoId = null,
        lastFailureKind = null,
        lastError = null,
        affectedCharacterIds = emptySet(),
    )
}
