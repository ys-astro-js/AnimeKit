package com.stratocanvas.animekit.core.domain

data class MediaDeletionRequest(
    val requestId: String,
    val photoIds: List<String>,
) {
    init {
        require(requestId.isNotBlank()) { "Deletion request ID must not be blank" }
        require(photoIds == photoIds.distinct()) { "Deletion photo IDs must be unique" }
    }
}

sealed interface MediaDeletionOutcome {
    val requestId: String

    data class Approved(
        override val requestId: String,
        val confirmedIds: List<String>,
    ) : MediaDeletionOutcome

    data class Cancelled(
        override val requestId: String,
    ) : MediaDeletionOutcome

    data class PartialSuccess(
        override val requestId: String,
        val confirmedIds: List<String>,
        val remainingIds: List<String>,
    ) : MediaDeletionOutcome

    data class Failed(
        override val requestId: String,
        val confirmedIds: List<String>,
        val failedIds: List<String>,
        val reason: MediaDeletionFailureKind,
    ) : MediaDeletionOutcome
}

enum class MediaDeletionFailureKind {
    EmptyRequest,
    LauncherException,
    RequestUnavailable,
}
