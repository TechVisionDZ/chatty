package chatty.techvisiondz.com

import android.app.Application
import chatty.techvisiondz.com.core.logging.AppLogger

class GlobalSocialNetworkApp : Application() {
    override fun onCreate() {
        super.onCreate()
        AppLogger.info(tag = "App", message = "Application process started")
    }
}
