package com.stratocanvas.animekit.navigation

import com.stratocanvas.animekit.core.designsystem.photoViewerSharedBoundsKey
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Test

class AnimeKitRouteTest {
    @Test
    fun everyRouteRoundTripsThroughSerialization() {
        val routes: List<AnimeKitRoute> = listOf(
            AlbumsRoute,
            UnresolvedRoute,
            UnresolvedClusterRoute(
                sourceGroupId = "group-41",
                anchorHeadIds = listOf("head-1", "head-2"),
            ),
            DuplicateImagesRoute,
            CharacterDetailRoute(characterId = 42),
            SettingsRoute,
            AnalysisStatusRoute,
            AnalysisUnresolvedClusterRoute(clusterId = "group-43"),
            CharacterAssignmentRoute(
                headIds = listOf("head-1", "head-2"),
                purpose = CharacterAssignmentPurpose.AddUnresolved,
                sourceGroupId = "group-44",
            ),
            NewCharacterRoute(
                headIds = listOf("head-1", "head-2"),
                purpose = CharacterAssignmentPurpose.AddUnresolved,
                sourceGroupId = "group-44",
            ),
            PhotoViewerRoute(
                source = PhotoViewerSource.Character(characterId = 45),
                initialItemId = "photo-45",
            ),
            PhotoViewerRoute(
                source = PhotoViewerSource.Unresolved(
                    sourceGroupId = "group-46",
                    anchorHeadIds = listOf("head-1", "head-2"),
                ),
                initialItemId = "head-1",
            ),
            PhotoViewerRoute(
                source = PhotoViewerSource.Duplicate(
                    groupId = "group-47",
                    anchorPhotoIds = listOf("photo-1", "photo-2"),
                ),
                initialItemId = "photo-2",
            ),
        )

        val encoded = Json.encodeToString(routes)

        assertEquals(routes, Json.decodeFromString<List<AnimeKitRoute>>(encoded))
    }

    @Test
    fun photoViewerSharedBoundsKeyIsStableForRestoredItemId() {
        assertEquals("photo-viewer-photo-45", photoViewerSharedBoundsKey("photo-45"))
        assertEquals("photo-viewer-head-1", photoViewerSharedBoundsKey("head-1"))
    }
}
