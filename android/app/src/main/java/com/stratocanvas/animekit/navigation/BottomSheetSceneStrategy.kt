package com.stratocanvas.animekit.navigation

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.ModalBottomSheetProperties
import androidx.compose.material3.SheetValue
import androidx.compose.material3.rememberBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.rememberLifecycleOwner
import androidx.navigation3.runtime.NavEntry
import androidx.navigation3.runtime.NavMetadataKey
import androidx.navigation3.runtime.get
import androidx.navigation3.runtime.metadata
import androidx.navigation3.scene.OverlayScene
import androidx.navigation3.scene.Scene
import androidx.navigation3.scene.SceneStrategy
import androidx.navigation3.scene.SceneStrategyScope

internal enum class BottomSheetPresentation {
    Flexible,
    Expanded,
}

@OptIn(ExperimentalMaterial3Api::class)
private data class BottomSheetConfiguration(
    val presentation: BottomSheetPresentation,
    val properties: ModalBottomSheetProperties,
)

@OptIn(ExperimentalMaterial3Api::class)
private data class BottomSheetScene<T : Any>(
    override val key: T,
    override val previousEntries: List<NavEntry<T>>,
    override val overlaidEntries: List<NavEntry<T>>,
    override val entries: List<NavEntry<T>>,
    private val configuration: BottomSheetConfiguration,
    private val onBack: () -> Unit,
) : OverlayScene<T> {
    override val content: @Composable () -> Unit = {
        val enabledValues = when (configuration.presentation) {
            BottomSheetPresentation.Flexible -> setOf(
                SheetValue.Hidden,
                SheetValue.PartiallyExpanded,
                SheetValue.Expanded,
            )

            BottomSheetPresentation.Expanded -> setOf(
                SheetValue.Hidden,
                SheetValue.Expanded,
            )
        }
        val sheetState = rememberBottomSheetState(
            initialValue = SheetValue.Hidden,
            enabledValues = enabledValues,
        )
        val lifecycleOwner = rememberLifecycleOwner()

        ModalBottomSheet(
            onDismissRequest = onBack,
            sheetState = sheetState,
            properties = configuration.properties,
        ) {
            CompositionLocalProvider(LocalLifecycleOwner provides lifecycleOwner) {
                Box(
                    modifier = when (configuration.presentation) {
                        BottomSheetPresentation.Flexible -> Modifier
                        BottomSheetPresentation.Expanded -> Modifier.fillMaxHeight()
                    },
                ) {
                    entries.single().Content()
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
internal class BottomSheetSceneStrategy<T : Any> : SceneStrategy<T> {
    @Suppress("UNCHECKED_CAST")
    override fun SceneStrategyScope<T>.calculateScene(entries: List<NavEntry<T>>): Scene<T>? {
        val lastEntry = entries.lastOrNull() ?: return null
        val configuration = lastEntry.metadata[BottomSheetKey] ?: return null

        return BottomSheetScene(
            key = lastEntry.contentKey as T,
            previousEntries = entries.dropLast(1),
            overlaidEntries = entries.dropLast(1),
            entries = listOf(lastEntry),
            configuration = configuration,
            onBack = onBack,
        )
    }

    companion object {
        fun bottomSheet(
            presentation: BottomSheetPresentation = BottomSheetPresentation.Flexible,
            properties: ModalBottomSheetProperties = ModalBottomSheetProperties(),
        ) = metadata {
            put(
                BottomSheetKey,
                BottomSheetConfiguration(
                    presentation = presentation,
                    properties = properties,
                ),
            )
        }

        private object BottomSheetKey : NavMetadataKey<BottomSheetConfiguration>
    }
}
