package com.stratocanvas.animekit.core.media

import com.stratocanvas.animekit.core.domain.MediaDeletionFailureKind
import com.stratocanvas.animekit.core.domain.MediaDeletionOutcome
import com.stratocanvas.animekit.core.domain.MediaDeletionRequest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MediaDeletionStateMachineTest {
    @Test
    fun emptyRequestFailsWithoutConfirmedIds() {
        val session = MediaDeletionStateMachine.start(
            MediaDeletionRequest(requestId = REQUEST_ID, photoIds = emptyList()),
        )

        assertEquals(
            MediaDeletionSession.Failed(
                requestId = REQUEST_ID,
                failedIds = emptyList(),
                confirmedIds = emptyList(),
                reason = MediaDeletionFailureReason.EmptyRequest,
            ),
            session,
        )
    }

    @Test
    fun approvalCompletesASingleBatch() {
        val awaiting = MediaDeletionStateMachine.start(
            MediaDeletionRequest(requestId = REQUEST_ID, photoIds = listOf("a", "b")),
        ) as MediaDeletionSession.AwaitingApproval

        assertEquals(REQUEST_ID, awaiting.requestId)
        assertEquals(listOf("a", "b"), awaiting.currentBatchIds)
        assertTrue(awaiting.remainingIds.isEmpty())
        assertEquals(
            MediaDeletionSession.Reconciling(REQUEST_ID, listOf("a", "b")),
            MediaDeletionStateMachine.onApproved(awaiting),
        )
    }

    @Test
    fun firstBatchApprovalThenSecondBatchCancelKeepsOnlyConfirmedIds() {
        val ids = List(MEDIA_STORE_DELETE_REQUEST_MAX_URIS + 1) { index -> "photo-$index" }
        val first = MediaDeletionStateMachine.start(
            MediaDeletionRequest(requestId = REQUEST_ID, photoIds = ids),
        ) as MediaDeletionSession.AwaitingApproval
        assertEquals(MEDIA_STORE_DELETE_REQUEST_MAX_URIS, first.currentBatchIds.size)
        assertEquals(listOf("photo-$MEDIA_STORE_DELETE_REQUEST_MAX_URIS"), first.remainingIds)

        val second = MediaDeletionStateMachine.onApproved(first)
            as MediaDeletionSession.AwaitingApproval
        assertEquals(listOf("photo-$MEDIA_STORE_DELETE_REQUEST_MAX_URIS"), second.currentBatchIds)
        assertEquals(first.currentBatchIds, second.confirmedIds)

        assertEquals(
            MediaDeletionSession.Reconciling(
                requestId = REQUEST_ID,
                confirmedIds = first.currentBatchIds,
                remainingIds = second.currentBatchIds + second.remainingIds,
            ),
            MediaDeletionStateMachine.onCancelled(second),
        )
    }

    @Test
    fun cancelWithoutConfirmedBatchesReturnsIdle() {
        val awaiting = MediaDeletionStateMachine.start(
            MediaDeletionRequest(requestId = REQUEST_ID, photoIds = listOf("a")),
        ) as MediaDeletionSession.AwaitingApproval

        assertEquals(MediaDeletionSession.Idle, MediaDeletionStateMachine.onCancelled(awaiting))
    }

    @Test
    fun launcherFailureKeepsConfirmedIdsAndReportsRemainingAsFailed() {
        val ids = List(MEDIA_STORE_DELETE_REQUEST_MAX_URIS + 2) { index -> "photo-$index" }
        val first = MediaDeletionStateMachine.start(
            MediaDeletionRequest(requestId = REQUEST_ID, photoIds = ids),
        ) as MediaDeletionSession.AwaitingApproval
        val second = MediaDeletionStateMachine.onApproved(first)
            as MediaDeletionSession.AwaitingApproval

        assertEquals(
            MediaDeletionSession.Failed(
                requestId = REQUEST_ID,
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
        val awaiting = MediaDeletionStateMachine.start(
            MediaDeletionRequest(requestId = REQUEST_ID, photoIds = ids),
        ) as MediaDeletionSession.AwaitingApproval

        assertEquals(MEDIA_STORE_DELETE_REQUEST_MAX_URIS, awaiting.currentBatchIds.size)
        assertTrue(awaiting.remainingIds.isEmpty())
    }

    @Test
    fun processInterruptionDoesNotTreatTheCurrentBatchAsConfirmed() {
        val ids = List(MEDIA_STORE_DELETE_REQUEST_MAX_URIS + 1) { index -> "photo-$index" }
        val first = MediaDeletionStateMachine.start(
            MediaDeletionRequest(requestId = REQUEST_ID, photoIds = ids),
        ) as MediaDeletionSession.AwaitingApproval
        val second = MediaDeletionStateMachine.onApproved(first)
            as MediaDeletionSession.AwaitingApproval

        assertEquals(
            MediaDeletionSession.Reconciling(
                requestId = REQUEST_ID,
                confirmedIds = first.currentBatchIds,
                remainingIds = second.currentBatchIds + second.remainingIds,
            ),
            MediaDeletionStateMachine.onProcessInterrupted(second),
        )
    }

    @Test
    fun outcomeMapsApprovedCancelPartialAndFailed() {
        val approved = MediaDeletionSession.Reconciling(REQUEST_ID, listOf("a", "b"))
        assertEquals(
            MediaDeletionOutcome.Approved(REQUEST_ID, listOf("a", "b")),
            MediaDeletionStateMachine.outcome(REQUEST_ID, approved),
        )
        assertEquals(
            MediaDeletionOutcome.PartialSuccess(
                requestId = REQUEST_ID,
                confirmedIds = listOf("a"),
                remainingIds = listOf("b"),
            ),
            MediaDeletionStateMachine.outcome(
                REQUEST_ID,
                MediaDeletionSession.Reconciling(
                    requestId = REQUEST_ID,
                    confirmedIds = listOf("a"),
                    remainingIds = listOf("b"),
                ),
            ),
        )
        assertEquals(
            MediaDeletionOutcome.Cancelled(REQUEST_ID),
            MediaDeletionStateMachine.outcome(REQUEST_ID, MediaDeletionSession.Idle),
        )
        assertEquals(
            MediaDeletionOutcome.Failed(
                requestId = REQUEST_ID,
                confirmedIds = listOf("a"),
                failedIds = listOf("b"),
                reason = MediaDeletionFailureKind.LauncherException,
            ),
            MediaDeletionStateMachine.outcome(
                REQUEST_ID,
                MediaDeletionSession.Failed(
                    requestId = REQUEST_ID,
                    failedIds = listOf("b"),
                    confirmedIds = listOf("a"),
                    reason = MediaDeletionFailureReason.LauncherException,
                ),
            ),
        )
        assertNull(
            MediaDeletionStateMachine.outcome(
                REQUEST_ID,
                MediaDeletionSession.AwaitingApproval(
                    requestId = REQUEST_ID,
                    currentBatchIds = listOf("a"),
                    remainingIds = emptyList(),
                    confirmedIds = emptyList(),
                ),
            ),
        )
    }

    private companion object {
        const val REQUEST_ID = "request-1"
    }
}
