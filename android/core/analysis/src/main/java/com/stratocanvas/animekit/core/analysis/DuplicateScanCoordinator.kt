package com.stratocanvas.animekit.core.analysis

import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequest
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import com.stratocanvas.animekit.core.domain.DuplicateScanState
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

interface DuplicateScanCoordinator {
    val state: Flow<DuplicateScanState>

    suspend fun requestScan()
}

class WorkManagerDuplicateScanCoordinator(
    private val workManager: WorkManager,
    private val repository: com.stratocanvas.animekit.core.domain.DuplicateScanRepository,
) : DuplicateScanCoordinator {
    private val operationMutex = Mutex()

    override val state: Flow<DuplicateScanState> = repository.scanState

    override suspend fun requestScan() {
        operationMutex.withLock {
            workManager.enqueueUniqueWork(
                ANALYSIS_CHAIN_NAME,
                DUPLICATE_SCAN_WORK_POLICY,
                duplicateScanWorkRequest(),
            )
        }
    }
}

internal const val DUPLICATE_SCAN_WORK_TAG = "animekit.duplicate-scan"
internal val DUPLICATE_SCAN_WORK_POLICY = ExistingWorkPolicy.APPEND_OR_REPLACE

internal fun duplicateScanWorkRequest(): OneTimeWorkRequest =
    OneTimeWorkRequestBuilder<DuplicateScanWorker>()
        .addTag(DUPLICATE_SCAN_WORK_TAG)
        .build()
