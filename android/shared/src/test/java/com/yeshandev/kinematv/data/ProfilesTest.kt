package com.yeshandev.kinematv.data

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
        assertEquals(listOf("Me"), store.state.value.profiles.map { it.name })
        assertEquals(tmp.root, store.folder(ProfileStore.FIRST_ID))
    }

    @Test
    fun aNewProfileIsKeptWithAFolderOfItsOwn() {
        val store = ProfileStore(tmp.root)
        val draft = store.draft()
        assertNotEquals(store.state.value.current.avatar, draft.avatar)
        assertNotEquals(store.state.value.current.theme, draft.theme)
        store.save(draft.with(name = "  Sam  "))
        store.select(draft.id)
        val again = ProfileStore(tmp.root).state.value
        assertEquals("Sam", again.current.name)
        assertEquals(draft.theme, again.current.theme)
        assertNotEquals(tmp.root, store.folder(draft.id))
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
    fun anUnknownAnimalOrThemeFallsBackAndABrokenFileStartsAgain() {
        val file = File(tmp.root, "profiles.json")
        file.writeText("""{"profiles":[{"id":"main","name":"Ann","avatar":"Dragon","theme":"Neon"}],"currentId":"gone"}""")
        val p = ProfileStore(tmp.root).state.value.current
        assertEquals("Ann", p.name)
        assertEquals(Avatar.Bear, p.avatar)
        assertEquals(AppTheme.Dusk, p.theme)
        file.writeText("not json")
        assertEquals("Me", ProfileStore(tmp.root).state.value.current.name)
    }

    @Test
    fun textCanBeReadInEveryTheme() {
        fun light(c: Int) = listOf(16 to 0.2126, 8 to 0.7152, 0 to 0.0722).sumOf { (shift, weight) ->
            val v = ((c shr shift) and 0xFF) / 255.0
            weight * if (v <= 0.04045) v / 12.92 else ((v + 0.055) / 1.055).pow(2.4)
        }
        fun contrast(a: Int, b: Int): Double = (maxOf(light(a), light(b)) + 0.05) / (minOf(light(a), light(b)) + 0.05)
        for (t in AppTheme.entries) with(t.colors) {
            assertTrue("${t.label} button", contrast(accent, background) >= 4.5)
            assertTrue("${t.label} tonal button", contrast(text, wall) >= 4.5)
            assertTrue("${t.label} quiet text", contrast(muted, surfaceHigh) >= 4.5)
            assertTrue("${t.label} chip edge", contrast(outline, background) >= 3.0)
        }
    }
}
