package com.stratocanvas.animekit.feature.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stratocanvas.animekit.core.domain.CharacterDataArchiveCodec
import com.stratocanvas.animekit.core.domain.CharacterDataArchiveContract
import com.stratocanvas.animekit.core.domain.CharacterDataArchiveException
import com.stratocanvas.animekit.core.domain.CharacterDataImportMode
import com.stratocanvas.animekit.core.domain.CharacterDataOperationResult
import com.stratocanvas.animekit.core.domain.CharacterDataOperations
import com.stratocanvas.animekit.core.domain.PortableCharacter
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

data class SettingsUiState(
    val isBusy: Boolean = false,
    val dialog: SettingsDialog? = null,
)

sealed interface SettingsDialog {
    data class ImportMode(
        val selectedMode: CharacterDataImportMode = CharacterDataImportMode.Merge,
    ) : SettingsDialog
    data object ResetConfirm : SettingsDialog
    data class Error(val error: SettingsError) : SettingsDialog
}

sealed interface SettingsError {
    data object InvalidFile : SettingsError
    data object InvalidTypeIdentifier : SettingsError
    data object UnsupportedFormatVersion : SettingsError
    data object IncompatibleEmbeddingModel : SettingsError
    data object EmptyCharacterName : SettingsError
    data class DuplicateCharacterName(val name: String) : SettingsError
    data class InvalidEmbeddingDimension(val name: String, val count: Int) : SettingsError
    data class InvalidEmbeddingValue(val name: String) : SettingsError
    data class ImportFailed(val detail: String) : SettingsError
    data class ExportFailed(val detail: String) : SettingsError
    data class ResetFailed(val detail: String) : SettingsError
    data object ImportReviewRefreshFailed : SettingsError
}

sealed interface SettingsEffect {
    data object OpenImportDocument : SettingsEffect
    data class OpenExportDocument(
        val fileName: String,
        val mimeType: String,
        val bytes: ByteArray,
    ) : SettingsEffect
}

interface CharacterDataFileAccess {
    fun write(uri: String, bytes: ByteArray)
    fun read(uri: String): ByteArray
}

class SettingsViewModel(
    private val operations: CharacterDataOperations,
    private val fileAccess: CharacterDataFileAccess,
    private val embeddingModelVersion: String,
) : ViewModel() {
    private val dialog = MutableStateFlow<SettingsDialog?>(null)
    private val localBusy = MutableStateFlow(false)
    private val effectsFlow = MutableSharedFlow<SettingsEffect>(extraBufferCapacity = 1)
    private val operationInFlight = AtomicBoolean(false)
    private var pendingImport: List<PortableCharacter>? = null
    private var pendingExport: Pair<String, ByteArray>? = null

    val effects: SharedFlow<SettingsEffect> = effectsFlow.asSharedFlow()

    val uiState: StateFlow<SettingsUiState> = combine(
        operations.isBusy,
        localBusy,
        dialog,
    ) { busy, locallyBusy, currentDialog ->
        SettingsUiState(
            isBusy = busy || locallyBusy,
            dialog = currentDialog,
        )
    }.stateIn(
        scope = viewModelScope,
        started = SharingStarted.WhileSubscribed(5_000),
        initialValue = SettingsUiState(isBusy = operations.isBusy.value),
    )

    fun onImportClicked() {
        if (uiState.value.isBusy) return
        pendingImport = null
        effectsFlow.tryEmit(SettingsEffect.OpenImportDocument)
    }

    fun onExportClicked() {
        if (!beginOperation()) return
        viewModelScope.launch {
            try {
                when (val result = operations.exportArchive()) {
                    is CharacterDataOperationResult.Exported -> {
                        pendingExport = result.fileName to result.bytes
                        effectsFlow.tryEmit(
                            SettingsEffect.OpenExportDocument(
                                fileName = result.fileName,
                                mimeType = CharacterDataArchiveContract.MIME_TYPE,
                                bytes = result.bytes,
                            ),
                        )
                    }
                    CharacterDataOperationResult.Busy -> Unit
                    is CharacterDataOperationResult.ArchiveFailure ->
                        dialog.value = SettingsDialog.Error(result.error.toSettingsError(export = true))
                    is CharacterDataOperationResult.DatabaseFailure ->
                        dialog.value = SettingsDialog.Error(SettingsError.ExportFailed(result.message))
                    is CharacterDataOperationResult.FileFailure ->
                        dialog.value = SettingsDialog.Error(SettingsError.ExportFailed(result.message))
                    else -> Unit
                }
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (error: Exception) {
                dialog.value = SettingsDialog.Error(
                    SettingsError.ExportFailed(error.message ?: error.javaClass.simpleName),
                )
            } finally {
                endOperation()
            }
        }
    }

    fun onResetClicked() {
        if (uiState.value.isBusy) return
        dialog.value = SettingsDialog.ResetConfirm
    }

    fun onImportDocumentSelected(uri: String?) {
        if (uri == null) return
        if (!beginOperation()) return
        viewModelScope.launch {
            try {
                val bytes = fileAccess.read(uri)
                pendingImport = CharacterDataArchiveCodec.decode(bytes, embeddingModelVersion)
                dialog.value = SettingsDialog.ImportMode()
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (error: CharacterDataArchiveException) {
                pendingImport = null
                dialog.value = SettingsDialog.Error(error.toSettingsError(export = false))
            } catch (error: Exception) {
                pendingImport = null
                dialog.value = SettingsDialog.Error(
                    SettingsError.ImportFailed(error.message ?: error.javaClass.simpleName),
                )
            } finally {
                endOperation()
            }
        }
    }

    fun onExportDocumentSelected(uri: String?) {
        val pending = pendingExport
        pendingExport = null
        if (uri == null || pending == null) return
        if (!beginOperation()) return
        viewModelScope.launch {
            try {
                fileAccess.write(uri, pending.second)
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (error: Exception) {
                dialog.value = SettingsDialog.Error(
                    SettingsError.ExportFailed(error.message ?: error.javaClass.simpleName),
                )
            } finally {
                endOperation()
            }
        }
    }

    fun onConfirmImportMode(mode: CharacterDataImportMode) {
        val characters = pendingImport ?: return
        pendingImport = null
        dialog.value = null
        if (!beginOperation()) return
        viewModelScope.launch {
            try {
                when (val result = operations.importArchive(characters, mode)) {
                    CharacterDataOperationResult.Success -> Unit
                    CharacterDataOperationResult.Busy -> Unit
                    is CharacterDataOperationResult.SuccessWithReviewRefreshFailure ->
                        dialog.value = SettingsDialog.Error(SettingsError.ImportReviewRefreshFailed)
                    is CharacterDataOperationResult.ArchiveFailure ->
                        dialog.value = SettingsDialog.Error(result.error.toSettingsError(export = false))
                    is CharacterDataOperationResult.DatabaseFailure ->
                        dialog.value = SettingsDialog.Error(SettingsError.ImportFailed(result.message))
                    is CharacterDataOperationResult.FileFailure ->
                        dialog.value = SettingsDialog.Error(SettingsError.ImportFailed(result.message))
                    is CharacterDataOperationResult.Exported -> Unit
                }
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (error: Exception) {
                dialog.value = SettingsDialog.Error(
                    SettingsError.ImportFailed(error.message ?: error.javaClass.simpleName),
                )
            } finally {
                endOperation()
            }
        }
    }

    fun onSelectImportMode(mode: CharacterDataImportMode) {
        val currentDialog = dialog.value as? SettingsDialog.ImportMode ?: return
        dialog.value = currentDialog.copy(selectedMode = mode)
    }

    fun onDismissImportMode() {
        pendingImport = null
        if (dialog.value is SettingsDialog.ImportMode) dialog.value = null
    }

    fun onConfirmReset() {
        dialog.value = null
        if (!beginOperation()) return
        viewModelScope.launch {
            try {
                when (val result = operations.resetInternalLibrary()) {
                    CharacterDataOperationResult.Success -> Unit
                    CharacterDataOperationResult.Busy -> Unit
                    is CharacterDataOperationResult.DatabaseFailure ->
                        dialog.value = SettingsDialog.Error(SettingsError.ResetFailed(result.message))
                    is CharacterDataOperationResult.ArchiveFailure ->
                        dialog.value = SettingsDialog.Error(SettingsError.ResetFailed(result.error.message ?: ""))
                    is CharacterDataOperationResult.FileFailure ->
                        dialog.value = SettingsDialog.Error(SettingsError.ResetFailed(result.message))
                    else -> Unit
                }
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (error: Exception) {
                dialog.value = SettingsDialog.Error(
                    SettingsError.ResetFailed(error.message ?: error.javaClass.simpleName),
                )
            } finally {
                endOperation()
            }
        }
    }

    fun onDismissReset() {
        if (dialog.value is SettingsDialog.ResetConfirm) dialog.value = null
    }

    fun onDismissError() {
        if (dialog.value is SettingsDialog.Error) dialog.value = null
    }

    private fun beginOperation(): Boolean {
        if (!operationInFlight.compareAndSet(false, true)) return false
        localBusy.value = true
        return true
    }

    private fun endOperation() {
        operationInFlight.set(false)
        localBusy.value = false
    }
}

private fun CharacterDataArchiveException.toSettingsError(export: Boolean): SettingsError = when (this) {
    CharacterDataArchiveException.InvalidFile -> SettingsError.InvalidFile
    CharacterDataArchiveException.InvalidTypeIdentifier -> SettingsError.InvalidTypeIdentifier
    CharacterDataArchiveException.UnsupportedFormatVersion -> SettingsError.UnsupportedFormatVersion
    CharacterDataArchiveException.IncompatibleEmbeddingModel -> SettingsError.IncompatibleEmbeddingModel
    CharacterDataArchiveException.EmptyCharacterName -> SettingsError.EmptyCharacterName
    is CharacterDataArchiveException.DuplicateCharacterName -> SettingsError.DuplicateCharacterName(name)
    is CharacterDataArchiveException.InvalidEmbeddingDimension ->
        SettingsError.InvalidEmbeddingDimension(name, count)
    is CharacterDataArchiveException.InvalidEmbeddingValue -> SettingsError.InvalidEmbeddingValue(name)
    is CharacterDataArchiveException.InvalidExportEmbedding ->
        if (export) SettingsError.ExportFailed(message ?: name) else SettingsError.InvalidEmbeddingValue(name)
}
