package com.stratocanvas.animekit.core.designsystem

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LargeFlexibleTopAppBar
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.TopAppBarScrollBehavior
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

enum class AnimeKitTopAppBarSize {
    Large,
    Small,
    Inline,
}

enum class AnimeKitNavigationAction {
    None,
    Back,
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AnimeKitScreen(
    title: String,
    testTag: String,
    modifier: Modifier = Modifier,
    topAppBarSize: AnimeKitTopAppBarSize = AnimeKitTopAppBarSize.Inline,
    navigationAction: AnimeKitNavigationAction = AnimeKitNavigationAction.None,
    onNavigateBack: () -> Unit = {},
    navigationIcon: (@Composable () -> Unit)? = null,
    actions: @Composable RowScope.() -> Unit = {},
    bottomBar: @Composable () -> Unit = {},
    floatingActionButton: @Composable () -> Unit = {},
    snackbarHostState: SnackbarHostState? = null,
    content: @Composable (PaddingValues) -> Unit = { padding ->
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
        )
    },
) {
    val scrollBehavior = when (topAppBarSize) {
        AnimeKitTopAppBarSize.Large -> TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
        AnimeKitTopAppBarSize.Small,
        AnimeKitTopAppBarSize.Inline,
        -> null
    }
    Scaffold(
        modifier = modifier
            .appBarNestedScroll(scrollBehavior)
            .testTag(testTag),
        topBar = {
            when (topAppBarSize) {
                AnimeKitTopAppBarSize.Large -> LargeFlexibleTopAppBar(
                    title = { AppBarTitle(title) },
                    navigationIcon = {
                        navigationIcon?.invoke()
                            ?: NavigationIcon(navigationAction, onNavigateBack)
                    },
                    actions = actions,
                    scrollBehavior = scrollBehavior,
                )

                AnimeKitTopAppBarSize.Small,
                AnimeKitTopAppBarSize.Inline,
                -> TopAppBar(
                    title = { AppBarTitle(title) },
                    navigationIcon = {
                        navigationIcon?.invoke()
                            ?: NavigationIcon(navigationAction, onNavigateBack)
                    },
                    actions = actions,
                )
            }
        },
        bottomBar = bottomBar,
        floatingActionButton = floatingActionButton,
        snackbarHost = {
            if (snackbarHostState != null) SnackbarHost(snackbarHostState)
        },
        content = content,
    )
}

@Composable
fun AnimeKitBottomSheetContent(
    title: String,
    testTag: String,
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit = {},
) {
    Column(
        modifier = modifier
            .fillMaxWidth()
            .testTag(testTag)
            .padding(horizontal = 24.dp, vertical = 12.dp),
    ) {
        if (title.isNotEmpty()) {
            Text(
                text = title,
                modifier = Modifier.padding(bottom = 16.dp),
                style = MaterialTheme.typography.headlineSmall,
            )
        }
        content()
    }
}

@Composable
private fun AppBarTitle(title: String) {
    if (title.isEmpty()) return
    Text(
        text = title,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
    )
}

private fun Modifier.appBarNestedScroll(scrollBehavior: TopAppBarScrollBehavior?): Modifier {
    if (scrollBehavior == null) return this
    return nestedScroll(scrollBehavior.nestedScrollConnection)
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
                painter = painterResource(R.drawable.material_symbol_arrow_back_24),
                contentDescription = stringResource(R.string.navigate_back),
            )
        }
    }
}
