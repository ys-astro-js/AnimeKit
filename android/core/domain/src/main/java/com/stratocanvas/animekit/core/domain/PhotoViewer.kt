package com.stratocanvas.animekit.core.domain

import kotlinx.coroutines.flow.Flow

sealed interface PhotoViewerSourceKey {
    data class Character(val characterId: Long) : PhotoViewerSourceKey

    data class Unresolved(
        val sourceGroupId: String,
        val anchorHeadIds: List<String>,
    ) : PhotoViewerSourceKey {
        init {
            require(sourceGroupId.isNotBlank())
            require(anchorHeadIds.isNotEmpty() && anchorHeadIds == anchorHeadIds.distinct().sorted())
        }
    }

    data class Duplicate(
        val groupId: String,
        val anchorPhotoIds: List<String>,
    ) : PhotoViewerSourceKey {
        init {
            require(groupId.isNotBlank())
            require(anchorPhotoIds.size >= 2 && anchorPhotoIds == anchorPhotoIds.distinct().sorted())
        }
    }
}

enum class PhotoViewerMode {
    Browse,
    DuplicateComparison,
}

enum class PhotoViewerRemoveAction {
    RemoveFromAlbum,
    RemoveFromReview,
}

data class PhotoViewerAnnotationHead(
    val id: String,
    val bounds: HeadBounds,
    val characterId: Long?,
    val characterName: String?,
    val isHighlighted: Boolean,
)

data class PhotoViewerItem(
    val id: String,
    val photo: PhotoAsset,
    val title: String,
    val subtitle: String = "",
    val actionHeadIds: List<String>,
    val annotationHeads: List<PhotoViewerAnnotationHead>,
    val highlightedCharacterId: Long?,
    val canDeleteOriginal: Boolean,
    val canKeepAsDuplicateKeeper: Boolean = false,
    val removeAction: PhotoViewerRemoveAction?,
)

data class PhotoViewerSnapshot(
    val source: PhotoViewerSourceKey,
    val title: String,
    val items: List<PhotoViewerItem>,
    val registeredCharacterCount: Int,
    val analysisIsActive: Boolean,
    val mode: PhotoViewerMode = PhotoViewerMode.Browse,
)

interface PhotoViewerRepository {
    fun observe(source: PhotoViewerSourceKey): Flow<PhotoViewerSnapshot>
}

sealed interface ReanalysisRequestResult {
    data class Enqueued(val run: AnalysisRun) : ReanalysisRequestResult
    data object AnalysisAlreadyActive : ReanalysisRequestResult
    data object PhotoMissing : ReanalysisRequestResult
    data object PhotoUnavailable : ReanalysisRequestResult
}
