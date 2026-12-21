package com.brionmario.den.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ReleasesTest {
    private val digest = "9cdef405ab8d2411eae00a8e6871d03dd0a8ef3225111e9fe4a43f80d1dffa27"

    private fun release(assets: String, tag: String = "v2.1.0") = json.parseToJsonElement(
        """
        {"tag_name":"$tag","name":"Den for Android TV 2.1.0",
         "body":"Den 2.1.0\r\n\r\nUpdates from inside the app.\r\n\r\n- **Check for updates:** in Settings › About.\r\n- Search opens faster. See [the guide](https://example.com/guide).\r\n\r\nRequires Android TV / Google TV 7.0 or later. Download `den-2.1.0.apk` below.\r\n\r\nSigning certificate SHA-256: `82:7C`",
         "assets":[$assets]}
        """,
    )

    private val apk = """{"name":"den.apk","size":2696572,"digest":"sha256:$digest",
        "browser_download_url":"https://github.com/brionmario/den/releases/download/v2.1.0/den.apk"}"""

    @Test
    fun readsTheTvApkAndItsChecksum() {
        val other = """{"name":"den-2.1.0.apk.sha256","size":83,"browser_download_url":"https://github.com/x"}"""
        val r = Releases.parse(release("$other,$apk"))!!
        assertEquals("2.1.0", r.version)
        assertEquals(2696572L, r.size)
        assertEquals(digest, r.sha256)
        assertEquals("https://github.com/brionmario/den/releases/download/v2.1.0/den.apk", r.apkUrl)
    }

    @Test
    fun noTvApkMeansNoRelease() {
        assertNull(Releases.parse(release("""{"name":"den-ipad-1.0.0.ipa","browser_download_url":"https://github.com/x"}""")))
        assertNull(Releases.parse(release("""{"name":"den.apk","browser_download_url":"http://github.com/x"}""")))
    }

    @Test
    fun aMissingOrOddDigestIsLeftOut() {
        val noDigest = apk.replace(""""digest":"sha256:$digest",""", "")
        assertNull(Releases.parse(release(noDigest))!!.sha256)
        assertNull(Releases.parse(release(apk.replace("sha256:", "sha512:")))!!.sha256)
    }

    @Test
    fun notesLosePlainMarkdownAndTheRepeatedTitle() {
        val r = Releases.parse(release(apk))!!
        assertEquals(
            listOf(
                "Updates from inside the app.",
                "• Check for updates: in Settings › About.",
                "• Search opens faster. See the guide.",
            ),
            r.notes,
        )
    }

    @Test
    fun italicsLoseTheirStarsButOtherStarsStay() {
        assertEquals(
            listOf("• Filters: (Crime, in Korean · 26 movies). Clear brings the rows back. 5 * 3 stays."),
            Releases.notes("- **Filters:** (*Crime, in Korean · 26 movies*). *Clear* brings the rows back. 5 * 3 stays.", null),
        )
    }

    @Test
    fun versionsCompareNumberByNumber() {
        assertTrue(Releases.isNewer("2.1.0", "2.0.0"))
        assertTrue(Releases.isNewer("2.10.0", "2.9.3"))
        assertTrue(Releases.isNewer("3", "2.9.9"))
        assertFalse(Releases.isNewer("2.0.0", "2.0.0"))
        assertFalse(Releases.isNewer("v2.0.0", "2.0"))
        assertFalse(Releases.isNewer("1.9.9", "2.0.0"))
        assertFalse(Releases.isNewer("2.0.0-beta", "2.0.0"))
    }
}
