package com.stratocanvas.animekit.core.analysis

import androidx.work.WorkManager
import androidx.work.await
import com.stratocanvas.animekit.core.domain.AnalysisWorkQueue
import com.stratocanvas.animekit.core.domain.CharacterDataArchiveCodec
import com.stratocanvas.animekit.core.domain.CharacterDataArchiveContract
import com.stratocanvas.animekit.core.domain.CharacterDataArchiveException
import com.stratocanvas.animekit.core.domain.CharacterDataImportMode
import com.stratocanvas.animekit.core.domain.CharacterDataOperationResult
import com.stratocanvas.animekit.core.domain.CharacterDataOperations
import com.stratocanvas.animekit.core.domain.CharacterDataRepository
import com.stratocanvas.animekit.core.domain.ExclusiveOperationLock
import com.stratocanvas.animekit.core.domain.LibraryResetHost
import com.stratocanvas.animekit.core.domain.PortableCharacter
import java.time.Clock
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.first

class CharacterDataCoordinator(
    private val repository: CharacterDataRepository,
    private val exclusiveLock: ExclusiveOperationLock,
    private val isExternallyBusy: suspend () -> Boolean,
    busy: StateFlow<Boolean>,
    private val libraryReset: LibraryResetHost,
    private val workQueue: AnalysisWorkQueue,
    private val reviewRefresh: suspend () -> Unit,
    private val embeddingModelVersion: String,
    private val clock: Clock = Clock.systemUTC(),
    private val zoneId: ZoneId = ZoneId.systemDefault(),
) : CharacterDataOperations {
    override val isBusy: StateFlow<Boolean> = busy

    override suspend fun exportArchive(): CharacterDataOperationResult =
        exclusiveOrBusy {
            try {
                val characters = repository.exportPortableCharacters()
                CharacterDataOperationResult.Exported(
                    bytes = CharacterDataArchiveCodec.encode(characters, embeddingModelVersion),
                    fileName = exportFileName(),
                )
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (error: CharacterDataArchiveException) {
                CharacterDataOperationResult.ArchiveFailure(error)
            } catch (error: Exception) {
                CharacterDataOperationResult.DatabaseFailure(error.message ?: error.javaClass.simpleName)
            }
        }

    override suspend fun importArchive(
        characters: List<PortableCharacter>,
        mode: CharacterDataImportMode,
    ): CharacterDataOperationResult = exclusiveOrBusy {
        try {
            repository.importPortableCharacters(characters, mode, clock.millis())
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (error: CharacterDataArchiveException) {
            return@exclusiveOrBusy CharacterDataOperationResult.ArchiveFailure(error)
        } catch (error: Exception) {
            return@exclusiveOrBusy CharacterDataOperationResult.DatabaseFailure(
                error.message ?: error.javaClass.simpleName,
            )
        }
        try {
            reviewRefresh()
            CharacterDataOperationResult.Success
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (error: Exception) {
            CharacterDataOperationResult.SuccessWithReviewRefreshFailure(
                error.message ?: error.javaClass.simpleName,
            )
        }
    }

    override suspend fun resetInternalLibrary(): CharacterDataOperationResult =
        exclusiveOrBusy {
            try {
                workQueue.cancelQueuedWorkAndWait()
                libraryReset.resetWithNewBaseline { cursor ->
                    repository.resetInternalLibrary(cursor)
                }
                CharacterDataOperationResult.Success
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (error: Exception) {
                CharacterDataOperationResult.DatabaseFailure(
                    error.message ?: error.javaClass.simpleName,
                )
            }
        }

    private suspend fun exclusiveOrBusy(
        block: suspend () -> CharacterDataOperationResult,
    ): CharacterDataOperationResult {
        val result = exclusiveLock.tryWithLock {
            if (isExternallyBusy()) CharacterDataOperationResult.Busy else block()
        }
        return result ?: CharacterDataOperationResult.Busy
    }

    private fun exportFileName(): String {
        val date = DateTimeFormatter.ISO_LOCAL_DATE.withZone(zoneId).format(clock.instant())
        return "AnimeKit-캐릭터-데이터-$date.${CharacterDataArchiveContract.FILENAME_EXTENSION}"
    }
}

class WorkManagerAnalysisWorkQueue(
    private val workManager: WorkManager,
) : AnalysisWorkQueue {
    override suspend fun cancelQueuedWorkAndWait() {
        workManager.cancelUniqueWork(ANALYSIS_CHAIN_NAME).await()
        workManager.getWorkInfosForUniqueWorkFlow(ANALYSIS_CHAIN_NAME).first { infos ->
            infos.all { info -> info.state.isFinished }
        }
    }
}
