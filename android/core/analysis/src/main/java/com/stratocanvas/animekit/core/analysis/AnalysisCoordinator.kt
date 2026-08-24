package com.stratocanvas.animekit.core.analysis

import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.await
import androidx.work.workDataOf
import com.stratocanvas.animekit.core.domain.AnalysisRepository
import com.stratocanvas.animekit.core.domain.AnalysisRun
import com.stratocanvas.animekit.core.domain.AnalysisRunState
import com.stratocanvas.animekit.core.domain.AnalysisStatus
import com.stratocanvas.animekit.core.domain.ExclusiveOperationLock
import com.stratocanvas.animekit.core.domain.ReanalysisRequestResult
import com.stratocanvas.animekit.core.ml.MlContract
import java.time.Clock
import java.time.Duration
import java.util.UUID
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

interface AnalysisCoordinator {
    val status: Flow<AnalysisStatus>

    suspend fun requestAnalysis()

    suspend fun requestReanalysis(photoId: String): ReanalysisRequestResult

    suspend fun cancel()

    fun registerDailyAnalysis()
}

class WorkManagerAnalysisCoordinator(
    private val workManager: WorkManager,
    private val repository: AnalysisRepository,
    private val runId: () -> String = { UUID.randomUUID().toString() },
    private val clock: Clock = Clock.systemUTC(),
    private val exclusiveLock: ExclusiveOperationLock? = null,
) : AnalysisCoordinator {
    private val operationMutex = Mutex()

    override val status: Flow<AnalysisStatus> = repository.latestAnalysisRun.map { run ->
        run?.let(AnalysisStatus::Current) ?: AnalysisStatus.Idle
    }

    override suspend fun requestAnalysis() {
        withExclusive {
            operationMutex.withLock {
                val requestedRun = repository.requestAnalysisRun(
                    runId = runId(),
                    revision = MlContract.ANALYSIS_REVISION,
                    createdAtMillis = clock.millis(),
                )
                enqueueAnalysisThenDuplicateScan(requestedRun)
            }
        }
    }

    override suspend fun requestReanalysis(photoId: String): ReanalysisRequestResult =
        withExclusive {
            operationMutex.withLock {
                val result = repository.requestReanalysisRun(
                    photoId = photoId,
                    runId = runId(),
                    revision = MlContract.ANALYSIS_REVISION,
                    createdAtMillis = clock.millis(),
                )
                if (result is ReanalysisRequestResult.Enqueued) {
                    enqueueAnalysisThenDuplicateScan(result.run)
                }
                result
            }
        }

    private fun enqueueAnalysisThenDuplicateScan(run: AnalysisRun) {
        if (run.state == AnalysisRunState.Completed) {
            workManager.enqueueUniqueWork(
                ANALYSIS_CHAIN_NAME,
                ANALYSIS_WORK_POLICY,
                duplicateScanWorkRequest(),
            )
            return
        }
        val analysisRequest = OneTimeWorkRequestBuilder<AnalysisWorker>()
            .setInputData(workDataOf(AnalysisWorker.RUN_ID_KEY to run.id))
            .setConstraints(analysisConstraints())
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, INITIAL_BACKOFF)
            .addTag(ANALYSIS_WORK_TAG)
            .build()
        workManager.beginUniqueWork(
            ANALYSIS_CHAIN_NAME,
            ANALYSIS_WORK_POLICY,
            analysisRequest,
        )
            .then(duplicateScanWorkRequest())
            .enqueue()
    }

    override suspend fun cancel() {
        withExclusive {
            operationMutex.withLock {
                val currentRun = repository.latestAnalysisRun.first() ?: return@withLock
                workManager.cancelUniqueWork(ANALYSIS_CHAIN_NAME).await()
                repository.cancelRun(currentRun.id, clock.millis())
            }
        }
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

    private suspend fun <T> withExclusive(block: suspend () -> T): T {
        val lock = exclusiveLock
        return if (lock == null) block() else lock.withLock(block)
    }
}

internal fun analysisConstraints(): Constraints = Constraints.Builder()
    .setRequiresBatteryNotLow(true)
    .setRequiresStorageNotLow(true)
    .build()

internal const val ANALYSIS_CHAIN_NAME = "animekit.analysis.chain"
internal const val ANALYSIS_WORK_TAG = "animekit.analysis"
internal const val DAILY_TRIGGER_NAME = "animekit.analysis.daily-trigger"
internal val ANALYSIS_WORK_POLICY = ExistingWorkPolicy.APPEND_OR_REPLACE
private val INITIAL_BACKOFF: Duration = Duration.ofSeconds(30)
private val DAILY_INTERVAL: Duration = Duration.ofHours(24)
