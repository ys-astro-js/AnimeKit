package com.stratocanvas.animekit.core.analysis

import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.workDataOf
import com.stratocanvas.animekit.core.domain.AnalysisRepository
import com.stratocanvas.animekit.core.domain.AnalysisStatus
import java.time.Duration
import java.util.UUID
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map

interface AnalysisCoordinator {
    val status: Flow<AnalysisStatus>

    fun requestAnalysis()

    fun cancel()

    fun registerDailyAnalysis()
}

class WorkManagerAnalysisCoordinator(
    private val workManager: WorkManager,
    repository: AnalysisRepository,
    private val runId: () -> String = { UUID.randomUUID().toString() },
) : AnalysisCoordinator {
    override val status: Flow<AnalysisStatus> = repository.latestAnalysisRun.map { run ->
        run?.let(AnalysisStatus::Current) ?: AnalysisStatus.Idle
    }

    override fun requestAnalysis() {
        val request = OneTimeWorkRequestBuilder<AnalysisWorker>()
            .setInputData(workDataOf(AnalysisWorker.RUN_ID_KEY to runId()))
            .setConstraints(analysisConstraints())
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, INITIAL_BACKOFF)
            .addTag(ANALYSIS_WORK_TAG)
            .build()
        workManager.beginUniqueWork(
            ANALYSIS_CHAIN_NAME,
            ExistingWorkPolicy.APPEND_OR_REPLACE,
            request,
        ).enqueue()
    }

    override fun cancel() {
        workManager.cancelUniqueWork(ANALYSIS_CHAIN_NAME)
    }

    override fun registerDailyAnalysis() {
        val request = PeriodicWorkRequestBuilder<PeriodicAnalysisTriggerWorker>(DAILY_INTERVAL)
            .setConstraints(analysisConstraints())
            .build()
        workManager.enqueueUniquePeriodicWork(
            DAILY_TRIGGER_NAME,
            ExistingPeriodicWorkPolicy.KEEP,
            request,
        )
    }
}

internal fun analysisConstraints(): Constraints = Constraints.Builder()
    .setRequiresBatteryNotLow(true)
    .setRequiresStorageNotLow(true)
    .build()

internal const val ANALYSIS_CHAIN_NAME = "animekit.analysis.chain"
internal const val ANALYSIS_WORK_TAG = "animekit.analysis"
internal const val DAILY_TRIGGER_NAME = "animekit.analysis.daily-trigger"
private val INITIAL_BACKOFF: Duration = Duration.ofSeconds(30)
private val DAILY_INTERVAL: Duration = Duration.ofHours(24)
