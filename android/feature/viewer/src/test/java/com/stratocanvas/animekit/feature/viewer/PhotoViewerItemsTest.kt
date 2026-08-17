package com.stratocanvas.animekit.feature.viewer

import com.stratocanvas.animekit.core.domain.HeadBounds
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.PhotoViewerAnnotationHead
import com.stratocanvas.animekit.core.domain.PhotoViewerItem
import com.stratocanvas.animekit.core.domain.PhotoViewerRemoveAction
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PhotoViewerItemsTest {
    @Test
    fun removalUsesPreviousThenNextThenClose() {
        val first = item("a")
        val second = item("b")
        val third = item("c")
        val previous = listOf(first, second, third)

        assertEquals("a", resolveCurrentItemId(previous, "b", listOf(first, third)))
        assertEquals("b", resolveCurrentItemId(previous, "a", listOf(second, third)))
        assertEquals("b", resolveCurrentItemId(previous, "c", listOf(first, second)))
        assertNull(resolveCurrentItemId(previous, "b", emptyList()))
    }

    @Test
    fun currentIdIsKeptWhenStillPresent() {
        val items = listOf(item("a"), item("b"))
        assertEquals("b", resolveCurrentItemId(items, "b", items))
    }
}

class HeadBoundsFitTest {
    @Test
    fun portraitImageIsLetterboxedHorizontally() {
        val content = contentScaleFitRect(
            viewportWidth = 100f,
            viewportHeight = 200f,
            imageWidth = 50f,
            imageHeight = 200f,
        )
        assertEquals(25f, content.left, 0.01f)
        assertEquals(0f, content.top, 0.01f)
        assertEquals(75f, content.right, 0.01f)
        assertEquals(200f, content.bottom, 0.01f)

        val mapped = HeadBounds(0f, 0f, 1f, 1f).toContentFitRect(content)
        assertEquals(content.left, mapped.left, 0.01f)
        assertEquals(content.right, mapped.right, 0.01f)
    }

    @Test
    fun landscapeImageIsLetterboxedVertically() {
        val content = contentScaleFitRect(
            viewportWidth = 200f,
            viewportHeight = 100f,
            imageWidth = 200f,
            imageHeight = 50f,
        )
        assertEquals(0f, content.left, 0.01f)
        assertEquals(25f, content.top, 0.01f)
        assertEquals(200f, content.right, 0.01f)
        assertEquals(75f, content.bottom, 0.01f)
    }

    @Test
    fun squareImageFillsTheShorterViewportSide() {
        val content = contentScaleFitRect(
            viewportWidth = 100f,
            viewportHeight = 100f,
            imageWidth = 50f,
            imageHeight = 50f,
        )
        assertEquals(0f, content.left, 0.01f)
        assertEquals(0f, content.top, 0.01f)
        assertEquals(100f, content.right, 0.01f)
        assertEquals(100f, content.bottom, 0.01f)

        val mapped = HeadBounds(0.25f, 0.25f, 0.75f, 0.75f).toContentFitRect(content)
        assertEquals(25f, mapped.left, 0.01f)
        assertEquals(25f, mapped.top, 0.01f)
        assertEquals(75f, mapped.right, 0.01f)
        assertEquals(75f, mapped.bottom, 0.01f)
    }

    @Test
    fun imageRectUsesIntrinsicPixelSpaceLikeIosImageViewBounds() {
        val mapped = HeadBounds(0.1f, 0.2f, 0.5f, 0.8f).toImageRect(
            imageWidth = 1000f,
            imageHeight = 500f,
        )
        assertEquals(100f, mapped.left, 0.01f)
        assertEquals(100f, mapped.top, 0.01f)
        assertEquals(500f, mapped.right, 0.01f)
        assertEquals(400f, mapped.bottom, 0.01f)
    }

    @Test
    fun overlayMapsNormalizedBoundsOntoTelephotoDisplayedContentRect() {
        val displayedImage = ViewportRect(left = 40f, top = 80f, right = 440f, bottom = 380f)
        val mapped = HeadBounds(0.25f, 0.2f, 0.75f, 0.6f).mapOnto(displayedImage)
        assertEquals(140f, mapped.left, 0.01f)
        assertEquals(140f, mapped.top, 0.01f)
        assertEquals(340f, mapped.right, 0.01f)
        assertEquals(260f, mapped.bottom, 0.01f)
    }

    @Test
    fun applyingFitScaleAgainShrinksAlreadyMappedBoxes() {
        val fitted = contentScaleFitRect(
            viewportWidth = 200f,
            viewportHeight = 400f,
            imageWidth = 4000f,
            imageHeight = 2000f,
        )
        val mapped = HeadBounds(0f, 0f, 1f, 1f).mapOnto(fitted)
        val intrinsicFitScale = fitted.width / 4000f
        val wronglyTransformed = ViewportRect(
            left = mapped.left * intrinsicFitScale,
            top = mapped.top * intrinsicFitScale,
            right = mapped.right * intrinsicFitScale,
            bottom = mapped.bottom * intrinsicFitScale,
        )
        assertEquals(fitted.left, mapped.left, 0.01f)
        assertEquals(fitted.width, mapped.width, 0.01f)
        assertEquals(10f, wronglyTransformed.width, 0.01f)
        assertEquals(5f, wronglyTransformed.height, 0.01f)
    }

    @Test
    fun mapOntoIntersectsTheDisplayedImageRect() {
        val displayedImage = ViewportRect(0f, 0f, 100f, 100f)
        val mapped = HeadBounds(-0.1f, 0.5f, 1.2f, 1.5f).mapOnto(displayedImage)
        assertEquals(0f, mapped.left, 0.01f)
        assertEquals(50f, mapped.top, 0.01f)
        assertEquals(100f, mapped.right, 0.01f)
        assertEquals(100f, mapped.bottom, 0.01f)
    }
}

class HeadAnnotationStyleTest {
    @Test
    fun styleConstantsMatchIosNonColorValues() {
        assertEquals(4, HeadAnnotationStyle.cornerRadius.value.toInt())
        assertEquals(3, HeadAnnotationStyle.strokeWidth.value.toInt())
        assertEquals(20, HeadAnnotationStyle.maxCornerLength.value.toInt())
        assertEquals(0.28f, HeadAnnotationStyle.shadowOpacity, 0.0001f)
        assertEquals(2, HeadAnnotationStyle.shadowRadius.value.toInt())
        assertEquals(1, HeadAnnotationStyle.shadowOffsetY.value.toInt())
        assertEquals(8, HeadAnnotationStyle.labelHorizontalPadding.value.toInt())
        assertEquals(4, HeadAnnotationStyle.labelVerticalPadding.value.toInt())
        assertEquals(15, HeadAnnotationStyle.labelCenterOffset.value.toInt())
        assertEquals(8, HeadAnnotationStyle.labelContentMargin.value.toInt())
    }

    @Test
    fun cornerLengthUsesIosCapAndHalfShortestSide() {
        assertEquals(20f, annotationCornerLength(100f, 80f, 20f), 0.01f)
        assertEquals(10f, annotationCornerLength(20f, 24f, 20f), 0.01f)
        assertEquals(4f, annotationCornerRadius(10f, 4f), 0.01f)
        assertEquals(5f, annotationCornerRadius(10f, 8f), 0.01f)
    }

    @Test
    fun labelIsCenteredBelowTheBoxThenClampedIntoTheImage() {
        val box = ViewportRect(left = 40f, top = 20f, right = 80f, bottom = 60f)
        val content = ViewportRect(left = 0f, top = 0f, right = 200f, bottom = 200f)
        val frame = annotationLabelFrame(
            box = box,
            labelWidth = 40f,
            labelHeight = 16f,
            contentRect = content,
            labelCenterOffset = 15f,
            contentMargin = 8f,
        )
        assertEquals(40f, frame.left, 0.01f)
        assertEquals(67f, frame.top, 0.01f)
        assertEquals(80f, frame.right, 0.01f)
        assertEquals(83f, frame.bottom, 0.01f)
        assertEquals(box.midX, frame.midX, 0.01f)
        assertEquals(box.bottom + 15f, frame.midY, 0.01f)
    }

    @Test
    fun labelCenterIsClampedInsideImageMargins() {
        val box = ViewportRect(left = 0f, top = 170f, right = 20f, bottom = 198f)
        val content = ViewportRect(left = 0f, top = 0f, right = 100f, bottom = 200f)
        val frame = annotationLabelFrame(
            box = box,
            labelWidth = 50f,
            labelHeight = 20f,
            contentRect = content,
            labelCenterOffset = 15f,
            contentMargin = 8f,
        )
        assertEquals(8f, frame.left, 0.01f)
        assertEquals(172f, frame.top, 0.01f)
        assertEquals(58f, frame.right, 0.01f)
        assertEquals(192f, frame.bottom, 0.01f)
    }
}

private fun item(id: String) = PhotoViewerItem(
    id = id,
    photo = PhotoAsset(
        id = "photo-$id",
        contentUri = "content://$id",
        origin = PhotoOrigin.PhotoPicker,
        mediaStoreVolume = null,
        mediaStoreId = null,
        displayName = null,
        mimeType = "image/jpeg",
        width = 100,
        height = 100,
        sizeBytes = 1,
        dateAddedMillis = 1,
        dateModifiedMillis = 1,
    ),
    title = id,
    actionHeadIds = listOf("head-$id"),
    annotationHeads = listOf(
        PhotoViewerAnnotationHead(
            id = "head-$id",
            bounds = HeadBounds(0f, 0f, 1f, 1f),
            characterId = null,
            characterName = null,
            isHighlighted = true,
        ),
    ),
    highlightedCharacterId = null,
    canDeleteOriginal = false,
    removeAction = PhotoViewerRemoveAction.RemoveFromReview,
)
