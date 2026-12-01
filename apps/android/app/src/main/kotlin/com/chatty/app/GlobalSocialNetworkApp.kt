package com.chatty.app

import android.app.Application
import com.chatty.app.core.logging.AppLogger

class GlobalSocialNetworkApp : Application() {
    override fun onCreate() {
        super.onCreate()
        AppLogger.info(tag = "App", message = "Application process started")
    }
}
