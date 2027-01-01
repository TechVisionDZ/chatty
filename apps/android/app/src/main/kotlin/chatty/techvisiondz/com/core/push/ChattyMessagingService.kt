package chatty.techvisiondz.com.core.push

import chatty.techvisiondz.com.BuildConfig
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.logging.AppLogger
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/**
 * Receives FCM data messages and token refreshes for the Android app.
 *
 * Notification messages sent while the app is in the background are displayed
 * by the FCM SDK using the channel in the payload (see manifest default
 * `chatty_social`). Foreground messages and data-only messages are rendered
 * here with a PendingIntent that deep-links into the app.
 */
class ChattyMessagingService : FirebaseMessagingService() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    override fun onCreate() {
        super.onCreate()
        ChattyPushManager.ensureChannels(this)
    }

    override fun onNewToken(token: String) {
        super.onNewToken(token)
        if (!ChattyPushManager.isConfigured) return
        val context = applicationContext
        scope.launch {
            runCatching {
                ChattyRepository().registerDeviceToken(
                    token = token,
                    deviceId = android.provider.Settings.Secure.getString(
                        context.contentResolver,
                        android.provider.Settings.Secure.ANDROID_ID,
                    ) ?: "android_unknown",
                    appVersion = BuildConfig.VERSION_NAME,
                    locale = java.util.Locale.getDefault().toLanguageTag(),
                )
            }.onFailure {
                AppLogger.warn(tag = "Push", message = "onNewToken registration failed: ${it.message}")
            }
        }
    }

    override fun onMessageReceived(message: RemoteMessage) {
        super.onMessageReceived(message)
        ChattyPushManager.ensureChannels(this)
        if (!ChattyPushManager.notificationsPermitted(this)) return

        val data = message.data
        val title = message.notification?.title?.takeIf { it.isNotBlank() }
            ?: data["title"]?.takeIf { it.isNotBlank() }
            ?: "Chatty"
        val body = message.notification?.body?.takeIf { it.isNotBlank() }
            ?: data["body"]?.takeIf { it.isNotBlank() }
            ?: data["preview"]?.takeIf { it.isNotBlank() }
            ?: return
        val groupType = data["group_type"]
        val type = data["type"]
        val route = data["route"] ?: "notifications"
        ChattyPushManager.showNotification(
            context = this,
            title = title,
            body = body,
            route = route,
            notificationId = data["notification_id"],
            channelId = ChattyPushManager.channelFor(groupType, type),
        )
    }

    override fun onDestroy() {
        scope.coroutineContext[kotlinx.coroutines.Job]?.cancel()
        super.onDestroy()
    }
}
