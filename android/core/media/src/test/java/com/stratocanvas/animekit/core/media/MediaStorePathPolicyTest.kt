package com.stratocanvas.animekit.core.media

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class MediaStorePathPolicyTest {
    @Test
    fun api29AndNewerExcludesManagedRelativePath() {
        assertEquals(
            MediaStorePathPolicy.Exclusion(
                selection = "(relative_path IS NULL OR relative_path NOT LIKE ?)",
                argument = "Pictures/AnimeKit/%",
            ),
            MediaStorePathPolicy.exclusion(29),
        )
    }

    @Test
    fun api28ExcludesManagedAbsolutePath() {
        assertEquals(
            MediaStorePathPolicy.Exclusion(
                selection = "_data NOT LIKE ?",
                argument = "%/Pictures/AnimeKit/%",
            ),
            MediaStorePathPolicy.exclusion(28),
        )
    }

    @Test
    fun managedCopyClassificationDoesNotExcludeSiblingPaths() {
        assertTrue(MediaStorePathPolicy.isManagedCopy("Pictures/AnimeKit/Character/"))
        assertTrue(MediaStorePathPolicy.isManagedCopy("pictures/animekit/Character/"))
        assertFalse(MediaStorePathPolicy.isManagedCopy("Pictures/AnimeKit Backup/"))
        assertFalse(MediaStorePathPolicy.isManagedCopy(null))
    }
}
