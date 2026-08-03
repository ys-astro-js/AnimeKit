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
            UnresolvedClusterRoute(clusterId = 41),
            DuplicateImagesRoute,
            CharacterDetailRoute(characterId = 42),
            NoModalRoute,
            SettingsRoute,
            AnalysisStatusRoute,
            AnalysisUnresolvedClusterRoute(clusterId = 43),
            CharacterAssignmentRoute(selectionId = "selection-44"),
            NewCharacterRoute(selectionId = "selection-44"),
            PhotoViewerRoute(photoId = "photo-45"),
        )

        val encoded = Json.encodeToString(routes)

        assertEquals(routes, Json.decodeFromString<List<AnimeKitRoute>>(encoded))
    }
}
