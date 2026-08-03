package com.stratocanvas.animekit

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        setContent {
            AnimeKitApp(
                appContainer = (application as AnimeKitApplication).container,
            )
        }
    }

    override fun onResume() {
        super.onResume()
        (application as AnimeKitApplication).container.mediaLibraryCoordinator.requestRefresh()
    }
}
