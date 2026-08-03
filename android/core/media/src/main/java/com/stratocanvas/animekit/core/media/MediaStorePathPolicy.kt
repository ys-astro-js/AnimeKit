package com.stratocanvas.animekit.core.media

internal object MediaStorePathPolicy {
    const val MANAGED_RELATIVE_PATH = "Pictures/AnimeKit/"

    data class Exclusion(val selection: String, val argument: String)

    fun exclusion(sdkInt: Int): Exclusion = if (sdkInt >= 29) {
        Exclusion(
            selection = "(relative_path IS NULL OR relative_path NOT LIKE ?)",
            argument = "$MANAGED_RELATIVE_PATH%",
        )
    } else {
        Exclusion(
            selection = "_data NOT LIKE ?",
            argument = "%/$MANAGED_RELATIVE_PATH%",
        )
    }

    fun isManagedCopy(relativePath: String?): Boolean =
        relativePath?.startsWith(MANAGED_RELATIVE_PATH, ignoreCase = true) == true
}
