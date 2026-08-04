package com.stratocanvas.animekit

import android.content.Context
import com.stratocanvas.animekit.core.database.AnimeKitStoreFactory
import com.stratocanvas.animekit.core.domain.AnimeKitRepository
import com.stratocanvas.animekit.core.domain.MediaSourceRepository
import com.stratocanvas.animekit.core.media.AndroidMediaSourceRepository
import com.stratocanvas.animekit.core.media.MediaLibraryCoordinator
import com.stratocanvas.animekit.core.ml.AndroidInferenceEngine
import com.stratocanvas.animekit.core.ml.InferenceEngine
import com.stratocanvas.animekit.navigation.AlbumsRoute
import com.stratocanvas.animekit.navigation.AnimeKitRoute

interface AppContainer {
    val initialBackStack: List<AnimeKitRoute>
    val repository: AnimeKitRepository
    val mediaSourceRepository: MediaSourceRepository
    val mediaLibraryCoordinator: MediaLibraryCoordinator
    val inferenceEngine: InferenceEngine
}

class DefaultAppContainer(context: Context) : AppContainer {
    override val initialBackStack: List<AnimeKitRoute> = listOf(AlbumsRoute)
    override val repository: AnimeKitRepository =
        AnimeKitStoreFactory.createRepository(context.applicationContext)
    override val mediaSourceRepository: MediaSourceRepository =
        AndroidMediaSourceRepository(context.applicationContext)
    override val mediaLibraryCoordinator = MediaLibraryCoordinator(
        repository = repository,
        mediaSource = mediaSourceRepository,
    )
    override val inferenceEngine: InferenceEngine by lazy {
        AndroidInferenceEngine(context.applicationContext)
    }
}
