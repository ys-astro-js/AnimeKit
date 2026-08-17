package com.stratocanvas.animekit.core.media

import com.stratocanvas.animekit.core.domain.PhotoAsset

enum class MediaDeletionFailureReason {
    EmptyRequest,
    LauncherException,
    RequestUnavailable,
}

sealed interface MediaDeletionSession {
    data object Idle : MediaDeletionSession

    data class AwaitingApproval(
        val currentBatchIds: List<String>,
        val remainingIds: List<String>,
        val confirmedIds: List<String>,
    ) : MediaDeletionSession

    data class Reconciling(val confirmedIds: List<String>) : MediaDeletionSession

    data class Failed(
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
    fun start(photoIds: List<String>): MediaDeletionSession {
        val distinctIds = photoIds.distinct()
        if (distinctIds.isEmpty()) {
            return MediaDeletionSession.Failed(
                failedIds = emptyList(),
                confirmedIds = emptyList(),
                reason = MediaDeletionFailureReason.EmptyRequest,
            )
        }
        return awaiting(distinctIds, confirmedIds = emptyList())
    }

    fun onApproved(session: MediaDeletionSession.AwaitingApproval): MediaDeletionSession {
        val confirmedIds = session.confirmedIds + session.currentBatchIds
        return if (session.remainingIds.isEmpty()) {
            MediaDeletionSession.Reconciling(confirmedIds)
        } else {
            awaiting(session.remainingIds, confirmedIds)
        }
    }

    fun onCancelled(session: MediaDeletionSession.AwaitingApproval): MediaDeletionSession =
        if (session.confirmedIds.isEmpty()) {
            MediaDeletionSession.Idle
        } else {
            MediaDeletionSession.Reconciling(session.confirmedIds)
        }

    fun onLauncherFailure(session: MediaDeletionSession.AwaitingApproval): MediaDeletionSession =
        MediaDeletionSession.Failed(
            failedIds = session.currentBatchIds + session.remainingIds,
            confirmedIds = session.confirmedIds,
            reason = MediaDeletionFailureReason.LauncherException,
        )

    fun onRequestUnavailable(
        session: MediaDeletionSession.AwaitingApproval,
    ): MediaDeletionSession = MediaDeletionSession.Failed(
        failedIds = session.currentBatchIds + session.remainingIds,
        confirmedIds = session.confirmedIds,
        reason = MediaDeletionFailureReason.RequestUnavailable,
    )

    fun onProcessInterrupted(
        session: MediaDeletionSession.AwaitingApproval,
    ): MediaDeletionSession = if (session.confirmedIds.isEmpty()) {
        MediaDeletionSession.Idle
    } else {
        MediaDeletionSession.Reconciling(session.confirmedIds)
    }

    fun onReconciled(): MediaDeletionSession = MediaDeletionSession.Idle

    private fun awaiting(
        remainingIds: List<String>,
        confirmedIds: List<String>,
    ): MediaDeletionSession.AwaitingApproval {
        val currentBatchIds = remainingIds.take(MEDIA_STORE_DELETE_REQUEST_MAX_URIS)
        return MediaDeletionSession.AwaitingApproval(
            currentBatchIds = currentBatchIds,
            remainingIds = remainingIds.drop(currentBatchIds.size),
            confirmedIds = confirmedIds,
        )
    }
}
