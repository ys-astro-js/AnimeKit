package com.stratocanvas.animekit.feature.viewer

import com.stratocanvas.animekit.core.domain.PhotoViewerItem

fun resolveCurrentItemId(
    previousItems: List<PhotoViewerItem>,
    currentItemId: String,
    nextItems: List<PhotoViewerItem>,
): String? {
    if (nextItems.any { item -> item.id == currentItemId }) return currentItemId
    val oldIndex = previousItems.indexOfFirst { item -> item.id == currentItemId }
    if (oldIndex < 0) return nextItems.firstOrNull()?.id
    for (index in oldIndex - 1 downTo 0) {
        val candidateId = previousItems[index].id
        if (nextItems.any { item -> item.id == candidateId }) return candidateId
    }
    for (index in oldIndex + 1 until previousItems.size) {
        val candidateId = previousItems[index].id
        if (nextItems.any { item -> item.id == candidateId }) return candidateId
    }
    return null
}
