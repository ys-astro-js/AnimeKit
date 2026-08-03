package com.stratocanvas.animekit.feature.analysis

import androidx.compose.runtime.Composable
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen

@Composable
fun AnalysisStatusScreen(onClose: () -> Unit) {
    AnimeKitScreen(
        title = "사진 정리",
        testTag = "analysis-status",
        navigationAction = AnimeKitNavigationAction.Close,
        onNavigateBack = onClose,
    )
}

@Composable
fun AnalysisUnresolvedClusterScreen(onNavigateBack: () -> Unit) {
    AnimeKitScreen(
        title = "검토 필요",
        testTag = "analysis-unresolved-cluster",
        navigationAction = AnimeKitNavigationAction.Back,
        onNavigateBack = onNavigateBack,
    )
}
