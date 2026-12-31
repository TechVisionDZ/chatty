package chatty.techvisiondz.com.feature.settings

import chatty.techvisiondz.com.feature.settings.presentation.NotificationCategoryLabels
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class NotificationCategoriesTest {
    @Test
    fun exposesSupportedNotificationCategories() {
        val keys = NotificationCategoryLabels.map { it.first }
        assertEquals(
            listOf(
                "messages",
                "likes",
                "comments",
                "follows",
                "communities",
                "mentions",
                "reposts",
                "system",
                "friends",
                "jobs",
                "moderation",
            ),
            keys,
        )
        assertEquals(keys.size, keys.toSet().size)
        assertTrue(NotificationCategoryLabels.all { it.second.isNotBlank() })
    }
}
