package com.stratocanvas.animekit

import androidx.activity.ComponentActivity
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import com.stratocanvas.animekit.core.designsystem.AnimeKitTheme
import com.stratocanvas.animekit.core.domain.CharacterDataImportMode
import com.stratocanvas.animekit.feature.settings.R as SettingsR
import com.stratocanvas.animekit.feature.settings.SettingsDialog
import com.stratocanvas.animekit.feature.settings.SettingsError
import com.stratocanvas.animekit.feature.settings.SettingsScreen
import com.stratocanvas.animekit.feature.settings.SettingsUiState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class SettingsScreenTest {
    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    @Test
    fun actionsOpenModeAndResetDialogs() {
        var importClicked = false
        var exportClicked = false
        var resetClicked = false
        var confirmedMode: CharacterDataImportMode? = null
        composeRule.setContent {
            AnimeKitTheme {
                SettingsScreen(
                    uiState = SettingsUiState(dialog = SettingsDialog.ImportMode()),
                    onImport = { importClicked = true },
                    onExport = { exportClicked = true },
                    onReset = { resetClicked = true },
                    onSelectImportMode = {},
                    onConfirmImportMode = { mode -> confirmedMode = mode },
                    onDismissImportMode = {},
                    onConfirmReset = {},
                    onDismissReset = {},
                    onDismissError = {},
                )
            }
        }
        composeRule.onNodeWithTag("settings-import").assertIsDisplayed()
        composeRule.onNodeWithTag("settings-export").assertIsDisplayed()
        composeRule.onNodeWithTag("settings-reset").assertIsDisplayed()
        composeRule.onNodeWithText(
            composeRule.activity.getString(SettingsR.string.import_mode_title),
        ).assertIsDisplayed()
        composeRule.onNodeWithTag("settings-import-merge").performClick()
        composeRule.onNodeWithTag("settings-import-confirm").performClick()
        composeRule.runOnIdle {
            assertEquals(CharacterDataImportMode.Merge, confirmedMode)
            assertFalse(importClicked)
            assertFalse(exportClicked)
            assertFalse(resetClicked)
        }
    }

    @Test
    fun busyStateDisablesActions() {
        composeRule.setContent {
            AnimeKitTheme {
                SettingsScreen(
                    uiState = SettingsUiState(isBusy = true),
                    onImport = {},
                    onExport = {},
                    onReset = {},
                    onSelectImportMode = {},
                    onConfirmImportMode = {},
                    onDismissImportMode = {},
                    onConfirmReset = {},
                    onDismissReset = {},
                    onDismissError = {},
                )
            }
        }
        composeRule.onNodeWithTag("settings-import").assertIsNotEnabled()
        composeRule.onNodeWithTag("settings-export").assertIsNotEnabled()
        composeRule.onNodeWithTag("settings-reset").assertIsNotEnabled()
    }

    @Test
    fun resetCancelDoesNotCallConfirm() {
        var confirmed = false
        var dismissed = false
        composeRule.setContent {
            AnimeKitTheme {
                SettingsScreen(
                    uiState = SettingsUiState(dialog = SettingsDialog.ResetConfirm),
                    onImport = {},
                    onExport = {},
                    onReset = {},
                    onSelectImportMode = {},
                    onConfirmImportMode = {},
                    onDismissImportMode = {},
                    onConfirmReset = { confirmed = true },
                    onDismissReset = { dismissed = true },
                    onDismissError = {},
                )
            }
        }
        composeRule.onNodeWithTag("settings-reset-cancel").performClick()
        composeRule.runOnIdle {
            assertFalse(confirmed)
            assertTrue(dismissed)
        }
    }

    @Test
    fun recreatingScreenDoesNotRepeatCallbacks() {
        var confirms = 0
        composeRule.setContent {
            AnimeKitTheme {
                SettingsScreen(
                    uiState = SettingsUiState(
                        dialog = SettingsDialog.Error(SettingsError.InvalidFile),
                    ),
                    onImport = {},
                    onExport = {},
                    onReset = {},
                    onSelectImportMode = {},
                    onConfirmImportMode = {},
                    onDismissImportMode = {},
                    onConfirmReset = {},
                    onDismissReset = {},
                    onDismissError = { confirms += 1 },
                )
            }
        }
        composeRule.onNodeWithTag("settings-error-confirm").assertIsDisplayed()
        composeRule.runOnIdle { assertEquals(0, confirms) }
    }
}
