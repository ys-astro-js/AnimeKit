package com.stratocanvas.animekit.feature.albums

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stratocanvas.animekit.core.domain.AlbumsOverview
import com.stratocanvas.animekit.core.domain.AlbumsRepository
import com.stratocanvas.animekit.core.domain.CharacterHeadState
import com.stratocanvas.animekit.core.domain.CharacterMutationResult
import com.stratocanvas.animekit.core.domain.CharacterOrganization
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

class CharacterDetailViewModel(
    private val characterId: Long,
    albumsRepository: AlbumsRepository,
    private val organizationService: CharacterOrganization,
) : ViewModel() {
    private val isBusy = MutableStateFlow(false)
    private val notice = MutableStateFlow<CharacterDetailNotice?>(null)
    private var noticeId = 0L

    val uiState: StateFlow<CharacterDetailUiState> = combine(
        albumsRepository.albumsOverview,
        isBusy,
        notice,
    ) { overview, busy, currentNotice ->
        CharacterDetailUiState(
            character = overview.characters.firstOrNull { it.id == characterId },
            isBusy = busy,
            notice = currentNotice,
        )
    }.stateIn(
        scope = viewModelScope,
        started = SharingStarted.WhileSubscribed(STOP_TIMEOUT_MILLIS),
        initialValue = CharacterDetailUiState(),
    )

    fun rename(name: String) {
        mutate(CharacterDetailOperation.Rename) {
            organizationService.renameCharacter(characterId, name)
        }
    }

    fun deleteCharacter() {
        mutate(CharacterDetailOperation.DeleteCharacter) {
            organizationService.deleteCharacter(characterId)
        }
    }

    fun removeFromAlbum(headIds: Set<String>) {
        val displayedHeadIds = uiState.value.character
            ?.heads
            .orEmpty()
            .mapTo(mutableSetOf()) { head -> head.id }
        if (!displayedHeadIds.containsAll(headIds)) {
            notice.value = CharacterDetailNotice.Stale(
                id = nextNoticeId(),
                operation = CharacterDetailOperation.RemoveFromAlbum,
            )
            return
        }
        val expectedStates = headIds.associateWith {
            CharacterHeadState(characterId = characterId, unresolvedGroupId = null)
        }
        mutate(CharacterDetailOperation.RemoveFromAlbum) {
            organizationService.assignHeads(expectedStates, targetCharacterId = null)
        }
    }

    fun onNoticeShown() {
        notice.value = null
    }

    private fun mutate(
        operation: CharacterDetailOperation,
        mutation: suspend () -> CharacterMutationResult,
    ) {
        if (isBusy.value) return
        isBusy.value = true
        viewModelScope.launch {
            try {
                val result = mutation()
                notice.value = result.toNotice(nextNoticeId(), operation)
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (error: Exception) {
                notice.value = CharacterDetailNotice.Failed(
                    id = nextNoticeId(),
                    operation = operation,
                    message = error.message,
                )
            } finally {
                isBusy.value = false
            }
        }
    }

    private fun nextNoticeId(): Long {
        noticeId += 1
        return noticeId
    }

    private fun CharacterMutationResult.toNotice(
        id: Long,
        operation: CharacterDetailOperation,
    ): CharacterDetailNotice = when (this) {
        is CharacterMutationResult.Changed,
        CharacterMutationResult.Unchanged,
        -> CharacterDetailNotice.Succeeded(id, operation)
        CharacterMutationResult.Stale -> CharacterDetailNotice.Stale(id, operation)
        is CharacterMutationResult.ChangedWithReviewRefreshFailure ->
            CharacterDetailNotice.ReviewRefreshFailed(id, operation, message)
    }

    private companion object {
        const val STOP_TIMEOUT_MILLIS = 5_000L
    }
}
