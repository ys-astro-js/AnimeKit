package com.stratocanvas.animekit.core.database

import androidx.room3.Room
import androidx.sqlite.driver.bundled.BundledSQLiteDriver
import com.stratocanvas.animekit.core.domain.MediaSourceRepository
import com.stratocanvas.animekit.core.domain.MediaStoreQuery
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoLibraryAccess
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.PhotoProcessingState
import com.stratocanvas.animekit.core.domain.SyncCursor
import com.stratocanvas.animekit.core.media.MediaLibraryCoordinator
import java.io.ByteArrayInputStream
import java.io.InputStream
import java.time.Clock
import java.time.Instant
import java.time.ZoneOffset
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class AnimeKitDatabaseTest {
    @get:Rule
    val temporaryFolder = TemporaryFolder()

    private lateinit var database: AnimeKitDatabase
    private lateinit var dao: AnimeKitDao

    @Before
    fun createDatabase() {
        database = Room.inMemoryDatabaseBuilder<AnimeKitDatabase>()
            .setDriver(BundledSQLiteDriver())
            .build()
        dao = database.animeKitDao()
    }

    @After
    fun closeDatabase() {
        database.close()
    }

    @Test
    fun photoFlowAndIdentityLookupsExposeUpserts() = runBlocking {
        val photo = photo(id = "media:external:1", mediaStoreId = 1)

        dao.upsertPhotoEntities(listOf(photo))

        assertEquals(listOf(photo), dao.observePhotos().first())
        assertEquals(photo, dao.findByMediaStoreIdentity("external", 1))
        assertEquals(photo, dao.findByContentUri(photo.contentUri))
    }

    @Test
    fun repeatedPhotoAndCursorUpsertsUpdateExistingRows() = runBlocking {
        val original = photo(id = "media:external:1", mediaStoreId = 1)
        dao.upsertPhotosAndAdvanceCursor(
            photos = listOf(original),
            cursor = SyncCursorEntity(
                timestampMillis = 1_000,
                processedIdsAtTimestamp = setOf(original.id),
            ),
        )
        val updated = original.copy(
            origin = PhotoOrigin.PhotoPicker,
            contentUri = "content://media/picker/0/local/media/1",
        )
        val updatedCursor = SyncCursorEntity(
            timestampMillis = 2_000,
            processedIdsAtTimestamp = setOf(updated.id),
        )

        dao.upsertPhotosAndAdvanceCursor(listOf(updated), updatedCursor)

        assertEquals(updated, dao.findByMediaStoreIdentity("external", 1))
        assertEquals(updatedCursor, dao.syncCursor())
    }

    @Test
    fun photoAndCursorRollbackTogetherWhenUniqueConstraintFails() = runBlocking {
        val original = photo(id = "media:external:1", mediaStoreId = 1)
        val originalCursor = SyncCursorEntity(
            timestampMillis = 1_000,
            processedIdsAtTimestamp = setOf(original.id),
        )
        dao.upsertPhotosAndAdvanceCursor(listOf(original), originalCursor)
        val conflicting = photo(
            id = "media:external:2",
            mediaStoreId = 2,
            contentUri = original.contentUri,
        )

        val failure = runCatching {
            dao.upsertPhotosAndAdvanceCursor(
                photos = listOf(conflicting),
                cursor = SyncCursorEntity(
                    timestampMillis = 2_000,
                    processedIdsAtTimestamp = setOf(conflicting.id),
                ),
            )
        }.exceptionOrNull()

        assertNotNull(failure)
        assertEquals(originalCursor, dao.syncCursor())
        assertNull(dao.findByMediaStoreIdentity("external", 2))
    }

    @Test
    fun analysisReplacementRollsBackDeletedHeadsAndState() = runBlocking {
        val photo = photo(id = "media:external:1", mediaStoreId = 1)
        val originalHead = head(id = "head-1", photoId = photo.id)
        dao.upsertPhotoEntities(listOf(photo))
        dao.replacePhotoAnalysis(photo.id, PhotoProcessingState.Processed, listOf(originalHead))
        val invalidHead = head(
            id = "head-2",
            photoId = photo.id,
            characterId = Long.MAX_VALUE,
        )

        val failure = runCatching {
            dao.replacePhotoAnalysis(
                photo.id,
                PhotoProcessingState.Failed,
                listOf(invalidHead),
            )
        }.exceptionOrNull()

        assertNotNull(failure)
        assertEquals(listOf(originalHead), dao.headsForPhoto(photo.id))
        assertEquals(
            PhotoProcessingState.Processed,
            dao.findByContentUri(photo.contentUri)?.processingState,
        )
    }

    @Test
    fun fileDatabaseRestoresPhotoAndCursorAfterReopen() = runBlocking {
        val databaseFile = temporaryFolder.root.resolve("restore.db")
        val firstDatabase = Room.databaseBuilder<AnimeKitDatabase>(databaseFile.absolutePath)
            .setDriver(BundledSQLiteDriver())
            .build()
        val photo = photo(id = "media:external:9", mediaStoreId = 9)
        val cursor = SyncCursorEntity(
            timestampMillis = 9_000,
            processedIdsAtTimestamp = setOf(photo.id),
        )
        firstDatabase.animeKitDao().upsertPhotosAndAdvanceCursor(listOf(photo), cursor)
        firstDatabase.close()

        val reopenedDatabase = Room.databaseBuilder<AnimeKitDatabase>(databaseFile.absolutePath)
            .setDriver(BundledSQLiteDriver())
            .build()

        assertEquals(listOf(photo), reopenedDatabase.animeKitDao().allPhotos())
        assertEquals(cursor, reopenedDatabase.animeKitDao().syncCursor())
        reopenedDatabase.close()
    }

    @Test
    fun fileDatabaseAndCoordinatorRestoreAllPhotoAccessStates() = runBlocking {
        verifyCoordinatorRestart(
            name = "full",
            source = RestartMediaSource(
                access = PhotoLibraryAccess.Full,
                media = listOf(domainPhoto("full", 11_000)),
            ),
            prepare = { repository ->
                val photo = domainPhoto("full", 11_000)
                repository.upsertPhotosAndAdvanceCursor(
                    photos = listOf(photo),
                    cursor = SyncCursor(11_000, setOf(photo.id)),
                )
            },
            expectedAvailability = PhotoAvailability.Available,
        )
        verifyCoordinatorRestart(
            name = "partial",
            source = RestartMediaSource(
                access = PhotoLibraryAccess.Partial,
                media = listOf(
                    domainPhoto("partial", 1_000).copy(origin = PhotoOrigin.PartialSelection),
                ),
            ),
            expectedAvailability = PhotoAvailability.Available,
        )
        verifyCoordinatorRestart(
            name = "denied",
            source = RestartMediaSource(access = PhotoLibraryAccess.Denied),
            prepare = { repository ->
                repository.upsertPhotos(listOf(domainPhoto("denied", 1_000)))
            },
            expectedAvailability = PhotoAvailability.PermissionRevoked,
        )
        verifyCoordinatorRestart(
            name = "picker-only",
            source = RestartMediaSource(
                access = PhotoLibraryAccess.Denied,
                pickerUri = "content://media/picker/0/cloud.provider/media/picker-only",
            ),
            importPicker = true,
            expectedAvailability = PhotoAvailability.Available,
        )
    }

    private suspend fun verifyCoordinatorRestart(
        name: String,
        source: RestartMediaSource,
        prepare: suspend (RoomAnimeKitRepository) -> Unit = {},
        importPicker: Boolean = false,
        expectedAvailability: PhotoAvailability,
    ) {
        val databaseFile = temporaryFolder.root.resolve("$name.db")
        val firstDatabase = Room.databaseBuilder<AnimeKitDatabase>(databaseFile.absolutePath)
            .setDriver(BundledSQLiteDriver())
            .build()
        val firstRepository = RoomAnimeKitRepository(firstDatabase.animeKitDao())
        prepare(firstRepository)
        val firstCoordinator = MediaLibraryCoordinator(firstRepository, source, RESTART_CLOCK)
        if (importPicker) {
            firstCoordinator.importPickerUris(listOf(requireNotNull(source.pickerUri)))
        } else {
            runCatching { firstCoordinator.refresh() }
                .getOrElse { error -> throw AssertionError("$name refresh failed", error) }
        }
        firstDatabase.close()

        val reopenedDatabase = Room.databaseBuilder<AnimeKitDatabase>(databaseFile.absolutePath)
            .setDriver(BundledSQLiteDriver())
            .build()
        val restoredRepository = RoomAnimeKitRepository(reopenedDatabase.animeKitDao())
        runCatching {
            MediaLibraryCoordinator(restoredRepository, source, RESTART_CLOCK).refresh()
        }.getOrElse { error -> throw AssertionError("$name restart refresh failed", error) }

        val restored = restoredRepository.snapshot().photos.single()
        assertEquals(expectedAvailability, restored.availability)
        reopenedDatabase.close()
    }

    private fun domainPhoto(id: String, dateAddedMillis: Long) = PhotoAsset(
        id = id,
        contentUri = "content://media/external/images/media/$id",
        origin = PhotoOrigin.MediaStore,
        mediaStoreVolume = "external",
        mediaStoreId = id.hashCode().toLong(),
        displayName = "$id.jpg",
        mimeType = "image/jpeg",
        width = 100,
        height = 100,
        sizeBytes = 1_000,
        dateAddedMillis = dateAddedMillis,
        dateModifiedMillis = dateAddedMillis,
    )

    private fun photo(
        id: String,
        mediaStoreId: Long,
        contentUri: String = "content://media/external/images/media/$mediaStoreId",
    ) = PhotoAssetEntity(
        id = id,
        contentUri = contentUri,
        origin = PhotoOrigin.MediaStore,
        mediaStoreVolume = "external",
        mediaStoreId = mediaStoreId,
        displayName = "$mediaStoreId.jpg",
        mimeType = "image/jpeg",
        width = 100,
        height = 100,
        sizeBytes = 1_000,
        dateAddedMillis = 1_000,
        dateModifiedMillis = 1_000,
        processingState = PhotoProcessingState.Pending,
        availability = PhotoAvailability.Available,
    )

    private fun head(
        id: String,
        photoId: String,
        characterId: Long? = null,
    ) = DetectedHeadEntity(
        id = id,
        photoId = photoId,
        characterId = characterId,
        left = 0.1f,
        top = 0.1f,
        right = 0.9f,
        bottom = 0.9f,
        confidence = 0.8f,
        embedding = DatabaseConverters.floatsToBlob(List(768) { 0.5f }),
    )

    private companion object {
        val RESTART_CLOCK: Clock = Clock.fixed(
            Instant.ofEpochMilli(10_000),
            ZoneOffset.UTC,
        )
    }
}

private class RestartMediaSource(
    private val access: PhotoLibraryAccess,
    private val media: List<PhotoAsset> = emptyList(),
    val pickerUri: String? = null,
) : MediaSourceRepository {
    override val changes: Flow<Unit> = emptyFlow()

    override fun currentAccess(): PhotoLibraryAccess = access

    override fun permissionsForFullAccessRequest(): List<String> = emptyList()

    override suspend fun queryMediaStore(query: MediaStoreQuery): List<PhotoAsset> =
        if (query.access == PhotoLibraryAccess.Partial || query.cursor == null) {
            media
        } else {
            val cursor = requireNotNull(query.cursor)
            media.filter { photo ->
                photo.dateAddedMillis > cursor.timestampMillis ||
                    (photo.dateAddedMillis == cursor.timestampMillis &&
                        photo.id !in cursor.processedIdsAtTimestamp)
            }
        }

    override suspend fun resolvePickerUri(contentUri: String): PhotoAsset = PhotoAsset(
        id = "picker:restart",
        contentUri = contentUri,
        origin = PhotoOrigin.PhotoPicker,
        mediaStoreVolume = null,
        mediaStoreId = null,
        displayName = "picker.jpg",
        mimeType = "image/jpeg",
        width = null,
        height = null,
        sizeBytes = null,
        dateAddedMillis = 10_000,
        dateModifiedMillis = null,
    )

    override fun persistPickerUriPermission(contentUri: String): Boolean = true

    override suspend fun availability(photo: PhotoAsset): PhotoAvailability =
        PhotoAvailability.Available

    override fun openOriginal(contentUri: String): InputStream =
        ByteArrayInputStream(contentUri.toByteArray())
}
