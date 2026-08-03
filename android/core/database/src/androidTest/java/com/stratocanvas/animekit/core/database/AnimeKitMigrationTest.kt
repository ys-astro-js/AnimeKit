package com.stratocanvas.animekit.core.database

import androidx.room3.testing.MigrationTestHelper
import androidx.sqlite.driver.bundled.BundledSQLiteDriver
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertNotNull
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class AnimeKitMigrationTest {
    @Test
    fun versionOneSchemaCanBeCreatedAndValidated() = runBlocking {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val databaseFile = File(instrumentation.targetContext.cacheDir, "migration-v1.db")
        check(!databaseFile.exists() || databaseFile.delete())
        val helper = MigrationTestHelper(
            instrumentation = instrumentation,
            file = databaseFile,
            driver = BundledSQLiteDriver(),
            databaseClass = AnimeKitDatabase::class,
        )

        helper.createDatabase(1).close()
        val validated = helper.runMigrationsAndValidate(1)

        assertNotNull(validated)
        validated.close()
    }
}
