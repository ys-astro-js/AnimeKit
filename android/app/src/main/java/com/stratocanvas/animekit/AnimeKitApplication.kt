package com.stratocanvas.animekit

import android.app.Application

class AnimeKitApplication : Application() {
    val container: AppContainer by lazy { DefaultAppContainer() }
}
