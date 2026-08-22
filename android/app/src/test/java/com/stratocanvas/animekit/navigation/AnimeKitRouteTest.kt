package com.stratocanvas.animekit.navigation

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.SpringSpec
import androidx.compose.animation.core.TweenSpec
import androidx.compose.material3.MotionScheme
import com.stratocanvas.animekit.core.designsystem.AnimeKitContainerTransformMotion
import com.stratocanvas.animekit.core.designsystem.AnimeKitContainerTransformScale
import com.stratocanvas.animekit.core.designsystem.photoViewerSharedBoundsKey
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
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

    @Test
    fun containerTransformMotionUsesStandardMotionSchemeSpringTokens() {
        val standard = MotionScheme.standard()
        val expressive = MotionScheme.expressive()

        val fullScreenSpatial = AnimeKitContainerTransformMotion.spatialSpec<Float>(
            AnimeKitContainerTransformScale.FullScreen,
        )
        val fullScreenEffects = AnimeKitContainerTransformMotion.effectsSpec<Float>(
            AnimeKitContainerTransformScale.FullScreen,
        )
        val partialSpatial = AnimeKitContainerTransformMotion.spatialSpec<Float>(
            AnimeKitContainerTransformScale.PartialScreen,
        )
        val partialEffects = AnimeKitContainerTransformMotion.effectsSpec<Float>(
            AnimeKitContainerTransformScale.PartialScreen,
        )

        assertEquals(standard.slowSpatialSpec<Float>(), fullScreenSpatial)
        assertEquals(standard.slowEffectsSpec<Float>(), fullScreenEffects)
        assertEquals(standard.defaultSpatialSpec<Float>(), partialSpatial)
        assertEquals(standard.defaultEffectsSpec<Float>(), partialEffects)

        assertFalse(fullScreenSpatial is TweenSpec<*>)
        assertFalse(fullScreenEffects is TweenSpec<*>)
        assertTrue(fullScreenSpatial is SpringSpec<*>)
        assertTrue(fullScreenEffects is SpringSpec<*>)

        val spatialSpring = fullScreenSpatial as SpringSpec<*>
        val effectsSpring = fullScreenEffects as SpringSpec<*>
        val expressiveSpatial = expressive.slowSpatialSpec<Float>() as SpringSpec<*>

        assertEquals(Spring.DampingRatioNoBouncy, effectsSpring.dampingRatio, 0f)
        assertEquals(0.9f, spatialSpring.dampingRatio, 0f)
        assertEquals(0.8f, expressiveSpatial.dampingRatio, 0f)
        assertTrue(spatialSpring.dampingRatio > expressiveSpatial.dampingRatio)
    }
}
