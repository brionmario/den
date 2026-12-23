package com.brionmario.den.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import kotlin.math.pow

class ProfilesTest {
    @get:Rule val tmp = TemporaryFolder()

    @Test
    fun startsWithOneProfileWhoseFilesAreWhereTheyAlwaysWere() {
        val store = ProfileStore(tmp.root)
        assertEquals(listOf("Guest"), store.state.value.profiles.map { it.name })
        assertEquals(tmp.root, store.folder(ProfileStore.FIRST_ID))
    }

    @Test
    fun aNewProfileIsKeptWithAFolderOfItsOwn() {
        val store = ProfileStore(tmp.root)
        val draft = store.draft()
        assertNotEquals(store.state.value.current.avatar, draft.avatar)
        assertEquals(Accent.Ink, draft.accent)
        store.save(draft.with(name = "  Sam  ", accent = Accent.Velvet))
        store.select(draft.id)
        val again = ProfileStore(tmp.root).state.value
        assertEquals("Sam", again.current.name)
        assertEquals(Accent.Velvet, again.current.accent)
        assertNotEquals(tmp.root, store.folder(draft.id))
    }

    @Test
    fun aProfileChoosesBetweenFiveAccentsStartingWithInk() {
        assertEquals(5, Accent.entries.size)
        assertEquals(Accent.Ink, Accent.entries.first())
    }

    @Test
    fun anEmptyNameIsNotSavedAndALongOneIsCut() {
        val store = ProfileStore(tmp.root)
        store.save(store.draft().with(name = "   "))
        assertEquals(1, store.state.value.profiles.size)
        store.save(store.draft().with(name = "x".repeat(50)))
        assertEquals(ProfileStore.NAME_LIMIT, store.state.value.profiles.last().name.length)
    }

    @Test
    fun removingTakesItsFilesButNeverTheFirstOrTheOneInUse() {
        val store = ProfileStore(tmp.root)
        val sam = store.draft().with(name = "Sam").also(store::save)
        File(store.folder(sam.id).apply { mkdirs() }, "library.json").writeText("{}")
        store.select(sam.id)
        assertFalse(store.remove(sam.id))
        assertFalse(store.remove(ProfileStore.FIRST_ID))
        store.select(ProfileStore.FIRST_ID)
        assertTrue(store.remove(sam.id))
        assertFalse(store.folder(sam.id).exists())
        assertTrue(tmp.root.exists())
        assertEquals(1, store.state.value.profiles.size)
    }

    @Test
    fun anUnknownAnimalOrAccentFallsBackAndABrokenFileStartsAgain() {
        val file = File(tmp.root, "profiles.json")
        file.writeText("""{"profiles":[{"id":"main","name":"Ann","avatar":"Dragon","theme":"Neon"}],"currentId":"gone"}""")
        val p = ProfileStore(tmp.root).state.value.current
        assertEquals("Ann", p.name)
        assertEquals(Avatar.Bear, p.avatar)
        assertEquals(Accent.Ink, p.accent)
        file.writeText("""{"profiles":[{"id":"main","name":"Ann","theme":"Ember"}],"currentId":"main"}""")
        assertEquals(Accent.Ember, ProfileStore(tmp.root).state.value.current.accent)
        file.writeText("not json")
        assertEquals("Guest", ProfileStore(tmp.root).state.value.current.name)
    }

    @Test
    fun theFirstOneIsTheGuestAlsoWhereItHadTheOldName() {
        File(tmp.root, "profiles.json").writeText("""{"profiles":[{"id":"main","name":"Me","avatar":"Owl"}],"currentId":"main"}""")
        assertEquals("Guest" to Avatar.Owl, ProfileStore(tmp.root).state.value.current.let { it.name to it.avatar })
    }

    @Test
    fun theComputersListTakesOverAndWhatWasntSentStays() {
        val store = ProfileStore(tmp.root)
        val sam = store.draft().with(name = "Sam").also(store::save)
        store.select(sam.id)
        assertTrue(store.state.value.unsent.isEmpty())
        store.become(mapOf("main" to "main", sam.id to "s1"), "pc")
        assertEquals(listOf("main", "s1") to "s1", store.state.value.run { profiles.map { it.id } to currentId })
        val guest = Profile("main", "Guest", Avatar.Bear, Accent.Ink)
        val s1 = Profile("s1", "Sam", Avatar.Fox, Accent.Ink)
        assertTrue(store.adopt(Everyone(listOf(guest, s1), emptyMap())).isEmpty())
        store.save(s1.with(name = "Samu"))
        store.adopt(Everyone(listOf(guest, s1), emptyMap()))
        assertEquals("Samu", ProfileStore(tmp.root).state.value.current.name)
        store.sent(store.state.value.unsent.single())
        assertEquals(listOf("s1"), store.adopt(Everyone(listOf(guest), emptyMap())))
        assertEquals("main", store.state.value.currentId)
    }

    @Test
    fun textCanBeReadInEveryThemeAndAccent() {
        fun light(c: Int) = listOf(16 to 0.2126, 8 to 0.7152, 0 to 0.0722).sumOf { (shift, weight) ->
            val v = ((c shr shift) and 0xFF) / 255.0
            weight * if (v <= 0.04045) v / 12.92 else ((v + 0.055) / 1.055).pow(2.4)
        }
        fun contrast(a: Int, b: Int): Double = (maxOf(light(a), light(b)) + 0.05) / (minOf(light(a), light(b)) + 0.05)
        for (theme in AppTheme.entries) for (a in Accent.entries) with(theme.colors(a)) {
            assertTrue("${a.name} button", contrast(accent, background) >= 4.5)
            assertTrue("${a.name} tonal button", contrast(text, wall) >= 4.5)
            assertTrue("${a.name} quiet text", contrast(muted, surfaceHigh) >= 4.5)
            assertTrue("${a.name} chip edge", contrast(outline, background) >= 3.0)
        }
    }
}
