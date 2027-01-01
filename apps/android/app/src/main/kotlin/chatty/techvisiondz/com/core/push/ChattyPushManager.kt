package chatty.techvisiondz.com.core.push

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import chatty.techvisiondz.com.BuildConfig
import chatty.techvisiondz.com.MainActivity
import chatty.techvisiondz.com.R
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.logging.AppLogger
import com.google.android.gms.tasks.Task
import com.google.firebase.messaging.FirebaseMessaging
import kotlinx.coroutines.suspendCancellableCoroutine
import java.util.Locale
import kotlin.coroutines.resume

/**
 * Android FCM token lifecycle and notification helpers.
 *
 * Firebase stays disabled when no google-services.json was supplied at build
 * time (BuildConfig.FIREBASE_CONFIGURED is false), so debug builds and CI keep
 * working without any Firebase credentials.
 */
object ChattyPushManager {
    const val CHANNEL_MESSAGES = "chatty_messages"
    const val CHANNEL_SOCIAL = "chatty_social"
    const val CHANNEL_SECURITY = "chatty_security"
    const val ACTION_PUSH_CLICK = "CHATTY_PUSH_CLICK"
    const val EXTRA_ROUTE = "chatty_push_route"

    val isConfigured: Boolean get() = BuildConfig.FIREBASE_CONFIGURED

    fun ensureChannels(context: Context) {
        val manager = notificationManager(context) ?: return
        listOf(
            NotificationChannel(
                CHANNEL_MESSAGES,
                "Messages",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply { description = "Direct and group messages" },
            NotificationChannel(
                CHANNEL_SOCIAL,
                "Activity",
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply { description = "Followers, likes, comments, mentions and group activity" },
            NotificationChannel(
                CHANNEL_SECURITY,
                "Security and moderation",
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply { description = "Account, security and moderation alerts" },
        ).forEach { manager.createNotificationChannel(it) }
    }

    fun channelFor(groupType: String?, type: String?): String =
        when {
            groupType == "messages" || type == "message" -> CHANNEL_MESSAGES
            groupType == "system" || groupType == "moderation" ||
                type == "system" || type == "moderation" -> CHANNEL_SECURITY
            else -> CHANNEL_SOCIAL
        }

    fun notificationsPermitted(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
            return granted && notificationsEnabled(context)
        }
        return notificationsEnabled(context)
    }

    private fun notificationManager(context: Context): NotificationManager? =
        context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager

    private fun notificationsEnabled(context: Context): Boolean =
        notificationManager(context)?.areNotificationsEnabled() == true

    private suspend fun currentToken(): String? =
        suspendCancellableCoroutine { continuation ->
            FirebaseMessaging.getInstance().token
                .addOnSuccessListener { token -> continuation.resume(token) }
                .addOnFailureListener { error -> continuation.resume(null) }
        }

    private fun deviceId(context: Context): String =
        runCatching {
            Settings.Secure.getString(context.contentResolver, Settings.Secure.ANDROID_ID)
        }.getOrNull()?.takeIf { it.isNotBlank() } ?: "android_unknown"

    /**
     * Registers (or refreshes) the current FCM token for the signed-in user.
     * Safe to call on every app start: the server upserts by (platform, token).
     */
    suspend fun syncToken(context: Context, repo: ChattyRepository = ChattyRepository()) {
        if (!isConfigured) return
        val token = currentToken()
        if (token.isNullOrBlank()) return
        runCatching {
            repo.registerDeviceToken(
                token = token,
                deviceId = deviceId(context),
                appVersion = BuildConfig.VERSION_NAME,
                locale = Locale.getDefault().toLanguageTag(),
            )
        }.onFailure {
            AppLogger.warn(tag = "Push", message = "Token registration failed: ${it.message}")
        }
    }

    suspend fun unregisterCurrentToken(repo: ChattyRepository = ChattyRepository()) {
        if (!isConfigured) return
        val token = currentToken()
        if (token.isNullOrBlank()) return
        runCatching { repo.unregisterDeviceToken(token) }
    }

    fun showNotification(
        context: Context,
        title: String,
        body: String,
        route: String?,
        notificationId: String?,
        channelId: String,
    ) {
        if (!notificationsPermitted(context)) return
        ensureChannels(context)
        val intent = Intent(context, MainActivity::class.java).apply {
            action = ACTION_PUSH_CLICK
            putExtra(EXTRA_ROUTE, route ?: "notifications")
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            context,
            (notificationId ?: route ?: title).hashCode(),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(R.drawable.ic_launcher_foreground)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
        notificationManager(context)?.notify(
            notificationId?.hashCode() ?: 0,
            builder.build(),
        )
    }
}
