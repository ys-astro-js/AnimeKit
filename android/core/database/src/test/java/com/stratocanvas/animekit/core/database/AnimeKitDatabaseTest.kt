package com.stratocanvas.animekit.core.database

import androidx.room3.Room
import androidx.sqlite.driver.bundled.BundledSQLiteDriver
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.PhotoProcessingState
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
}
