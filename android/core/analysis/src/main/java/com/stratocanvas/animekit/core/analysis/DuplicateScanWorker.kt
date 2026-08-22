package com.stratocanvas.animekit.core.analysis

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters
import androidx.work.workDataOf

class DuplicateScanWorker(
    appContext: Context,
    workerParameters: WorkerParameters,
    private val processor: DuplicateScanProcessor,
) : CoroutineWorker(appContext, workerParameters) {
    override suspend fun doWork(): Result = when (val outcome = processor.process()) {
        DuplicateScanOutcome.Completed -> Result.success()
        is DuplicateScanOutcome.Failed -> Result.failure(
            workDataOf(ERROR_KEY to outcome.message),
        )
    }

    companion object {
        const val ERROR_KEY = "duplicate_scan_error"
    }
}
