package com.stratocanvas.animekit

import android.content.Context
import androidx.work.ListenableWorker
import androidx.work.WorkerFactory
import androidx.work.WorkerParameters
import com.stratocanvas.animekit.core.analysis.AnalysisCoordinator
import com.stratocanvas.animekit.core.analysis.AnalysisForegroundNotifier
import com.stratocanvas.animekit.core.analysis.AnalysisWorker
import com.stratocanvas.animekit.core.analysis.DuplicateScanProcessor
import com.stratocanvas.animekit.core.analysis.DuplicateScanWorker
import com.stratocanvas.animekit.core.analysis.PeriodicAnalysisTriggerWorker
import com.stratocanvas.animekit.core.analysis.PhotoAnalysisProcessor
import com.stratocanvas.animekit.core.domain.AnalysisRepository
import com.stratocanvas.animekit.core.media.MediaLibraryCoordinator

internal class AnimeKitWorkerFactory(
    private val repository: AnalysisRepository,
    private val processor: () -> PhotoAnalysisProcessor,
    private val duplicateScanProcessor: () -> DuplicateScanProcessor,
    private val mediaLibraryCoordinator: MediaLibraryCoordinator,
    private val analysisCoordinator: () -> AnalysisCoordinator,
) : WorkerFactory() {
    override fun createWorker(
        appContext: Context,
        workerClassName: String,
        workerParameters: WorkerParameters,
    ): ListenableWorker? = when (workerClassName) {
        AnalysisWorker::class.java.name -> AnalysisWorker(
            appContext,
            workerParameters,
            processor(),
            repository,
            AnalysisForegroundNotifier(appContext),
        )
        DuplicateScanWorker::class.java.name -> DuplicateScanWorker(
            appContext,
            workerParameters,
            duplicateScanProcessor(),
        )
        PeriodicAnalysisTriggerWorker::class.java.name -> PeriodicAnalysisTriggerWorker(
            appContext,
            workerParameters,
            refreshMedia = { mediaLibraryCoordinator.refresh(notifyCompletion = false) },
            analysisCoordinator = analysisCoordinator(),
        )
        else -> null
    }
}
