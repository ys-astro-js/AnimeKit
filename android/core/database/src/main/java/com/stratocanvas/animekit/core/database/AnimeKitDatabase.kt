package com.stratocanvas.animekit.core.database

import android.content.Context
import androidx.room3.Database
import androidx.room3.Room
import androidx.room3.RoomDatabase
import androidx.room3.ColumnTypeConverters
import androidx.sqlite.driver.bundled.BundledSQLiteDriver
import com.stratocanvas.animekit.core.domain.AnimeKitRepository

@Database(
    entities = [
        PhotoAssetEntity::class,
        DetectedHeadEntity::class,
        CharacterEntity::class,
        SyncCursorEntity::class,
        DuplicateHashEntity::class,
        DuplicateGroupEntity::class,
        ManagedAlbumCopyEntity::class,
        AnalysisRunEntity::class,
        GallerySyncOutboxEntity::class,
    ],
    version = 1,
    exportSchema = true,
)
@ColumnTypeConverters(DatabaseConverters::class)
internal abstract class AnimeKitDatabase : RoomDatabase() {
    abstract fun animeKitDao(): AnimeKitDao
}

object AnimeKitDatabaseFactory {
    private const val DATABASE_NAME = "animekit.db"

    fun createRepository(context: Context): AnimeKitRepository {
        val database = Room.databaseBuilder(
            context.applicationContext,
            AnimeKitDatabase::class.java,
            DATABASE_NAME,
        )
            .setDriver(BundledSQLiteDriver())
            .build()
        return RoomAnimeKitRepository(database.animeKitDao())
    }
}
