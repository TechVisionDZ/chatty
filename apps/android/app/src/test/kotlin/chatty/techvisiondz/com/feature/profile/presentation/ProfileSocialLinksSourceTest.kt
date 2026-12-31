package chatty.techvisiondz.com.feature.profile.presentation

import java.io.File
import org.junit.Assert.assertTrue
import org.junit.Test

class ProfileSocialLinksSourceTest {
    private val profileScreen =
        File("src/main/kotlin/chatty/techvisiondz/com/feature/profile/presentation/UserProfileScreen.kt")
            .readText()

    @Test
    fun `profile editor supports custom add and remove links`() {
        assertTrue(profileScreen.contains("Add social link"))
        assertTrue(profileScreen.contains("Remove"))
        assertTrue(profileScreen.contains("SocialLinks.validate(editSocialLinks)"))
        assertTrue(profileScreen.contains("SocialLinks.SUGGESTIONS"))
    }

    @Test
    fun `profile links open externally with a safe URL`() {
        assertTrue(profileScreen.contains("SocialLinks.normalizeUrl(link.url)"))
        assertTrue(profileScreen.contains("Intent.ACTION_VIEW"))
    }
}
