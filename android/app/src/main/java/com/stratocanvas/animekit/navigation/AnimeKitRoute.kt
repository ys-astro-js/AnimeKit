package com.stratocanvas.animekit.navigation

import androidx.navigation3.runtime.NavKey
import com.stratocanvas.animekit.core.domain.PhotoViewerSourceKey
import kotlinx.serialization.Serializable

@Serializable
sealed interface AnimeKitRoute : NavKey

@Serializable
sealed interface MainRoute : AnimeKitRoute

@Serializable
data object AlbumsRoute : MainRoute

@Serializable
data object UnresolvedRoute : MainRoute

@Serializable
data class UnresolvedClusterRoute(
    val sourceGroupId: String,
    val anchorHeadIds: List<String>,
) : MainRoute {
    init {
        require(sourceGroupId.isNotBlank())
        require(anchorHeadIds.isNotEmpty() && anchorHeadIds == anchorHeadIds.distinct().sorted())
    }
}

@Serializable
data object DuplicateImagesRoute : MainRoute

@Serializable
data class CharacterDetailRoute(val characterId: Long) : MainRoute

@Serializable
sealed interface ModalRoute : AnimeKitRoute

@Serializable
data object SettingsRoute : ModalRoute

@Serializable
data object AnalysisStatusRoute : ModalRoute

@Serializable
data class AnalysisUnresolvedClusterRoute(val clusterId: String) : ModalRoute

@Serializable
data class CharacterAssignmentRoute(
    val headIds: List<String>,
    val purpose: CharacterAssignmentPurpose,
    val sourceGroupId: String? = null,
) : ModalRoute {
    init {
        require(headIds.isNotEmpty() && headIds == headIds.distinct().sorted())
        require(sourceGroupId == null || sourceGroupId.isNotBlank())
        require(purpose != CharacterAssignmentPurpose.AddUnresolved || sourceGroupId != null)
    }
}

@Serializable
data class NewCharacterRoute(
    val headIds: List<String>,
    val purpose: CharacterAssignmentPurpose,
    val sourceGroupId: String? = null,
) : ModalRoute {
    init {
        require(headIds.isNotEmpty() && headIds == headIds.distinct().sorted())
        require(sourceGroupId == null || sourceGroupId.isNotBlank())
        require(purpose != CharacterAssignmentPurpose.AddUnresolved || sourceGroupId != null)
    }
}

@Serializable
enum class CharacterAssignmentPurpose {
    AddUnresolved,
    Reassign,
}

@Serializable
data class PhotoViewerRoute(
    val source: PhotoViewerSource,
    val initialItemId: String,
) : MainRoute {
    init {
        require(initialItemId.isNotBlank())
    }
}

@Serializable
sealed interface PhotoViewerSource {
    @Serializable
    data class Character(val characterId: Long) : PhotoViewerSource

    @Serializable
    data class Unresolved(
        val sourceGroupId: String,
        val anchorHeadIds: List<String>,
    ) : PhotoViewerSource {
        init {
            require(sourceGroupId.isNotBlank())
            require(anchorHeadIds.isNotEmpty() && anchorHeadIds == anchorHeadIds.distinct().sorted())
        }
    }

    @Serializable
    data class Duplicate(
        val groupId: String,
        val anchorPhotoIds: List<String>,
    ) : PhotoViewerSource {
        init {
            require(groupId.isNotBlank())
            require(anchorPhotoIds.size >= 2 && anchorPhotoIds == anchorPhotoIds.distinct().sorted())
        }
    }
}

fun PhotoViewerSource.toDomain(): PhotoViewerSourceKey = when (this) {
    is PhotoViewerSource.Character -> PhotoViewerSourceKey.Character(characterId)
    is PhotoViewerSource.Unresolved -> PhotoViewerSourceKey.Unresolved(sourceGroupId, anchorHeadIds)
    is PhotoViewerSource.Duplicate -> PhotoViewerSourceKey.Duplicate(groupId, anchorPhotoIds)
}
