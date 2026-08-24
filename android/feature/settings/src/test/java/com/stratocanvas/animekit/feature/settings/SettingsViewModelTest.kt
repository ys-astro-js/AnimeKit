package com.stratocanvas.animekit.feature.settings

import com.stratocanvas.animekit.core.domain.CharacterDataArchiveCodec
import com.stratocanvas.animekit.core.domain.CharacterDataArchiveContract
import com.stratocanvas.animekit.core.domain.CharacterDataImportMode
import com.stratocanvas.animekit.core.domain.CharacterDataOperationResult
import com.stratocanvas.animekit.core.domain.CharacterDataOperations
import com.stratocanvas.animekit.core.domain.PortableCharacter
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class SettingsViewModelTest {
    private val dispatcher = StandardTestDispatcher()

    @Before
    fun setMainDispatcher() {
        Dispatchers.setMain(dispatcher)
    }

    @After
    fun resetMainDispatcher() {
        Dispatchers.resetMain()
    }

    @Test
    fun busyBlocksImportAndReset() = runTest(dispatcher) {
        val operations = FakeOperations(busy = true)
        val viewModel = viewModel(operations)
        collect(viewModel)
        viewModel.onImportClicked()
        viewModel.onResetClicked()
        advanceUntilIdle()
        assertTrue(operations.exports.isEmpty())
        assertTrue(operations.imports.isEmpty())
        assertEquals(0, operations.resets)
        assertNull(viewModel.uiState.value.dialog)
    }

    @Test
    fun doubleTapDoesNotStartASecondExport() = runTest(dispatcher) {
        val operations = FakeOperations()
        val viewModel = viewModel(operations)
        collect(viewModel)
        viewModel.onExportClicked()
        viewModel.onExportClicked()
        advanceUntilIdle()
        assertEquals(1, operations.exports.size)
    }

    @Test
    fun pickerCancelDoesNotMutate() = runTest(dispatcher) {
        val operations = FakeOperations()
        val files = FakeFiles()
        val viewModel = viewModel(operations, files)
        collect(viewModel)
        viewModel.onImportDocumentSelected(null)
        viewModel.onExportDocumentSelected(null)
        advanceUntilIdle()
        assertTrue(files.reads.isEmpty())
        assertTrue(files.writes.isEmpty())
        assertTrue(operations.imports.isEmpty())
        assertNull(viewModel.uiState.value.dialog)
    }

    @Test
    fun modeSelectionImportsPendingArchive() = runTest(dispatcher) {
        val operations = FakeOperations()
        val files = FakeFiles(readBytes = encoded(listOf(character("Hero"))))
        val viewModel = viewModel(operations, files)
        collect(viewModel)
        viewModel.onImportDocumentSelected("content://archive")
        advanceUntilIdle()
        assertEquals(SettingsDialog.ImportMode(), viewModel.uiState.value.dialog)
        viewModel.onSelectImportMode(CharacterDataImportMode.Replace)
        advanceUntilIdle()
        assertEquals(
            SettingsDialog.ImportMode(CharacterDataImportMode.Replace),
            viewModel.uiState.value.dialog,
        )
        viewModel.onConfirmImportMode(CharacterDataImportMode.Merge)
        advanceUntilIdle()
        assertEquals(listOf(CharacterDataImportMode.Merge), operations.imports)
        assertNull(viewModel.uiState.value.dialog)
    }

    @Test
    fun reviewRefreshFailureIsNotFullSuccess() = runTest(dispatcher) {
        val operations = FakeOperations(
            importResult = CharacterDataOperationResult.SuccessWithReviewRefreshFailure("refresh"),
        )
        val files = FakeFiles(readBytes = encoded(listOf(character("Hero"))))
        val viewModel = viewModel(operations, files)
        collect(viewModel)
        viewModel.onImportDocumentSelected("content://archive")
        advanceUntilIdle()
        viewModel.onConfirmImportMode(CharacterDataImportMode.Replace)
        advanceUntilIdle()
        assertEquals(
            SettingsDialog.Error(SettingsError.ImportReviewRefreshFailed),
            viewModel.uiState.value.dialog,
        )
    }

    @Test
    fun readWriteAndResetFailuresAreNotSuccess() = runTest(dispatcher) {
        val files = FakeFiles(readError = IllegalStateException("read failed"))
        val viewModel = viewModel(FakeOperations(), files)
        collect(viewModel)
        viewModel.onImportDocumentSelected("content://archive")
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.dialog is SettingsDialog.Error)

        val exportOps = FakeOperations(
            exportResult = CharacterDataOperationResult.DatabaseFailure("export failed"),
        )
        val exportViewModel = viewModel(exportOps)
        collect(exportViewModel)
        exportViewModel.onExportClicked()
        advanceUntilIdle()
        assertEquals(
            SettingsDialog.Error(SettingsError.ExportFailed("export failed")),
            exportViewModel.uiState.value.dialog,
        )

        val resetOps = FakeOperations(
            resetResult = CharacterDataOperationResult.DatabaseFailure("reset failed"),
        )
        val resetViewModel = viewModel(resetOps)
        collect(resetViewModel)
        resetViewModel.onConfirmReset()
        advanceUntilIdle()
        assertEquals(
            SettingsDialog.Error(SettingsError.ResetFailed("reset failed")),
            resetViewModel.uiState.value.dialog,
        )
    }

    private fun TestScope.collect(viewModel: SettingsViewModel) {
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            viewModel.uiState.collect()
        }
    }

    private fun viewModel(
        operations: CharacterDataOperations,
        files: CharacterDataFileAccess = FakeFiles(),
    ) = SettingsViewModel(operations, files, MODEL)

    private fun encoded(characters: List<PortableCharacter>) =
        CharacterDataArchiveCodec.encode(characters, MODEL)

    private fun character(name: String) = PortableCharacter(
        name = name,
        mergedEmbedding = List(CharacterDataArchiveContract.EMBEDDING_DIMENSIONS) { 0f },
    )

    private companion object {
        const val MODEL = "eb2acdd29af1703388d3d0c04221add322bc9110/ccip-caformer-24-randaug-pruned"
    }
}

private class FakeOperations(
    busy: Boolean = false,
    var exportResult: CharacterDataOperationResult = CharacterDataOperationResult.Busy,
    var importResult: CharacterDataOperationResult = CharacterDataOperationResult.Success,
    var resetResult: CharacterDataOperationResult = CharacterDataOperationResult.Success,
) : CharacterDataOperations {
    override val isBusy: StateFlow<Boolean> = MutableStateFlow(busy)
    val exports = mutableListOf<Unit>()
    val imports = mutableListOf<CharacterDataImportMode>()
    var resets = 0

    override suspend fun exportArchive(): CharacterDataOperationResult {
        exports += Unit
        return exportResult
    }

    override suspend fun importArchive(
        characters: List<PortableCharacter>,
        mode: CharacterDataImportMode,
    ): CharacterDataOperationResult {
        imports += mode
        return importResult
    }

    override suspend fun resetInternalLibrary(): CharacterDataOperationResult {
        resets += 1
        return resetResult
    }
}

private class FakeFiles(
    var readBytes: ByteArray = ByteArray(0),
    var readError: Throwable? = null,
) : CharacterDataFileAccess {
    val reads = mutableListOf<String>()
    val writes = mutableListOf<String>()

    override fun write(uri: String, bytes: ByteArray) {
        writes += uri
    }

    override fun read(uri: String): ByteArray {
        reads += uri
        readError?.let { throw it }
        return readBytes
    }
}
