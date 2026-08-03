package com.stratocanvas.animekit.navigation

import androidx.navigation3.runtime.NavKey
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
data class UnresolvedClusterRoute(val clusterId: Long) : MainRoute

@Serializable
data object DuplicateImagesRoute : MainRoute

@Serializable
data class CharacterDetailRoute(val characterId: Long) : MainRoute

@Serializable
sealed interface ModalRoute : AnimeKitRoute

@Serializable
data object NoModalRoute : ModalRoute

@Serializable
data object SettingsRoute : ModalRoute

@Serializable
data object AnalysisStatusRoute : ModalRoute

@Serializable
data class AnalysisUnresolvedClusterRoute(val clusterId: Long) : ModalRoute

@Serializable
data class CharacterAssignmentRoute(val selectionId: String) : ModalRoute

@Serializable
data class NewCharacterRoute(val selectionId: String) : ModalRoute

@Serializable
data class PhotoViewerRoute(val photoId: String) : ModalRoute
