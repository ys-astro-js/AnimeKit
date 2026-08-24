package com.stratocanvas.animekit.core.analysis

import com.stratocanvas.animekit.core.domain.AnalysisWorkQueue
import com.stratocanvas.animekit.core.domain.CharacterDataArchiveCodec
import com.stratocanvas.animekit.core.domain.CharacterDataArchiveContract
import com.stratocanvas.animekit.core.domain.CharacterDataArchiveException
import com.stratocanvas.animekit.core.domain.CharacterDataImportMode
import com.stratocanvas.animekit.core.domain.CharacterDataOperationResult
import com.stratocanvas.animekit.core.domain.CharacterDataRepository
import com.stratocanvas.animekit.core.domain.ExclusiveOperationLock
import com.stratocanvas.animekit.core.domain.LibraryResetHost
import com.stratocanvas.animekit.core.domain.PortableCharacter
import com.stratocanvas.animekit.core.domain.SyncCursor
import java.time.Clock
import java.time.Instant
import java.time.ZoneOffset
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class CharacterDataCoordinatorTest {
    @Test
    fun returnsBusyWhenExternallyBusy() = runBlocking {
        val result = coordinator(isExternallyBusy = { true }).exportArchive()
        assertEquals(CharacterDataOperationResult.Busy, result)
    }

    @Test
    fun returnsBusyWhenExclusiveLockIsHeld() = runBlocking {
        val lock = ExclusiveOperationLock()
        lock.withLock {
            val result = coordinator(lock = lock).exportArchive()
            assertEquals(CharacterDataOperationResult.Busy, result)
        }
    }

    @Test
    fun exportFailureIsNotSuccess() = runBlocking {
        val result = coordinator(
            repository = FakeCharacterDataRepository(
                exportError = CharacterDataArchiveException.InvalidExportEmbedding("Hero"),
            ),
        ).exportArchive()
        assertTrue(result is CharacterDataOperationResult.ArchiveFailure)
    }

    @Test
    fun reviewRefreshFailureIsPartialSuccess() = runBlocking {
        val result = coordinator(
            repository = FakeCharacterDataRepository(characters = listOf(character("Hero"))),
            reviewRefresh = { error("refresh failed") },
        ).importArchive(listOf(character("Hero")), CharacterDataImportMode.Merge)
        assertTrue(result is CharacterDataOperationResult.SuccessWithReviewRefreshFailure)
    }

    @Test
    fun importDatabaseFailureIsNotSuccess() = runBlocking {
        val result = coordinator(
            repository = FakeCharacterDataRepository(importError = IllegalStateException("db")),
        ).importArchive(listOf(character("Hero")), CharacterDataImportMode.Replace)
        val failure = result as CharacterDataOperationResult.DatabaseFailure
        assertEquals("db", failure.message)
    }

    @Test
    fun resetFailureIsNotSuccess() = runBlocking {
        val result = coordinator(
            libraryReset = LibraryResetHost { error("reset failed") },
        ).resetInternalLibrary()
        assertTrue(result is CharacterDataOperationResult.DatabaseFailure)
    }

    @Test
    fun exportUsesDeterministicFilename() = runBlocking {
        val exported = coordinator(
            repository = FakeCharacterDataRepository(characters = listOf(character("Hero"))),
        ).exportArchive() as CharacterDataOperationResult.Exported
        assertEquals(
            "AnimeKit-캐릭터-데이터-2026-08-24.${CharacterDataArchiveContract.FILENAME_EXTENSION}",
            exported.fileName,
        )
        assertEquals(
            listOf(character("Hero")),
            CharacterDataArchiveCodec.decode(exported.bytes, MODEL),
        )
    }

    private fun coordinator(
        repository: CharacterDataRepository = FakeCharacterDataRepository(),
        lock: ExclusiveOperationLock = ExclusiveOperationLock(),
        isExternallyBusy: suspend () -> Boolean = { false },
        libraryReset: LibraryResetHost = LibraryResetHost { reset ->
            reset(SyncCursor(0, emptySet()))
        },
        workQueue: AnalysisWorkQueue = AnalysisWorkQueue {},
        reviewRefresh: suspend () -> Unit = {},
    ) = CharacterDataCoordinator(
        repository = repository,
        exclusiveLock = lock,
        isExternallyBusy = isExternallyBusy,
        busy = MutableStateFlow(false),
        libraryReset = libraryReset,
        workQueue = workQueue,
        reviewRefresh = reviewRefresh,
        embeddingModelVersion = MODEL,
        clock = Clock.fixed(Instant.parse("2026-08-24T12:00:00Z"), ZoneOffset.UTC),
        zoneId = ZoneOffset.UTC,
    )

    private fun character(name: String) = PortableCharacter(
        name = name,
        mergedEmbedding = List(CharacterDataArchiveContract.EMBEDDING_DIMENSIONS) { index ->
            if (index == 0) 1f else 0f
        },
    )

    private companion object {
        const val MODEL = "eb2acdd29af1703388d3d0c04221add322bc9110/ccip-caformer-24-randaug-pruned"
    }
}

private class FakeCharacterDataRepository(
    var characters: List<PortableCharacter> = emptyList(),
    var exportError: Throwable? = null,
    var importError: Throwable? = null,
) : CharacterDataRepository {
    override suspend fun exportPortableCharacters(): List<PortableCharacter> {
        exportError?.let { throw it }
        return characters
    }

    override suspend fun importPortableCharacters(
        characters: List<PortableCharacter>,
        mode: CharacterDataImportMode,
        timestampMillis: Long,
    ) {
        importError?.let { throw it }
        this.characters = characters
    }

    override suspend fun resetInternalLibrary(cursor: SyncCursor) {
        characters = emptyList()
    }
}
