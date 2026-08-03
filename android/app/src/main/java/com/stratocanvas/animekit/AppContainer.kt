package com.stratocanvas.animekit

import com.stratocanvas.animekit.navigation.AlbumsRoute
import com.stratocanvas.animekit.navigation.AnimeKitRoute

interface AppContainer {
    val initialBackStack: List<AnimeKitRoute>
}

class DefaultAppContainer : AppContainer {
    override val initialBackStack: List<AnimeKitRoute> = listOf(AlbumsRoute)
}
