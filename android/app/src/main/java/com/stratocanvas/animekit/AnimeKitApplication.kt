package com.stratocanvas.animekit

import android.app.Application
import androidx.work.Configuration
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.launch

class AnimeKitApplication : Application(), Configuration.Provider {
    private val applicationScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    val container: AppContainer by lazy { DefaultAppContainer(this) }
    override val workManagerConfiguration: Configuration
        get() = Configuration.Builder()
            .setWorkerFactory(container.workerFactory)
            .build()

    override fun onCreate() {
        super.onCreate()
        applicationScope.launch(start = CoroutineStart.UNDISPATCHED) {
            container.mediaLibraryCoordinator.syncCompletions.collect {
                container.analysisCoordinator.requestAnalysis()
            }
        }
        container.mediaLibraryCoordinator.start(applicationScope)
        container.analysisCoordinator.registerDailyAnalysis()
    }
}
