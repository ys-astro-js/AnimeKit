package com.stratocanvas.animekit.core.analysis

import android.annotation.SuppressLint
import android.app.ForegroundServiceStartNotAllowedException
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.os.Build
import android.util.Log
import androidx.work.CoroutineWorker
import androidx.work.ForegroundInfo
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import com.stratocanvas.animekit.core.domain.AnalysisRepository
import com.stratocanvas.animekit.core.domain.AnalysisRun
import java.time.Clock

class AnalysisWorker(
    appContext: Context,
    workerParameters: WorkerParameters,
    private val processor: PhotoAnalysisProcessor,
    private val repository: AnalysisRepository,
    private val notifier: AnalysisForegroundNotifier,
    private val clock: Clock = Clock.systemUTC(),
) : CoroutineWorker(appContext, workerParameters) {
    private val foregroundProgressUpdater = ForegroundProgressUpdater(
        promote = { completed, total ->
            setForeground(notifier.create(id, completed, total))
        },
        isStartNotAllowed = { error ->
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                error is ForegroundServiceStartNotAllowedException
        },
        onStartNotAllowed = { error ->
            Log.w(
                TAG,
                "Foreground promotion was denied; continuing as a regular WorkManager job",
                error,
            )
        },
    )

    override suspend fun getForegroundInfo(): ForegroundInfo = notifier.create(id, 0, 0)

    override suspend fun doWork(): Result {
        val runId = inputData.getString(RUN_ID_KEY) ?: return Result.failure()
        foregroundProgressUpdater.update(0, 0)
        return when (val outcome = processor.process(runId, ::reportProgress)) {
            is AnalysisProcessorOutcome.Completed -> Result.success()
            is AnalysisProcessorOutcome.PermanentFailure -> {
                recordFailureIfRunExists(runId) {
                    repository.failRun(
                        runId,
                        outcome.kind,
                        outcome.message,
                        clock.millis(),
                    )
                }
                Result.failure()
            }
            is AnalysisProcessorOutcome.RetryableFailure -> {
                if (runAttemptCount + 1 >= MAX_ATTEMPTS) {
                    recordFailureIfRunExists(runId) {
                        repository.failRun(
                            runId,
                            outcome.kind,
                            outcome.message,
                            clock.millis(),
                        )
                    }
                    Result.failure()
                } else {
                    recordFailureIfRunExists(runId) {
                        repository.markRunRetrying(runId, outcome.kind, outcome.message)
                    }
                    Result.retry()
                }
            }
        }
    }

    private suspend fun recordFailureIfRunExists(
        runId: String,
        recordFailure: suspend () -> Unit,
    ) = recordAnalysisRunFailureIfPresent(
        loadRun = { repository.run(runId) },
        recordFailure = recordFailure,
    )

    private suspend fun reportProgress(run: AnalysisRun) {
        val completed = run.succeededPhotos + run.failedPhotos
        setProgress(workDataOf(PROCESSED_KEY to completed, TOTAL_KEY to run.totalPhotos))
        foregroundProgressUpdater.update(completed, run.totalPhotos)
    }

    companion object {
        const val RUN_ID_KEY = "analysis_run_id"
        const val PROCESSED_KEY = "processed_photos"
        const val TOTAL_KEY = "total_photos"
        private const val MAX_ATTEMPTS = 5
        private const val TAG = "AnalysisWorker"
    }
}

internal class ForegroundProgressUpdater(
    private val promote: suspend (completed: Int, total: Int) -> Unit,
    private val isStartNotAllowed: (IllegalStateException) -> Boolean,
    private val onStartNotAllowed: (IllegalStateException) -> Unit,
) {
    private var promotionAllowed = true

    suspend fun update(completed: Int, total: Int) {
        if (!promotionAllowed) return
        try {
            promote(completed, total)
        } catch (error: IllegalStateException) {
            if (!isStartNotAllowed(error)) throw error
            promotionAllowed = false
            onStartNotAllowed(error)
        }
    }
}

class AnalysisForegroundNotifier(private val context: Context) {
    fun create(workId: java.util.UUID, completed: Int, total: Int): ForegroundInfo {
        createChannel()
        val cancelIntent = WorkManager.getInstance(context).createCancelPendingIntent(workId)
        val action = Notification.Action.Builder(
            Icon.createWithResource(context, R.drawable.ic_analysis_notification),
            context.getString(R.string.analysis_notification_cancel),
            cancelIntent,
        ).build()
        val notification = Notification.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_analysis_notification)
            .setContentTitle(context.getString(R.string.analysis_notification_title))
            .setContentText(
                context.getString(R.string.analysis_notification_progress, completed, total),
            )
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .addAction(action)
            .build()
        return ForegroundInfo(
            NOTIFICATION_ID,
            notification,
            analysisForegroundServiceType(Build.VERSION.SDK_INT),
        )
    }

    private fun createChannel() {
        val manager = context.getSystemService(Service.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(CHANNEL_ID) == null) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    context.getString(R.string.analysis_notification_channel),
                    NotificationManager.IMPORTANCE_LOW,
                ),
            )
        }
    }

    private companion object {
        const val CHANNEL_ID = "analysis"
        const val NOTIFICATION_ID = 4_001
    }
}

internal suspend fun recordAnalysisRunFailureIfPresent(
    loadRun: suspend () -> AnalysisRun?,
    recordFailure: suspend () -> Unit,
) {
    if (loadRun() != null) recordFailure()
}

@SuppressLint("InlinedApi")
internal fun analysisForegroundServiceType(sdkInt: Int): Int =
    if (sdkInt >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
        ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROCESSING
    } else {
        ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
    }
