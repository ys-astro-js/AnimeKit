package com.stratocanvas.animekit.core.database

import android.content.Context
import com.stratocanvas.animekit.core.domain.AnimeKitRepository

object AnimeKitStoreFactory {
    private const val STORE_NAME = "animekit"

    fun createRepository(context: Context): AnimeKitRepository {
        val store = MyObjectBox.builder()
            .androidContext(context.applicationContext)
            .name(STORE_NAME)
            .build()
        return ObjectBoxAnimeKitRepository(store)
    }
}
