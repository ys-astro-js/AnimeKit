package com.stratocanvas.animekit.core.designsystem

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LargeFlexibleTopAppBar
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag

enum class AnimeKitTopAppBarSize {
    Large,
    Inline,
}

enum class AnimeKitNavigationAction {
    None,
    Back,
    Close,
}

@Composable
fun AnimeKitScreen(
    title: String,
    testTag: String,
    modifier: Modifier = Modifier,
    topAppBarSize: AnimeKitTopAppBarSize = AnimeKitTopAppBarSize.Inline,
    navigationAction: AnimeKitNavigationAction = AnimeKitNavigationAction.None,
    onNavigateBack: () -> Unit = {},
    navigationContent: @Composable () -> Unit = {
        NavigationIcon(navigationAction, onNavigateBack)
    },
    actions: @Composable () -> Unit = {},
    content: @Composable (PaddingValues) -> Unit = { padding ->
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
        )
    },
) {
    Scaffold(
        modifier = modifier.testTag(testTag),
        topBar = {
            when (topAppBarSize) {
                AnimeKitTopAppBarSize.Large -> LargeFlexibleTopAppBar(
                    title = { Text(title) },
                    navigationIcon = navigationContent,
                    actions = { actions() },
                )

                AnimeKitTopAppBarSize.Inline -> TopAppBar(
                    title = { Text(title) },
                    navigationIcon = navigationContent,
                    actions = { actions() },
                )
            }
        },
        content = content,
    )
}

@Composable
private fun NavigationIcon(
    action: AnimeKitNavigationAction,
    onNavigateBack: () -> Unit,
) {
    when (action) {
        AnimeKitNavigationAction.None -> Unit
        AnimeKitNavigationAction.Back -> IconButton(onClick = onNavigateBack) {
            Icon(
                imageVector = Icons.AutoMirrored.Filled.ArrowBack,
                contentDescription = "뒤로 가기",
            )
        }

        AnimeKitNavigationAction.Close -> IconButton(onClick = onNavigateBack) {
            Icon(
                imageVector = Icons.Filled.Close,
                contentDescription = "닫기",
            )
        }
    }
}
