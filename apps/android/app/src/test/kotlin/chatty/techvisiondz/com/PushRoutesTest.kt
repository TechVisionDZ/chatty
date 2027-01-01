package chatty.techvisiondz.com

import org.junit.Assert.assertEquals
import org.junit.Test

class PushRoutesTest {
    @Test
    fun mapsKnownRoutesToScreens() {
        assertEquals(ChattyScreen.Chat("conv-1"), pushRouteToScreen("messages/conv-1"))
        assertEquals(ChattyScreen.PostDetail("post-1"), pushRouteToScreen("post/post-1"))
        assertEquals(ChattyScreen.Profile("user-1"), pushRouteToScreen("/u/user-1?tab=posts"))
        assertEquals(ChattyScreen.CommunityDetail("group-1"), pushRouteToScreen("c/group-1"))
        assertEquals(ChattyScreen.PageDetail("page-1"), pushRouteToScreen("p/page-1"))
        assertEquals(ChattyScreen.Notifications, pushRouteToScreen("notifications"))
    }

    @Test
    fun fallsBackToNotificationsForUnknownOrMissingRoutes() {
        assertEquals(ChattyScreen.Notifications, pushRouteToScreen(null))
        assertEquals(ChattyScreen.Notifications, pushRouteToScreen(""))
        assertEquals(ChattyScreen.Notifications, pushRouteToScreen("messages"))
        assertEquals(ChattyScreen.Notifications, pushRouteToScreen("unknown/123"))
    }
}
