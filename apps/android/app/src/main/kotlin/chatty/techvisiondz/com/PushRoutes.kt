package chatty.techvisiondz.com

/**
 * Maps FCM data payloads / notification routes to in-app screens.
 *
 * The server sets `route` to values such as `messages/<id>`, `post/<id>`,
 * `u/<id>`, `c/<id>` or `notifications` (the same paths used by Web hash
 * routes). Unknown or empty routes fall back to Notifications.
 */
fun pushRouteToScreen(route: String?): ChattyScreen {
    val normalized = route.orEmpty().trim().trimStart('/').substringBefore('?').trimEnd('/')
    if (normalized.isEmpty()) return ChattyScreen.Notifications
    val segments = normalized.split('/').filter { it.isNotBlank() }
    val first = segments.firstOrNull()?.lowercase() ?: return ChattyScreen.Notifications
    val second = segments.getOrNull(1)
    return when {
        first == "messages" && !second.isNullOrBlank() -> ChattyScreen.Chat(second)
        first == "post" && !second.isNullOrBlank() -> ChattyScreen.PostDetail(second)
        first == "u" && !second.isNullOrBlank() -> ChattyScreen.Profile(second)
        first == "c" && !second.isNullOrBlank() -> ChattyScreen.CommunityDetail(second)
        first == "p" && !second.isNullOrBlank() -> ChattyScreen.PageDetail(second)
        first == "notifications" -> ChattyScreen.Notifications
        else -> ChattyScreen.Notifications
    }
}
