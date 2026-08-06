package com.stratocanvas.animekit.core.database

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertNotNull
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class ObjectBoxSchemaTest {
    @Test
    fun generatedSchemaOpensEveryAnimeKitEntity() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val store = MyObjectBox.builder()
            .androidContext(context)
            .inMemory("objectbox-schema-${System.nanoTime()}")
            .build()

        try {
            assertNotNull(store.boxFor(PhotoAssetEntity::class.java))
            assertNotNull(store.boxFor(DetectedHeadEntity::class.java))
            assertNotNull(store.boxFor(CharacterEntity::class.java))
            assertNotNull(store.boxFor(SyncCursorEntity::class.java))
            assertNotNull(store.boxFor(DuplicateHashEntity::class.java))
            assertNotNull(store.boxFor(DuplicateGroupEntity::class.java))
            assertNotNull(store.boxFor(AnalysisRunEntity::class.java))
            assertNotNull(store.boxFor(UnresolvedGroupEntity::class.java))
        } finally {
            store.close()
        }
    }
}
