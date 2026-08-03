package com.stratocanvas.animekit

import com.stratocanvas.animekit.navigation.AlbumsRoute
import com.stratocanvas.animekit.navigation.MainRoute
import com.stratocanvas.animekit.navigation.ModalRoute
import com.stratocanvas.animekit.navigation.NoModalRoute

interface AppContainer {
    val initialMainBackStack: List<MainRoute>
    val initialModalBackStack: List<ModalRoute>
}

class DefaultAppContainer : AppContainer {
    override val initialMainBackStack: List<MainRoute> = listOf(AlbumsRoute)
    override val initialModalBackStack: List<ModalRoute> = listOf(NoModalRoute)
}
