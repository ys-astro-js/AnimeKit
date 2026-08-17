package com.stratocanvas.animekit.core.media

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class MediaDeletionStateMachineTest {
    @Test
    fun emptyRequestFailsWithoutConfirmedIds() {
        val session = MediaDeletionStateMachine.start(emptyList())

        assertEquals(
            MediaDeletionSession.Failed(
                failedIds = emptyList(),
                confirmedIds = emptyList(),
                reason = MediaDeletionFailureReason.EmptyRequest,
            ),
            session,
        )
    }

    @Test
    fun approvalCompletesASingleBatch() {
        val awaiting = MediaDeletionStateMachine.start(listOf("a", "b"))
            as MediaDeletionSession.AwaitingApproval

        assertEquals(listOf("a", "b"), awaiting.currentBatchIds)
        assertTrue(awaiting.remainingIds.isEmpty())
        assertEquals(
            MediaDeletionSession.Reconciling(listOf("a", "b")),
            MediaDeletionStateMachine.onApproved(awaiting),
        )
    }

    @Test
    fun firstBatchApprovalThenSecondBatchCancelKeepsOnlyConfirmedIds() {
        val ids = List(MEDIA_STORE_DELETE_REQUEST_MAX_URIS + 1) { index -> "photo-$index" }
        val first = MediaDeletionStateMachine.start(ids) as MediaDeletionSession.AwaitingApproval
        assertEquals(MEDIA_STORE_DELETE_REQUEST_MAX_URIS, first.currentBatchIds.size)
        assertEquals(listOf("photo-$MEDIA_STORE_DELETE_REQUEST_MAX_URIS"), first.remainingIds)

        val second = MediaDeletionStateMachine.onApproved(first)
            as MediaDeletionSession.AwaitingApproval
        assertEquals(listOf("photo-$MEDIA_STORE_DELETE_REQUEST_MAX_URIS"), second.currentBatchIds)
        assertEquals(first.currentBatchIds, second.confirmedIds)

        assertEquals(
            MediaDeletionSession.Reconciling(first.currentBatchIds),
            MediaDeletionStateMachine.onCancelled(second),
        )
    }

    @Test
    fun cancelWithoutConfirmedBatchesReturnsIdle() {
        val awaiting = MediaDeletionStateMachine.start(listOf("a"))
            as MediaDeletionSession.AwaitingApproval

        assertEquals(MediaDeletionSession.Idle, MediaDeletionStateMachine.onCancelled(awaiting))
    }

    @Test
    fun launcherFailureKeepsConfirmedIdsAndReportsRemainingAsFailed() {
        val ids = List(MEDIA_STORE_DELETE_REQUEST_MAX_URIS + 2) { index -> "photo-$index" }
        val first = MediaDeletionStateMachine.start(ids) as MediaDeletionSession.AwaitingApproval
        val second = MediaDeletionStateMachine.onApproved(first)
            as MediaDeletionSession.AwaitingApproval

        assertEquals(
            MediaDeletionSession.Failed(
                failedIds = second.currentBatchIds + second.remainingIds,
                confirmedIds = first.currentBatchIds,
                reason = MediaDeletionFailureReason.LauncherException,
            ),
            MediaDeletionStateMachine.onLauncherFailure(second),
        )
    }

    @Test
    fun twoThousandUriBoundaryStaysInOneBatch() {
        val ids = List(MEDIA_STORE_DELETE_REQUEST_MAX_URIS) { index -> "photo-$index" }
        val awaiting = MediaDeletionStateMachine.start(ids) as MediaDeletionSession.AwaitingApproval

        assertEquals(MEDIA_STORE_DELETE_REQUEST_MAX_URIS, awaiting.currentBatchIds.size)
        assertTrue(awaiting.remainingIds.isEmpty())
    }

    @Test
    fun processInterruptionDoesNotTreatTheCurrentBatchAsConfirmed() {
        val ids = List(MEDIA_STORE_DELETE_REQUEST_MAX_URIS + 1) { index -> "photo-$index" }
        val first = MediaDeletionStateMachine.start(ids) as MediaDeletionSession.AwaitingApproval
        val second = MediaDeletionStateMachine.onApproved(first)
            as MediaDeletionSession.AwaitingApproval

        assertEquals(
            MediaDeletionSession.Reconciling(first.currentBatchIds),
            MediaDeletionStateMachine.onProcessInterrupted(second),
        )
    }
}
