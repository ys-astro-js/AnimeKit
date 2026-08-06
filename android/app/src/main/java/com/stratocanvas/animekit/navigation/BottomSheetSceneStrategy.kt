package com.stratocanvas.animekit.navigation

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionLayout
import androidx.compose.animation.togetherWith
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.ModalBottomSheetProperties
import androidx.compose.material3.SheetState
import androidx.compose.material3.SheetValue
import androidx.compose.material3.rememberBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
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
import com.stratocanvas.animekit.core.designsystem.AnimeKitSharedTransitionProvider

@OptIn(ExperimentalMaterial3Api::class)
private data class BottomSheetDestination(
    val properties: ModalBottomSheetProperties,
    val stackId: String?,
)

@OptIn(ExperimentalMaterial3Api::class, ExperimentalSharedTransitionApi::class)
private data class BottomSheetScene<T : Any>(
    override val key: T,
    override val previousEntries: List<NavEntry<T>>,
    override val overlaidEntries: List<NavEntry<T>>,
    override val entries: List<NavEntry<T>>,
    private val activeEntry: NavEntry<T>,
    private val properties: ModalBottomSheetProperties,
    private val onBack: () -> Unit,
) : OverlayScene<T> {
    private lateinit var sheetState: SheetState

    override val content: @Composable () -> Unit = {
        sheetState = rememberBottomSheetState(initialValue = SheetValue.Hidden)
        val retainedEntries = remember { mutableMapOf<Any, NavEntry<T>>() }
        entries.forEach { entry -> retainedEntries[entry.contentKey] = entry }

        ModalBottomSheet(
            onDismissRequest = onBack,
            properties = properties,
            sheetState = sheetState,
        ) {
            SharedTransitionLayout {
                val sharedTransitionScope = this@SharedTransitionLayout
                AnimatedContent(
                    targetState = activeEntry.contentKey,
                    transitionSpec = {
                        (
                            EnterTransition.None togetherWith
                                ExitTransition.KeepUntilTransitionsFinished
                            ).apply { targetContentZIndex = 1f } using null
                    },
                    contentKey = { contentKey -> contentKey },
                    label = "bottom sheet destination",
                ) { contentKey ->
                    val entry = checkNotNull(retainedEntries[contentKey])
                    key(entry.contentKey) {
                        val lifecycleOwner = rememberLifecycleOwner()
                        CompositionLocalProvider(LocalLifecycleOwner provides lifecycleOwner) {
                            AnimeKitSharedTransitionProvider(
                                sharedTransitionScope = sharedTransitionScope,
                                animatedVisibilityScope = this@AnimatedContent,
                            ) {
                                entry.Content()
                            }
                        }
                    }
                }
            }
        }
    }

    override suspend fun onRemove() {
        if (::sheetState.isInitialized) sheetState.hide()
    }
}

@OptIn(ExperimentalMaterial3Api::class)
internal class BottomSheetSceneStrategy<T : Any> : SceneStrategy<T> {
    @Suppress("UNCHECKED_CAST")
    override fun SceneStrategyScope<T>.calculateScene(entries: List<NavEntry<T>>): Scene<T>? {
        val lastEntry = entries.lastOrNull() ?: return null
        val destination = lastEntry.metadata[BottomSheetKey] ?: return null
        val sheetEntries = if (destination.stackId == null) {
            listOf(lastEntry)
        } else {
            entries.takeLastWhile { entry ->
                entry.metadata[BottomSheetKey]?.stackId == destination.stackId
            }
        }
        val previousEntries = entries.dropLast(sheetEntries.size)

        return BottomSheetScene(
            key = sheetEntries.first().contentKey as T,
            previousEntries = previousEntries,
            overlaidEntries = previousEntries.takeLast(1),
            entries = sheetEntries,
            activeEntry = lastEntry,
            properties = destination.properties,
            onBack = onBack,
        )
    }

    companion object {
        fun bottomSheet(
            properties: ModalBottomSheetProperties = ModalBottomSheetProperties(),
            stackId: String? = null,
        ) = metadata {
            put(
                BottomSheetKey,
                BottomSheetDestination(
                    properties = properties,
                    stackId = stackId,
                ),
            )
        }

        private object BottomSheetKey : NavMetadataKey<BottomSheetDestination>
    }
}
