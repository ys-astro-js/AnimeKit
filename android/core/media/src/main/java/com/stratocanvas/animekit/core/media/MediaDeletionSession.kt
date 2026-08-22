package com.stratocanvas.animekit.core.media

import com.stratocanvas.animekit.core.domain.MediaDeletionFailureKind
import com.stratocanvas.animekit.core.domain.MediaDeletionOutcome
import com.stratocanvas.animekit.core.domain.MediaDeletionRequest
import com.stratocanvas.animekit.core.domain.PhotoAsset

enum class MediaDeletionFailureReason {
    EmptyRequest,
    LauncherException,
    RequestUnavailable,
}

sealed interface MediaDeletionSession {
    data object Idle : MediaDeletionSession

    data class AwaitingApproval(
        val requestId: String,
        val currentBatchIds: List<String>,
        val remainingIds: List<String>,
        val confirmedIds: List<String>,
    ) : MediaDeletionSession

    data class Reconciling(
        val requestId: String,
        val confirmedIds: List<String>,
        val remainingIds: List<String> = emptyList(),
    ) : MediaDeletionSession

    data class Failed(
        val requestId: String,
        val failedIds: List<String>,
        val confirmedIds: List<String>,
        val reason: MediaDeletionFailureReason,
    ) : MediaDeletionSession
}

fun PhotoAsset.hasMediaStoreIdentity(): Boolean =
    mediaStoreVolume != null && mediaStoreId != null

fun List<PhotoAsset>.mediaStoreDeletableIds(): List<String> =
    filter(PhotoAsset::hasMediaStoreIdentity).map(PhotoAsset::id)

object MediaDeletionStateMachine {
    fun start(photoIds: List<String>, requestId: String = DEFAULT_REQUEST_ID): MediaDeletionSession =
        start(MediaDeletionRequest(requestId = requestId, photoIds = photoIds))

    fun start(request: MediaDeletionRequest): MediaDeletionSession {
        val distinctIds = request.photoIds.distinct()
        if (distinctIds.isEmpty()) {
            return MediaDeletionSession.Failed(
                requestId = request.requestId,
                failedIds = emptyList(),
                confirmedIds = emptyList(),
                reason = MediaDeletionFailureReason.EmptyRequest,
            )
        }
        return awaiting(request.requestId, distinctIds, confirmedIds = emptyList())
    }

    fun onApproved(session: MediaDeletionSession.AwaitingApproval): MediaDeletionSession {
        val confirmedIds = session.confirmedIds + session.currentBatchIds
        return if (session.remainingIds.isEmpty()) {
            MediaDeletionSession.Reconciling(session.requestId, confirmedIds)
        } else {
            awaiting(session.requestId, session.remainingIds, confirmedIds)
        }
    }

    fun onCancelled(session: MediaDeletionSession.AwaitingApproval): MediaDeletionSession =
        if (session.confirmedIds.isEmpty()) {
            MediaDeletionSession.Idle
        } else {
            MediaDeletionSession.Reconciling(
                requestId = session.requestId,
                confirmedIds = session.confirmedIds,
                remainingIds = session.currentBatchIds + session.remainingIds,
            )
        }

    fun onLauncherFailure(session: MediaDeletionSession.AwaitingApproval): MediaDeletionSession =
        MediaDeletionSession.Failed(
            requestId = session.requestId,
            failedIds = session.currentBatchIds + session.remainingIds,
            confirmedIds = session.confirmedIds,
            reason = MediaDeletionFailureReason.LauncherException,
        )

    fun onRequestUnavailable(
        session: MediaDeletionSession.AwaitingApproval,
    ): MediaDeletionSession = MediaDeletionSession.Failed(
        requestId = session.requestId,
        failedIds = session.currentBatchIds + session.remainingIds,
        confirmedIds = session.confirmedIds,
        reason = MediaDeletionFailureReason.RequestUnavailable,
    )

    fun onProcessInterrupted(
        session: MediaDeletionSession.AwaitingApproval,
    ): MediaDeletionSession = if (session.confirmedIds.isEmpty()) {
        MediaDeletionSession.Idle
    } else {
        MediaDeletionSession.Reconciling(
            requestId = session.requestId,
            confirmedIds = session.confirmedIds,
            remainingIds = session.currentBatchIds + session.remainingIds,
        )
    }

    fun onReconciled(): MediaDeletionSession = MediaDeletionSession.Idle

    fun outcome(
        requestId: String,
        session: MediaDeletionSession,
    ): MediaDeletionOutcome? = when (session) {
        MediaDeletionSession.Idle -> MediaDeletionOutcome.Cancelled(requestId)
        is MediaDeletionSession.Reconciling -> if (session.remainingIds.isEmpty()) {
            MediaDeletionOutcome.Approved(session.requestId, session.confirmedIds)
        } else {
            MediaDeletionOutcome.PartialSuccess(
                requestId = session.requestId,
                confirmedIds = session.confirmedIds,
                remainingIds = session.remainingIds,
            )
        }
        is MediaDeletionSession.Failed -> MediaDeletionOutcome.Failed(
            requestId = session.requestId,
            confirmedIds = session.confirmedIds,
            failedIds = session.failedIds,
            reason = session.reason.toKind(),
        )
        is MediaDeletionSession.AwaitingApproval -> null
    }

    private fun awaiting(
        requestId: String,
        remainingIds: List<String>,
        confirmedIds: List<String>,
    ): MediaDeletionSession.AwaitingApproval {
        val currentBatchIds = remainingIds.take(MEDIA_STORE_DELETE_REQUEST_MAX_URIS)
        return MediaDeletionSession.AwaitingApproval(
            requestId = requestId,
            currentBatchIds = currentBatchIds,
            remainingIds = remainingIds.drop(currentBatchIds.size),
            confirmedIds = confirmedIds,
        )
    }

    private fun MediaDeletionFailureReason.toKind(): MediaDeletionFailureKind = when (this) {
        MediaDeletionFailureReason.EmptyRequest -> MediaDeletionFailureKind.EmptyRequest
        MediaDeletionFailureReason.LauncherException -> MediaDeletionFailureKind.LauncherException
        MediaDeletionFailureReason.RequestUnavailable -> MediaDeletionFailureKind.RequestUnavailable
    }

    private const val DEFAULT_REQUEST_ID = "legacy"
}
