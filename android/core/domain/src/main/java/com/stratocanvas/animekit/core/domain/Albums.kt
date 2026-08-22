package com.stratocanvas.animekit.core.domain

import kotlinx.coroutines.flow.Flow

data class HeadBounds(
    val left: Float,
    val top: Float,
    val right: Float,
    val bottom: Float,
)

data class CharacterAlbumSummary(
    val id: Long,
    val name: String,
    val photos: List<PhotoAsset>,
    val representativePhoto: PhotoAsset?,
    val representativeHeadBounds: HeadBounds?,
    val heads: List<AlbumHeadSummary> = emptyList(),
)

data class AlbumHeadSummary(
    val id: String,
    val photo: PhotoAsset,
    val bounds: HeadBounds,
)

data class UnresolvedGroupSummary(
    val id: String,
    val representative: AlbumHeadSummary,
    val members: List<AlbumHeadSummary>,
    val recommendedCharacterId: Long? = null,
    val recommendedCharacterName: String? = null,
    val matchPercentage: Int? = null,
)

data class DuplicateGroupSummary(
    val id: String,
    val orderedPhotos: List<PhotoAsset>,
    val recommendedKeeper: PhotoAsset?,
    val minimumSimilarity: Float,
    val groupingVersion: String = DuplicateScanContract.PERSISTENCE_VERSION,
    val canDeleteOriginals: Boolean = false,
) {
    val photos: List<PhotoAsset>
        get() = orderedPhotos
}

data class AlbumsOverview(
    val characters: List<CharacterAlbumSummary>,
    val unresolvedGroupCount: Int,
    val duplicateGroupCount: Int,
) {
    companion object {
        val Empty = AlbumsOverview(
            characters = emptyList(),
            unresolvedGroupCount = 0,
            duplicateGroupCount = 0,
        )
    }
}

interface AlbumsRepository {
    val albumsOverview: Flow<AlbumsOverview>
    val unresolvedGroups: Flow<List<UnresolvedGroupSummary>>
    val duplicateGroups: Flow<List<DuplicateGroupSummary>>
}
