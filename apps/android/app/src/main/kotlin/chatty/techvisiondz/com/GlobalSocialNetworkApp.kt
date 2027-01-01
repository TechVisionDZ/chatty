package chatty.techvisiondz.com

import android.app.Application
import chatty.techvisiondz.com.core.logging.AppLogger
import chatty.techvisiondz.com.core.push.ChattyPushManager

class GlobalSocialNetworkApp : Application() {
    override fun onCreate() {
        super.onCreate()
        AppLogger.info(tag = "App", message = "Application process started")
        ChattyPushManager.ensureChannels(this)
    }
}
