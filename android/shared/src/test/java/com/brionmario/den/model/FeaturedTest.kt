package com.brionmario.den.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class FeaturedTest {
    private val today = "2026-12-25"
    private fun film(id: String, released: String? = null) = TitleRef(id, Kind.Movie, id, released = released)

    @Test
    fun theNewestInTheFolderThatWasNotWatchedComesFirst() {
        val own = listOf(film("new"), film("older"))
        assertEquals("new", featured(own, listOf(film("popular")), { false }, today)?.id)
        assertEquals("older", featured(own, emptyList(), { it.id == "new" }, today)?.id)
        assertEquals("new", featured(own, listOf(film("popular")), { true }, today)?.id)
    }

    @Test
    fun withoutAFolderItIsTheFirstListedThatIsOut() {
        val listed = listOf(film("later", "2027-03-01"), film("out", "2026-11-01"))
        assertEquals("out", featured(emptyList(), listed, { true }, today)?.id)
        assertNull(featured(emptyList(), emptyList(), { false }, today))
    }
}
