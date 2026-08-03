package com.stratocanvas.animekit.feature.analysis

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import com.stratocanvas.animekit.core.designsystem.AnimeKitBottomSheetContent

@Composable
fun AnalysisStatusScreen(modifier: Modifier = Modifier) {
    AnimeKitBottomSheetContent(
        title = stringResource(R.string.analysis_status_title),
        testTag = "analysis-status",
        modifier = modifier,
    )
}

@Composable
fun AnalysisUnresolvedClusterScreen(modifier: Modifier = Modifier) {
    AnimeKitBottomSheetContent(
        title = stringResource(R.string.unresolved_cluster_title),
        testTag = "analysis-unresolved-cluster",
        modifier = modifier,
    )
}
