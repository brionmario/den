package com.yeshandev.kinematv.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The same cases as FolderNameTests.swift, so a file gets the same title in every app. */
class FolderNameTest {
    @Test fun movies() {
        listOf(
            Triple("Tears of Steel (2012).mov", "Tears of Steel", 2012),
            Triple("Blade.Runner.2049.2017.1080p.BluRay.x264.mkv", "Blade Runner 2049", 2017),
            Triple("2012 (2009).mkv", "2012", 2009),
            Triple("1917.2019.2160p.mkv", "1917", 2019),
            Triple("Heat (1995)/heat-disc1.mkv", "Heat", 1995),
            Triple("Mr. Nobody (2009).mkv", "Mr. Nobody", 2009),
            Triple("Some.Film.1080p.WEB-DL.mkv", "Some Film", null),
            Triple("Holiday video.mp4", "Holiday video", null),
            Triple("1984.mkv", "1984", null),
        ).forEach { (path, title, year) -> assertEquals(FolderName(title, year), FolderName.parse(path)) }
    }

    @Test fun episodes() {
        mapOf(
            "The.Wire.S01E02.720p.mkv" to FolderName("The Wire", null, 1, 2),
            "The Wire/Season 1/S01E02 - The Detail.mkv" to FolderName("The Wire", null, 1, 2),
            "Fargo (2014)/Season 02/02 - Before the Law.mkv" to FolderName("Fargo", 2014, 2, 2),
            "Show/Specials/Episode 3.mkv" to FolderName("Show", null, 0, 3),
            "Show 3x04.avi" to FolderName("Show", null, 3, 4),
            "Doctor Who (2005) - s10e12.mkv" to FolderName("Doctor Who", 2005, 10, 12),
        ).forEach { (path, name) -> assertEquals(name, FolderName.parse(path)) }
    }

    @Test fun anImdbIdInTheNameIsKept() {
        assertEquals("tt1160419", FolderName.parse("Dune {imdb-tt1160419}/Dune.mkv").imdbId)
        assertEquals(FolderName("Dune", 2021, imdbId = "tt1160419"), FolderName.parse("Dune (2021) [tt1160419].mkv"))
    }

    @Test fun picksOnlyWhatIsCertain() {
        val dunes = listOf(
            TitleRef("tt1", Kind.Movie, "Dune", year = "1984"),
            TitleRef("tt2", Kind.Movie, "Dune", year = "2021"),
            TitleRef("tt3", Kind.Movie, "Dune: Part Two", year = "2024"),
        )
        assertEquals("tt2", FolderName.pick(FolderName("Dune", 2021), dunes)?.id)
        assertEquals("tt2", FolderName.pick(FolderName("Dune", 2020), dunes)?.id)
        assertEquals("tt3", FolderName.pick(FolderName("dune - part two"), dunes)?.id)
        // Two films share the name, or none has that year: no guess.
        assertNull(FolderName.pick(FolderName("Dune"), dunes))
        assertNull(FolderName.pick(FolderName("Dune", 2000), dunes))
        assertNull(FolderName.pick(FolderName("Dune", season = 1, episode = 1), dunes))
    }

    @Test fun accentsAndPunctuationDontCount() =
        assertEquals(FolderName.key("Amelie & Friends"), FolderName.key("Amélie and Friend's"))
}
