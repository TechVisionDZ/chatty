package chatty.techvisiondz.com.core.util

import chatty.techvisiondz.com.core.model.SocialLink
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SocialLinksTest {
    @Test
    fun `normalizes urls and adds https to a bare domain`() {
        assertEquals("https://example.com/user", SocialLinks.normalizeUrl("  https://Example.COM/user  ").url)
        assertEquals("https://example.com/", SocialLinks.normalizeUrl("example.com").url)
    }

    @Test
    fun `rejects unsafe and invalid urls`() {
        listOf(
            "javascript:alert(1)",
            "data:text/html,<h1>x</h1>",
            "vbscript:msgbox(1)",
            "ftp://example.com/file",
            "not a url",
            "",
        ).forEach { raw ->
            assertFalse("Expected rejection for $raw", SocialLinks.normalizeUrl(raw).ok)
            assertNotNull(SocialLinks.normalizeUrl(raw).error)
        }
    }

    @Test
    fun `parses legacy object links and skips unsafe values`() {
        val raw = Json.parseToJsonElement(
            """{"facebook":"https://facebook.com/chatty","x":"x.com/chatty","custom_site":"https://example.com","unsafe":"javascript:alert(1)"}""",
        )
        assertEquals(
            listOf(
                SocialLink("Facebook", "https://facebook.com/chatty"),
                SocialLink("X", "https://x.com/chatty"),
                SocialLink("Custom Site", "https://example.com/"),
            ),
            SocialLinks.parse(raw),
        )
    }

    @Test
    fun `parses array links with custom platforms`() {
        val raw = Json.parseToJsonElement(
            """[{"platform":"Bluesky","url":"https://bsky.app/profile/chatty"},{"platform":"My Blog","url":"https://blog.example.com"},{"platform":"Bad","url":"data:text/html,x"}]""",
        )
        assertEquals(
            listOf(
                SocialLink("Bluesky", "https://bsky.app/profile/chatty"),
                SocialLink("My Blog", "https://blog.example.com/"),
            ),
            SocialLinks.parse(raw),
        )
    }

    @Test
    fun `validates editor rows and ignores empty rows`() {
        val (links, error) = SocialLinks.validate(
            listOf(
                SocialLink("Mastodon", "mastodon.social/@chatty"),
                SocialLink("", ""),
                SocialLink("X", "https://x.com/chatty"),
            ),
        )
        assertNull(error)
        assertEquals(
            listOf(
                SocialLink("Mastodon", "https://mastodon.social/@chatty"),
                SocialLink("X", "https://x.com/chatty"),
            ),
            links,
        )
        assertNotNull(SocialLinks.validate(listOf(SocialLink("", "https://x.com"))).second)
        assertNotNull(SocialLinks.validate(listOf(SocialLink("Bad", "javascript:alert(1)"))).second)
        assertNotNull(SocialLinks.validate(listOf(SocialLink("x".repeat(41), "https://x.com"))).second)
    }

    @Test
    fun `limits the number of links`() {
        val rows = (0..SocialLinks.MAX_LINKS).map { index ->
            SocialLink("Site $index", "https://example.com/$index")
        }
        assertNotNull(SocialLinks.validate(rows).second)
        assertTrue(SocialLinks.validate(rows.take(SocialLinks.MAX_LINKS)).second == null)
    }
}
