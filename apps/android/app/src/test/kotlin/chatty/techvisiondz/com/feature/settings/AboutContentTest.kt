package chatty.techvisiondz.com.feature.settings

import java.io.File
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AboutContentTest {
    private val legalScreens =
        File("src/main/kotlin/chatty/techvisiondz/com/feature/settings/presentation/LegalScreens.kt")
            .readText()

    @Test
    fun `about screen shows logo, heading, version, description and developer`() {
        assertTrue(legalScreens.contains("ScreenHeader(title = \"About Chatty\""))
        assertTrue(legalScreens.contains("R.drawable.chatty_android_logo"))
        assertTrue(legalScreens.contains("Version \${BuildConfig.VERSION_NAME}"))
        assertTrue(legalScreens.contains("Chatty is a modern social network for sharing posts, stories, pages and groups"))
        assertTrue(legalScreens.contains("Developer: TECH VISION DZ"))
    }

    @Test
    fun `about screen does not show owner or source licences`() {
        assertFalse(legalScreens.contains("Younes Meliani"))
        assertFalse(legalScreens.contains("Owned by"))
        assertFalse(legalScreens.contains("Open-source licences"))
        assertFalse(legalScreens.contains("Source Licences"))
    }
}
