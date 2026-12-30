package com.brionmario.den.data

import com.brionmario.den.model.Kind
import com.brionmario.den.model.TitleRef
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** The same rules as RequestTests.swift. */
class RequestListTest {
    @get:Rule val dir = TemporaryFolder()
    private val dune = TitleRef("tmdb:438631", Kind.Movie, "Dune", year = "2021")
    private val heat = TitleRef("tt0113277", Kind.Movie, "Heat", year = "1995")
    private val RequestList.now get() = state.value

    @Test fun readsTheListWithWhatANewerServerAdds() {
        val q = json.decodeFromString(QueuedRequest.serializer(), """{"id":"b","state":"choose","progress":41.7,"mine":true,"choices":[{"key":"1","name":"Dune.mkv","size":4200000000,"about":"54 seeders · 1080p"},{"key":"2","name":"Dune 2.mkv","size":null}]}""")
        assertEquals(listOf(4_200_000_000, null), q.choices.map { it.size })
        assertEquals(listOf("54 seeders · 1080p", null), q.choices.map { it.line })
        assertEquals("Another movie · 1 seeder", RequestChoice("1", "A", other = "movie", about = "1 seeder").line)
        assertEquals(41, q.percent)
    }

    @Test fun saysHowEachIsComingAlong() {
        fun at(id: String, vararg queue: QueuedRequest) = RequestList.State(queue = queue.toList()).stage(id)
        val queue = arrayOf(
            QueuedRequest("a", "working", 40.0), QueuedRequest("b", "working"), QueuedRequest("c", "waiting"), QueuedRequest("d", "failed"),
            QueuedRequest("e", "choose"), QueuedRequest("f", "missing"), QueuedRequest("g", "done"), QueuedRequest("h", "later"),
        )
        assertEquals(RequestStage("Getting it", RequestStage.Bar.At(40), step = 1), at("a", *queue))
        assertEquals("Getting it · 40%", at("a", *queue).line())
        assertEquals(RequestStage("Looking for it", RequestStage.Bar.Moving, step = 0), at("b", *queue))
        assertEquals(RequestStage("Waiting, 2 ahead of it", RequestStage.Bar.At(0), step = 0), at("c", *queue))
        assertNull(at("c", *queue).percent)
        assertTrue(at("d", *queue).failed && at("e", *queue).choose)
        assertEquals("Not found yet. Den keeps looking.", at("f", *queue).words)
        assertEquals(RequestStage("Adding it to your folder", RequestStage.Bar.Moving, step = 2), at("g", *queue))
        assertEquals("On the request list", at("h", *queue).words)
        assertEquals("On the request list", at("z", *queue).words)
        assertEquals("On the request list", RequestList.State().stage("a").words)
        assertEquals("Starting", at("a", QueuedRequest("a", "waiting")).words)
        assertEquals(RequestStage("Getting it", RequestStage.Bar.Moving, step = 1), at("a", QueuedRequest("a", "working", 0.0)))
        assertEquals(2, at("a", QueuedRequest("a", "working", 100.0)).step)
    }

    @Test fun saysAboutHowLongIsLeft() {
        val pace = RequestPace()
        assertNull(pace.left(10, 0))
        assertNull(pace.left(11, 60_000))
        assertEquals("About 8 minutes left", pace.left(20, 60_000))
        assertEquals("Less than a minute left", pace.left(95, 60_000))
        // It started over.
        assertNull(pace.left(5, 70_000))
        assertNull(pace.left(null))
    }

    @Test fun aClosedPrivateAccountShowsNothingItAskedFor() {
        val list = RequestList(null)
        list.hide(true)
        list.add(dune, "")
        list.follow(listOf(QueuedRequest(dune.id, "choose", choices = listOf(RequestChoice("1", "A")))))
        assertTrue(list.now.waiting.isEmpty() && list.now.unseen == 0 && !list.now.worthALook && list.choiceToOffer(null, false) == null)
        assertTrue(list.arrive(listOf(FolderTitle(dune, emptyList()))).isEmpty())
        list.hide(false)
        assertEquals(1, list.arrive(listOf(FolderTitle(dune, emptyList()))).size)
        list.hide(true)
        assertTrue(list.now.ready.isEmpty())
    }

    @Test fun whatArrivesBecomesNewsUnderTheFoldersOwnTitle() {
        val list = RequestList(null)
        list.add(dune, "Ana")
        list.add(dune, "Ana")
        list.add(heat, "")
        assertEquals(2, list.now.waiting.size)
        // Another film of the same name isn't the one asked for.
        assertTrue(list.arrive(listOf(FolderTitle(TitleRef("tt0087182", Kind.Movie, "Dune", year = "1984"), emptyList()))).isEmpty())
        val (asked, ready) = list.arrive(listOf(FolderTitle(TitleRef("tt1160419", Kind.Movie, "Dune", year = "2021"), emptyList()))).single()
        assertEquals(listOf("tmdb:438631", "Ana", "tt1160419"), listOf(asked.ref.id, asked.by, ready.ref.id))
        assertTrue(list.now.waiting.single().ref == heat && list.now.unseen == 1)
        list.see()
        assertTrue(list.now.unseen == 0 && list.now.ready.size == 1)
        list.clearNews()
        assertTrue(list.now.ready.isEmpty())
    }

    @Test fun anotherTitleThatWasChosenIsTheOneThatIsReady() {
        val list = RequestList(null)
        list.add(dune, "")
        val path = "Show/Season 01/Show S01E01.mkv"
        list.follow(listOf(QueuedRequest(dune.id, "done", became = path)))
        val show = TitleRef("tt0000009", Kind.Series, "Show")
        assertTrue(list.arrive(listOf(FolderTitle(show, emptyList()))).isEmpty())
        assertEquals(Wanted(show), list.arrive(listOf(FolderTitle(show, listOf(FolderTitle.Item(FolderFile("f", path, 1, 1), 1, 1))))).single().second)
    }

    @Test
    fun `choices are in sections by where they come from`() {
        fun one(key: String, source: String? = null) = RequestChoice(key, key, source = source)
        fun seen(vararg choices: RequestChoice) = RequestChoice.sections(choices.toList()).map { s -> s.name + ":" + s.choices.joinToString("") { it.key } }
        assertEquals(listOf("Commons:ac", "Archive:b"), seen(one("a", "Commons"), one("b", "Archive"), one("c", "Commons")))
        assertEquals(listOf(":ab"), seen(one("a"), one("b")))
        assertEquals(listOf("Archive:b", "Other:ac"), seen(one("a"), one("b", "Archive"), one("c")))
    }

    @Test fun saysWhetherTheTitleItselfIsAmongTheChoices() {
        val other = RequestChoice("1", "A", other = "series")
        val same = RequestChoice("2", "B")
        assertTrue(RequestChoice.words("Dune", listOf(other)).startsWith("Den couldn't find Dune."))
        assertEquals("There is more than one Dune.", RequestChoice.words("Dune", listOf(other, same)))
        assertTrue(other.otherWords == "Another show" && same.otherWords == null)
    }

    @Test fun countsFailuresOnceAndChoicesUntilOneIsMade() {
        val list = RequestList(null)
        list.add(dune, "")
        list.add(heat, "")
        list.follow(listOf(QueuedRequest(dune.id, "failed"), QueuedRequest(heat.id, "choose", choices = listOf(RequestChoice("1", "A"), RequestChoice("2", "B"))), QueuedRequest("other", "failed")))
        assertEquals(2, list.now.unseen)
        list.see()
        assertEquals(1, list.now.unseen)
        // Its turn comes when the popup about something else has closed, and it opens by itself once.
        assertNull(list.choiceToOffer(null, true))
        assertEquals(Wanted(heat), list.choiceToOffer(null, false))
        assertNull(list.choiceToOffer(null, false))
        list.chosen(heat.id)
        assertTrue(list.now.unseen == 0 && list.now.stage(heat.id).words == "Starting")
        // One that is tried again and fails again is new.
        list.follow(listOf(QueuedRequest(dune.id, "working")))
        list.see()
        list.follow(listOf(QueuedRequest(dune.id, "failed")))
        assertEquals(1, list.now.unseen)
    }

    @Test fun aChoiceOpensInThePopupThatFollowsItsTitle() {
        val list = RequestList(null)
        list.add(heat, "")
        list.follow(listOf(QueuedRequest(heat.id, "choose", choices = listOf(RequestChoice("1", "A")))))
        assertEquals(Wanted(heat), list.choiceToOffer(heat.id, true))
    }

    @Test fun asksMoreOftenWhileSomethingIsUnderWay() {
        val list = RequestList(null)
        assertFalse(list.now.worthALook)
        list.add(dune, "")
        assertTrue(list.now.pauseMs(true) == 60_000L && list.now.worthALook)
        list.follow(listOf(QueuedRequest(dune.id, "waiting"), QueuedRequest("other", "working")))
        assertTrue(list.now.pauseMs(false) == 10_000L && list.now.pauseMs(true) == 2_000L && !list.now.worthALook)
        list.follow(listOf(QueuedRequest(dune.id, "working")))
        assertEquals(2_000L, list.now.pauseMs(false))
        list.follow(listOf(QueuedRequest(dune.id, "done")))
        assertTrue(list.now.worthALook)
        list.follow(emptyList())
        assertTrue(list.now.worthALook)
    }

    @Test fun isKeptForItsComputerOnly() {
        val list = RequestList(dir.root)
        list.belong("abc")
        list.add(dune, "Ana")
        list.follow(listOf(QueuedRequest(dune.id, "working")))
        val again = RequestList(dir.root)
        assertTrue(again.now.waiting == list.now.waiting && again.now.queue == null)
        again.belong("other")
        assertTrue(again.now.waiting.isEmpty())
        again.add(heat, "")
        again.belong(null)
        assertTrue(again.now.waiting.isEmpty())
    }

    private val show = TitleRef("tt0000009", Kind.Series, "Show", year = "2020")
    private fun own(vararg at: Pair<Int, Int>) = listOf(FolderTitle(show, at.map { FolderTitle.Item(FolderFile("$it", "$it", 1, 1), it.first, it.second) }))

    @Test fun namesEachPartOfAShow() {
        val parts = listOf(Part(), Part(4), Part(4, 2), Part(0))
        assertEquals(listOf("tt1", "tt1:4", "tt1:4:2", "tt1:0"), parts.map { it.key("tt1") })
        assertEquals(listOf("Show", "Show: Season 4", "Show: Season 4, episode 2", "Show: Specials"), parts.map { it.named("Show") })
        assertEquals(listOf(Part(4, 2), Part(4), Part()), Part(4, 2).choices)
        assertEquals(Part(1, 1), Part().choices[0])
    }

    @Test fun eachPartOfAShowIsFollowedAndArrivesByItself() {
        val list = RequestList(null)
        list.add(show, "", Part(4), had = 1)
        list.add(show, "", Part(4, 2))
        list.add(show, "", Part(4, 2))
        assertEquals(listOf("tt0000009:4", "tt0000009:4:2"), list.now.waiting.map { it.key })
        assertEquals("tt0000009:4:2", list.now.coming(show, Part(4, 2))?.key)
        assertEquals("tt0000009:4", list.now.coming(show, Part(4, 3))?.key)
        assertNull(list.now.coming(show, Part(1, 1)))
        list.follow(listOf(QueuedRequest("tt0000009:4", "working"), QueuedRequest("tt0000009:4:2", "waiting")))
        assertTrue(list.arrive(own(4 to 1)).isEmpty())
        assertEquals(listOf(Wanted(show, Part(4, 2))), list.arrive(own(4 to 1, 4 to 2)).map { it.second })
        list.follow(listOf(QueuedRequest("tt0000009:4", "done")))
        assertTrue(list.arrive(own(1 to 1)).isEmpty())
        assertEquals(listOf("tt0000009:4"), list.arrive(own(4 to 1, 4 to 2)).map { it.first.key })
        assertTrue(list.now.waiting.isEmpty())
        assertEquals(setOf("tt0000009:4", "tt0000009:4:2"), list.now.ready.map { it.key }.toSet())
    }

    @Test fun whatWasTakenOffTheListIsForgottenAtTheSecondLook() {
        val list = RequestList(null)
        list.add(show, "")
        list.add(show, "", Part(4))
        list.follow(listOf(QueuedRequest("tt0000009:4", "working")))
        assertTrue(list.forgetLost().isEmpty())
        list.looked()
        assertTrue(list.now.waiting.size == 2 && list.now.pauseMs(false) == 2_000L)
        assertEquals(listOf(Wanted(show)), list.forgetLost())
        assertEquals(listOf("tt0000009:4"), list.now.waiting.map { it.key })
        // Nothing works through the list, so it can't tell. Nor does one look count.
        list.follow(null)
        list.looked()
        assertTrue(list.forgetLost().isEmpty())
        list.follow(emptyList())
        list.looked()
        list.follow(listOf(QueuedRequest("tt0000009:4", "waiting")))
        assertTrue(list.forgetLost().isEmpty() && list.now.waiting.size == 1)
    }

    @Test fun aSeasonIsHereWhenTheComputerIsDoneOrMoreWasAdded() {
        val list = RequestList(null)
        list.add(show, "", had = 1)
        assertTrue(list.arrive(own(1 to 1, 1 to 2)).isEmpty())  // Nothing was heard yet.
        list.follow(listOf(QueuedRequest(show.id, "missing")))
        assertTrue(list.arrive(own(1 to 1)).isEmpty())
        assertEquals(1, list.arrive(own(1 to 1, 1 to 2)).size)
    }
}
