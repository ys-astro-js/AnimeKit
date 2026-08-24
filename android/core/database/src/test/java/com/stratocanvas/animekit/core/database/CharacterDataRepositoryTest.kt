package com.stratocanvas.animekit.core.database

import com.stratocanvas.animekit.core.domain.CharacterDataImportMode
import com.stratocanvas.animekit.core.domain.DetectedHead
import com.stratocanvas.animekit.core.domain.DuplicateFingerprint
import com.stratocanvas.animekit.core.domain.DuplicateGroupReplacement
import com.stratocanvas.animekit.core.domain.DuplicateHashRecord
import com.stratocanvas.animekit.core.domain.DuplicateScanContract
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.PhotoProcessingState
import com.stratocanvas.animekit.core.domain.PortableCharacter
import com.stratocanvas.animekit.core.domain.SyncCursor
import io.objectbox.BoxStore
import java.io.File
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class CharacterDataRepositoryTest {
    @get:Rule
    val temporaryFolder = TemporaryFolder()

    private lateinit var storeDirectory: File
    private lateinit var store: BoxStore
    private lateinit var repository: ObjectBoxAnimeKitRepository

    @Before
    fun createStore() {
        storeDirectory = temporaryFolder.newFolder("character-data")
        store = openStore(storeDirectory)
        repository = ObjectBoxAnimeKitRepository(store)
    }

    @After
    fun closeStore() {
        store.close()
    }

    @Test
    fun mergeKeepsExistingCharacterAndAddsNewName() = runBlocking {
        val existingEmbedding = embedding(0)
        val existingId = store.boxFor(CharacterEntity::class.java).put(
            character("Existing", existingEmbedding),
        )
        repository.importPortableCharacters(
            listOf(
                PortableCharacter("existing", embedding(1).toList()),
                PortableCharacter("New", embedding(2).toList()),
            ),
            CharacterDataImportMode.Merge,
            timestampMillis = 50,
        )
        val characters = repository.exportPortableCharacters()
        assertEquals(setOf("Existing", "New"), characters.map { it.name }.toSet())
        val kept = store.boxFor(CharacterEntity::class.java).get(existingId)
        assertEquals(existingId, kept.id)
        assertTrue(kept.mergedEmbedding!!.contentEquals(existingEmbedding))
    }

    @Test
    fun replaceUnassignsHeadsAndReplacesCharacters() = runBlocking {
        val photo = photo("asset", 1)
        val other = photo("other", 2)
        repository.upsertPhotos(listOf(photo, other))
        val characterId = store.boxFor(CharacterEntity::class.java).put(character("Existing", embedding(0)))
        repository.replacePhotoAnalysis(
            photoId = photo.id,
            processingState = PhotoProcessingState.Processed,
            heads = listOf(head("head-1", photo.id, characterId, "group-1")),
        )
        repository.initializeSyncCursor(SyncCursor(1_000, setOf(photo.id)))
        repository.saveDuplicateHashes(listOf(duplicateHash(photo), duplicateHash(other)))
        repository.replaceDuplicateGroups(listOf(duplicateGroup(listOf(photo, other))))

        repository.importPortableCharacters(
            listOf(PortableCharacter("Imported", embedding(1).toList())),
            CharacterDataImportMode.Replace,
            timestampMillis = 80,
        )

        val exported = repository.exportPortableCharacters()
        assertEquals(listOf("Imported"), exported.map { it.name })
        val storedHead = repository.headsByIds(setOf("head-1")).single()
        assertNull(storedHead.characterId)
        assertNull(storedHead.unresolvedGroupId)
        assertEquals(setOf(photo.id, other.id), repository.snapshot().photos.map(PhotoAsset::id).toSet())
        assertEquals(1_000L, repository.snapshot().syncCursor?.timestampMillis)
        assertTrue(store.boxFor(UnresolvedGroupEntity::class.java).all.isEmpty())
        assertEquals(2, store.boxFor(DuplicateHashEntity::class.java).count())
        assertTrue(store.boxFor(DuplicateGroupEntity::class.java).all.isNotEmpty())
    }

    @Test
    fun failedTransactionLeavesEveryBoxUnchanged() = runBlocking {
        val characterId = store.boxFor(CharacterEntity::class.java).put(character("Existing", embedding(0)))
        val before = boxCounts()
        runCatching {
            repository.importPortableCharacters(
                listOf(PortableCharacter("Broken", List(8) { 0f })),
                CharacterDataImportMode.Replace,
                timestampMillis = 10,
            )
        }
        assertEquals(before, boxCounts())
        assertEquals(characterId, store.boxFor(CharacterEntity::class.java).all.single().id)
    }

    @Test
    fun resetClearsLibraryAndSurvivesStoreRestart() = runBlocking {
        val photo = photo("asset", 2)
        val other = photo("other", 3)
        repository.upsertPhotos(listOf(photo, other))
        val characterId = store.boxFor(CharacterEntity::class.java).put(character("Hero", embedding(0)))
        repository.replacePhotoAnalysis(
            photoId = photo.id,
            processingState = PhotoProcessingState.Processed,
            heads = listOf(head("head-1", photo.id, characterId)),
        )
        repository.initializeSyncCursor(SyncCursor(500, setOf(photo.id)))
        repository.saveDuplicateHashes(listOf(duplicateHash(photo), duplicateHash(other)))
        repository.replaceDuplicateGroups(listOf(duplicateGroup(listOf(photo, other))))

        val baseline = SyncCursor(9_000, emptySet())
        repository.resetInternalLibrary(baseline)
        store.close()
        store = openStore(storeDirectory)
        repository = ObjectBoxAnimeKitRepository(store)

        val snapshot = repository.snapshot()
        assertEquals(emptyList<PhotoAsset>(), snapshot.photos)
        assertEquals(baseline, snapshot.syncCursor)
        assertTrue(repository.exportPortableCharacters().isEmpty())
        assertTrue(store.boxFor(DetectedHeadEntity::class.java).all.isEmpty())
        assertTrue(store.boxFor(CharacterEntity::class.java).all.isEmpty())
        assertTrue(store.boxFor(AnalysisRunEntity::class.java).all.isEmpty())
        assertTrue(store.boxFor(DuplicateHashEntity::class.java).all.isEmpty())
        assertTrue(store.boxFor(DuplicateGroupEntity::class.java).all.isEmpty())
        assertTrue(store.boxFor(DuplicateScanStateEntity::class.java).all.isEmpty())
        assertTrue(store.boxFor(UnresolvedGroupEntity::class.java).all.isEmpty())
    }

    private fun boxCounts(): List<Long> = listOf(
        store.boxFor(PhotoAssetEntity::class.java).count(),
        store.boxFor(DetectedHeadEntity::class.java).count(),
        store.boxFor(CharacterEntity::class.java).count(),
        store.boxFor(SyncCursorEntity::class.java).count(),
        store.boxFor(AnalysisRunEntity::class.java).count(),
        store.boxFor(DuplicateHashEntity::class.java).count(),
        store.boxFor(DuplicateGroupEntity::class.java).count(),
        store.boxFor(DuplicateScanStateEntity::class.java).count(),
        store.boxFor(UnresolvedGroupEntity::class.java).count(),
    )

    private fun openStore(directory: File): BoxStore = MyObjectBox.builder()
        .directory(directory)
        .build()

    private fun photo(id: String, mediaStoreId: Long) = PhotoAsset(
        id = id,
        contentUri = "content://media/external/images/media/$mediaStoreId",
        origin = PhotoOrigin.MediaStore,
        mediaStoreVolume = "external",
        mediaStoreId = mediaStoreId,
        displayName = "$id.jpg",
        mimeType = "image/jpeg",
        width = 100,
        height = 100,
        sizeBytes = 1_000,
        dateAddedMillis = 1_000,
        dateModifiedMillis = 1_000,
    )

    private fun head(
        id: String,
        photoId: String,
        characterId: Long? = null,
        unresolvedGroupId: String? = null,
    ) = DetectedHead(
        id = id,
        photoId = photoId,
        characterId = characterId,
        left = 0.1f,
        top = 0.1f,
        right = 0.9f,
        bottom = 0.9f,
        confidence = 0.8f,
        embedding = List(EMBEDDING_DIMENSION) { 0.5f },
        unresolvedGroupId = unresolvedGroupId,
    )

    private fun character(label: String, embedding: FloatArray) = CharacterEntity(
        label = label,
        normalizedName = label.lowercase(),
        representativeAssetIdentifier = "photo-$label",
        representativeHeadUuid = "head-$label",
        mergedEmbedding = embedding,
    )

    private fun embedding(seed: Int) = FloatArray(EMBEDDING_DIMENSION) { index ->
        if (index == seed) 1f else 0f
    }

    private fun duplicateHash(photo: PhotoAsset) = DuplicateHashRecord(
        photoId = photo.id,
        fingerprint = DuplicateFingerprint(0L, 0L, 0L, 0L),
        quality = 100,
        hashPipelineVersion = DuplicateScanContract.HASH_PIPELINE_VERSION,
        sourceModifiedMillis = photo.dateModifiedMillis,
    )

    private fun duplicateGroup(photos: List<PhotoAsset>) = DuplicateGroupReplacement(
        id = photos.map(PhotoAsset::id).joinToString("|"),
        photoIds = photos.map(PhotoAsset::id),
        recommendedKeeperId = photos.first().id,
        minimumSimilarity = 1f,
        groupingVersion = DuplicateScanContract.PERSISTENCE_VERSION,
        groupPosition = 0,
    )
}
