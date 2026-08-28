package com.stratocanvas.animekit.feature.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.SegmentedListItem
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.stratocanvas.animekit.core.domain.CharacterDataImportMode
import com.stratocanvas.animekit.core.designsystem.R as DesignSystemR

@Composable
fun SettingsScreen(
    uiState: SettingsUiState,
    onImport: () -> Unit,
    onExport: () -> Unit,
    onReset: () -> Unit,
    onSelectImportMode: (CharacterDataImportMode) -> Unit,
    onConfirmImportMode: (CharacterDataImportMode) -> Unit,
    onDismissImportMode: () -> Unit,
    onConfirmReset: () -> Unit,
    onDismissReset: () -> Unit,
    onDismissError: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Column(
        modifier = modifier
            .fillMaxWidth()
            .testTag("settings")
            .padding(horizontal = 24.dp, vertical = 12.dp),
    ) {
        Text(
            text = stringResource(R.string.settings_title),
            modifier = Modifier.padding(bottom = 16.dp),
            style = MaterialTheme.typography.headlineSmall,
        )
        SettingsSection(title = stringResource(R.string.backup_and_restore)) {
            SettingsAction(
                index = 0,
                count = 2,
                testTag = "settings-import",
                label = stringResource(R.string.import_character_data),
                icon = DesignSystemR.drawable.material_symbol_file_open_24,
                enabled = !uiState.isBusy,
                onClick = onImport,
            )
            SettingsAction(
                index = 1,
                count = 2,
                testTag = "settings-export",
                label = stringResource(R.string.export_character_data),
                icon = DesignSystemR.drawable.material_symbol_save_24,
                enabled = !uiState.isBusy,
                onClick = onExport,
            )
        }
        Spacer(Modifier.height(24.dp))
        SettingsSection(title = stringResource(R.string.reset_section)) {
            SettingsAction(
                index = 0,
                count = 1,
                testTag = "settings-reset",
                label = stringResource(R.string.reset_character_data),
                icon = DesignSystemR.drawable.material_symbol_restart_alt_24,
                enabled = !uiState.isBusy,
                onClick = onReset,
            )
        }
    }

    when (val currentDialog = uiState.dialog) {
        is SettingsDialog.ImportMode -> AlertDialog(
            onDismissRequest = { if (!uiState.isBusy) onDismissImportMode() },
            title = { Text(stringResource(R.string.import_mode_title)) },
            text = {
                Column(
                    modifier = Modifier.selectableGroup(),
                    verticalArrangement = Arrangement.spacedBy(ListItemDefaults.SegmentedGap),
                ) {
                    ImportModeOption(
                        mode = CharacterDataImportMode.Merge,
                        selectedMode = currentDialog.selectedMode,
                        index = 0,
                        count = 2,
                        testTag = "settings-import-merge",
                        label = stringResource(R.string.import_merge),
                        enabled = !uiState.isBusy,
                        onSelect = onSelectImportMode,
                    )
                    ImportModeOption(
                        mode = CharacterDataImportMode.Replace,
                        selectedMode = currentDialog.selectedMode,
                        index = 1,
                        count = 2,
                        testTag = "settings-import-replace",
                        label = stringResource(R.string.import_replace),
                        enabled = !uiState.isBusy,
                        onSelect = onSelectImportMode,
                    )
                }
            },
            confirmButton = {
                TextButton(
                    onClick = { onConfirmImportMode(currentDialog.selectedMode) },
                    shapes = ButtonDefaults.shapes(),
                    enabled = !uiState.isBusy,
                    modifier = Modifier.testTag("settings-import-confirm"),
                ) { Text(stringResource(R.string.import_confirm)) }
            },
            dismissButton = {
                TextButton(
                    onClick = onDismissImportMode,
                    shapes = ButtonDefaults.shapes(),
                    enabled = !uiState.isBusy,
                    modifier = Modifier.testTag("settings-import-cancel"),
                ) { Text(stringResource(R.string.cancel)) }
            },
        )
        SettingsDialog.ResetConfirm -> AlertDialog(
            onDismissRequest = { if (!uiState.isBusy) onDismissReset() },
            title = { Text(stringResource(R.string.reset_character_data_title)) },
            text = { Text(stringResource(R.string.reset_character_data_message)) },
            confirmButton = {
                TextButton(
                    onClick = onConfirmReset,
                    shapes = ButtonDefaults.shapes(),
                    enabled = !uiState.isBusy,
                    modifier = Modifier.testTag("settings-reset-confirm"),
                ) { Text(stringResource(R.string.reset_confirm)) }
            },
            dismissButton = {
                TextButton(
                    onClick = onDismissReset,
                    shapes = ButtonDefaults.shapes(),
                    enabled = !uiState.isBusy,
                    modifier = Modifier.testTag("settings-reset-cancel"),
                ) { Text(stringResource(R.string.cancel)) }
            },
        )
        is SettingsDialog.Error -> AlertDialog(
            onDismissRequest = onDismissError,
            title = { Text(stringResource(R.string.error_title)) },
            text = { Text(currentDialog.error.message()) },
            confirmButton = {
                TextButton(
                    onClick = onDismissError,
                    shapes = ButtonDefaults.shapes(),
                    modifier = Modifier.testTag("settings-error-confirm"),
                ) { Text(stringResource(R.string.confirm)) }
            },
        )
        null -> Unit
    }
}

@Composable
private fun SettingsSection(
    title: String,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column {
        Text(
            text = title,
            modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            style = MaterialTheme.typography.titleSmall,
        )
        Column(
            verticalArrangement = Arrangement.spacedBy(ListItemDefaults.SegmentedGap),
            content = content,
        )
    }
}

@Composable
private fun SettingsAction(
    index: Int,
    count: Int,
    testTag: String,
    label: String,
    icon: Int,
    enabled: Boolean,
    onClick: () -> Unit,
) {
    SegmentedListItem(
        onClick = onClick,
        shapes = ListItemDefaults.segmentedShapes(index = index, count = count),
        enabled = enabled,
        leadingContent = {
            Icon(painter = painterResource(icon), contentDescription = label)
        },
        modifier = Modifier
            .fillMaxWidth()
            .testTag(testTag),
    ) {
        Text(label)
    }
}

@Composable
private fun ImportModeOption(
    mode: CharacterDataImportMode,
    selectedMode: CharacterDataImportMode,
    index: Int,
    count: Int,
    testTag: String,
    label: String,
    enabled: Boolean,
    onSelect: (CharacterDataImportMode) -> Unit,
) {
    val selected = mode == selectedMode
    SegmentedListItem(
        selected = selected,
        onClick = { onSelect(mode) },
        shapes = ListItemDefaults.segmentedShapes(index = index, count = count),
        enabled = enabled,
        modifier = Modifier
            .fillMaxWidth()
            .testTag(testTag),
        leadingContent = {
            RadioButton(
                selected = selected,
                onClick = null,
                enabled = enabled,
            )
        },
    ) {
        Text(label)
    }
}

@Composable
private fun SettingsError.message(): String = when (this) {
    SettingsError.InvalidFile -> stringResource(R.string.invalid_character_data_file)
    SettingsError.InvalidTypeIdentifier -> stringResource(R.string.invalid_type_identifier)
    SettingsError.UnsupportedFormatVersion -> stringResource(R.string.unsupported_format_version)
    SettingsError.IncompatibleEmbeddingModel -> stringResource(R.string.incompatible_embedding_model)
    SettingsError.EmptyCharacterName -> stringResource(R.string.empty_character_name)
    is SettingsError.DuplicateCharacterName -> stringResource(R.string.duplicate_character_name, name)
    is SettingsError.InvalidEmbeddingDimension ->
        stringResource(R.string.invalid_embedding_dimension, name, count)
    is SettingsError.InvalidEmbeddingValue -> stringResource(R.string.invalid_embedding_value, name)
    is SettingsError.ImportFailed -> stringResource(R.string.import_failed, detail)
    is SettingsError.ExportFailed -> stringResource(R.string.export_failed, detail)
    is SettingsError.ResetFailed -> stringResource(R.string.reset_failed, detail)
    SettingsError.ImportReviewRefreshFailed -> stringResource(R.string.import_review_refresh_failed)
}
