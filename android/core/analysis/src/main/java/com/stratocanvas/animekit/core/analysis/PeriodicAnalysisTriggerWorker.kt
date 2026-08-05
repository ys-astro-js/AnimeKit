package com.stratocanvas.animekit.core.analysis

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters
import kotlinx.coroutines.CancellationException

class PeriodicAnalysisTriggerWorker(
    appContext: Context,
    workerParameters: WorkerParameters,
    private val refreshMedia: suspend () -> Unit,
    private val analysisCoordinator: AnalysisCoordinator,
) : CoroutineWorker(appContext, workerParameters) {
    override suspend fun doWork(): Result = when (
        performPeriodicAnalysis(refreshMedia, analysisCoordinator::requestAnalysis)
    ) {
        PeriodicAnalysisOutcome.Completed -> Result.success()
        PeriodicAnalysisOutcome.Retry -> Result.retry()
    }
}

internal enum class PeriodicAnalysisOutcome {
    Completed,
    Retry,
}

internal suspend fun performPeriodicAnalysis(
    refreshMedia: suspend () -> Unit,
    requestAnalysis: suspend () -> Unit,
): PeriodicAnalysisOutcome = try {
    refreshMedia()
    requestAnalysis()
    PeriodicAnalysisOutcome.Completed
} catch (cancellation: CancellationException) {
    throw cancellation
} catch (_: Exception) {
    PeriodicAnalysisOutcome.Retry
}
