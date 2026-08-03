package com.stratocanvas.animekit

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.stratocanvas.animekit.feature.albums.R as AlbumsR
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class AnimeKitAppTest {
    @get:Rule
    val composeRule = createAndroidComposeRule<MainActivity>()

    @Test
    fun albumsTitleIsDisplayed() {
        val title = composeRule.activity.getString(AlbumsR.string.albums_title)

        composeRule.onNodeWithText(title).assertIsDisplayed()
    }
}
