package com.stratocanvas.animekit.navigation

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
            PhotoViewerRoute(photoId = "photo-45"),
        )

        val encoded = Json.encodeToString(routes)

        assertEquals(routes, Json.decodeFromString<List<AnimeKitRoute>>(encoded))
    }
}
