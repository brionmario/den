package com.brionmario.den.data

import com.brionmario.den.model.Kind
import com.brionmario.den.model.TitleRef
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Two devices and the computer between them. The same cases as web/lib/kept.test.ts and KeptTests.swift. */
class KeptTest {
    private fun film(id: String) = TitleRef(id, Kind.Movie, "Film $id")
    private fun place(ms: Long, at: Long) = Progress(ms, 6_000_000, false, at)

    private class Device(var kept: Kept, var state: KeptState = KeptState()) {
        fun changes(now: Long) = state.changes(kept, now)
    }

    /** What den_kept.py does. */
    private class Computer {
        val all = LinkedHashMap<String, Pair<SharedRecord, Int>>()
        var rev = 0

        fun sync(d: Device, now: Long) {
            // There and back as JSON, as it goes.
            val pushed = d.changes(now).map { json.decodeFromString(SharedRecord.serializer(), json.encodeToString(SharedRecord.serializer(), it)) }
            val since = d.state.cursor.toIntOrNull() ?: 0
            val (refused, good) = pushed.partition { r -> all[r.key]?.let { it.first.at >= r.at } == true }
            good.forEach { all[it.key] = it to ++rev }
            val sent = good.map { it.key }
            val given = all.values.filter { (r, n) -> n > since && r.key !in sent || refused.any { it.key == r.key } }.map { it.first }
            d.state.follow(d.kept, pushed, given, rev.toString(), now).let { (kept, state) -> d.kept = kept; d.state = state }
        }
    }

    @Test fun twoDevicesEndUpWithTheSameAndThenHaveNothingToSay() {
        val computer = Computer()
        val a = Device(Kept(LibraryData(listOf(SavedTitle(film("tt1"), 5)), mapOf("tt1" to place(100, 10), "tt2:1:2" to place(900, 30))), listOf("heat", "dune")))
        val b = Device(Kept(
            LibraryData(listOf(SavedTitle(film("tt3"), 7)), mapOf("tt1" to place(500, 20), "tt2:1:2" to place(50, 9)), hiddenFromContinue = setOf("tt1"), history = listOf(HistoryEntry(film("tt1"), at = 20))),
            listOf("alien"), listOf(RequestList.Asked(film("tt9"), "Sam")),
        ))
        for (now in 100L..103) { computer.sync(a, now); computer.sync(b, now) }
        for (d in listOf(a, b)) with(d.kept) {
            assertEquals(listOf("tt3", "tt1"), library.titles.map { it.title.id })
            assertEquals(500L to 900L, library.progress["tt1"]?.positionMs to library.progress["tt2:1:2"]?.positionMs)
            assertEquals(setOf("tt1") to listOf("tt1"), library.hiddenFromContinue to library.history.map { it.title.id })
            assertEquals(listOf("alien", "dune", "heat"), searches.sorted())
            assertEquals(listOf("Sam"), asked.map { it.by })
            assertEquals(emptyList<SharedRecord>(), d.changes(200))
        }
    }

    @Test fun whatIsTakenAwayGoesEverywhereAndCanComeBack() {
        val computer = Computer()
        val a = Device(Kept(LibraryData(listOf(SavedTitle(film("tt1"), 5)), history = listOf(HistoryEntry(film("tt1"), at = 6))), asked = listOf(RequestList.Asked(film("tt9")))))
        val b = Device(Kept())
        computer.sync(a, 10); computer.sync(b, 11)
        assertEquals(1 to 1, b.kept.library.titles.size to b.kept.library.history.size)
        b.kept = Kept(news = listOf(RequestList.News(film("tt9"), 12)))
        computer.sync(b, 12); computer.sync(a, 13)
        assertTrue(with(a.kept) { library.titles.isEmpty() && library.history.isEmpty() && asked.isEmpty() && news.single().ref.id == "tt9" })
        a.kept = a.kept.copy(library = LibraryData(listOf(SavedTitle(film("tt1"), 14))), news = a.kept.news.map { it.copy(seen = true) })
        computer.sync(a, 14); computer.sync(b, 15)
        assertTrue(b.kept.library.titles.size == 1 && b.kept.news.single().seen)
        assertTrue(a.changes(20).isEmpty() && b.changes(20).isEmpty())
    }

    @Test fun somethingChangedWhileTheComputerAnsweredStaysAndGoesNext() {
        val (kept, state) = KeptState().follow(
            Kept(LibraryData(progress = mapOf("tt1" to place(300, 50)))), emptyList(), listOf(SharedRecord("place:tt1", 40, SharedValue(ms = 1, done = false))), "1", 60,
        )
        assertEquals(300L, kept.library.progress["tt1"]?.positionMs)
        assertEquals(listOf("place:tt1"), state.changes(kept, 61).map { it.key })
    }

    @Test fun aFullHistoryLosesItsOldestHereOnly() {
        val full = Kept(LibraryData(history = List(HISTORY_MAX) { HistoryEntry(film("tt$it"), at = 1000L - it) }))
        val (kept, state) = KeptState().let { it.follow(full, it.changes(full, 2000), emptyList(), "1", 2000) }
        val more = kept.copy(library = LibraryData(history = listOf(HistoryEntry(film("new"), at = 3000)) + kept.library.history.dropLast(1)))
        assertEquals(listOf("seen:new"), state.changes(more, 3001).map { it.key })
        assertEquals(HISTORY_MAX, state.changes(Kept(), 3002).count { it.value == null })
    }

    @Test fun titlesOnlyTheFolderKnowsHaveOneNameEverywhere() {
        val own = FolderLibrary.ID_PREFIX + "Movie|holiday|2019".encodeToByteArray().joinToString("") { "%02x".format(it) }
        assertEquals("folder|movie|holiday|2019", SharedTitle.shared(own))
        assertEquals("folder|movie|holiday|2019:1:2", SharedTitle.shared("$own:1:2"))
        for (id in listOf(own, "$own:1:2", "tt1:1:2", "tmdb:series:9")) assertEquals(id, SharedTitle.own(SharedTitle.shared(id)))
    }

    @Test fun aTitleTheBrowserFoundWithAPrivateAccountIsHiddenHereToo() {
        val given = json.decodeFromString(SharedRecord.serializer(), """{"key":"list:tt7","at":5,"value":{"title":{"id":"tt7","kind":"movie","name":"X","background":"b","score":7,"tmdb":9}}}""")
        val (kept, state) = KeptState().follow(Kept(), emptyList(), listOf(given), "1", 6)
        assertEquals(true, kept.library.titles.single().title.adult)
        assertTrue(state.changes(kept, 7).isEmpty())
    }
}
