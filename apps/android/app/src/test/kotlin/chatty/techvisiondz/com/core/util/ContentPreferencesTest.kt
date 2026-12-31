package chatty.techvisiondz.com.core.util

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ContentPreferencesTest {
    @Test
    fun `keeps the 18 built-in interest keys required by the server`() {
        assertEquals(
            listOf(
                "technology",
                "ai",
                "programming",
                "science",
                "education",
                "business",
                "entrepreneurship",
                "gaming",
                "sports",
                "health",
                "culture",
                "news",
                "photography",
                "design",
                "entertainment",
                "travel",
                "personal_development",
                "lifestyle",
            ),
            ContentPreferencesCatalog.interestOptions.map { it.key },
        )
    }

    @Test
    fun `includes every hidden category and filter strength supported by the server`() {
        assertEquals(
            listOf(
                "immoral",
                "inappropriate",
                "offensive",
                "explicit",
                "violent",
                "abusive",
                "spam",
                "low_quality",
                "unrelated",
            ),
            ContentPreferencesCatalog.hiddenCategoryOptions.map { it.key },
        )
        assertEquals(
            listOf("off", "low", "medium", "high"),
            ContentPreferencesCatalog.filterStrengthOptions.map { it.key },
        )
    }

    @Test
    fun `validates custom interests like the database`() {
        val ok = ContentPreferencesCatalog.validateCustomInterest("  Robotics ")
        assertEquals("Robotics", ok.first)
        assertNull(ok.second)
        assertTrue(ContentPreferencesCatalog.validateCustomInterest("").second?.contains("Enter") == true)
        assertTrue(
            ContentPreferencesCatalog.validateCustomInterest("a".repeat(41)).second?.contains("40") == true,
        )
        assertTrue(
            ContentPreferencesCatalog.validateCustomInterest("bad<script>").second
                ?.contains("unsupported") == true,
        )
    }

    @Test
    fun `web and android option keys match migration 22`() {
        val root = File("../../..")
        val migration = File(root, "supabase/migrations/20260301000022_content_preferences_recommendations.sql")
        val webOptions = File(root, "apps/web/src/features/recommendations/options.ts")
        assertTrue("Migration 22 is missing: ${migration.absolutePath}", migration.isFile)
        assertTrue("Web options are missing: ${webOptions.absolutePath}", webOptions.isFile)
        val sql = migration.readText()
        val web = webOptions.readText()

        val interests = ContentPreferencesCatalog.interestOptions.map { it.key }
        val categories = ContentPreferencesCatalog.hiddenCategoryOptions.map { it.key }
        interests.forEach { key ->
            assertTrue("Migration must validate interest $key", sql.contains("'$key'"))
            assertTrue("Web options must include interest $key", web.contains("key: '$key'"))
        }
        categories.forEach { key ->
            assertTrue("Migration must validate hidden category $key", sql.contains("'$key'"))
            assertTrue("Web options must include hidden category $key", web.contains("key: '$key'"))
        }
    }
}
