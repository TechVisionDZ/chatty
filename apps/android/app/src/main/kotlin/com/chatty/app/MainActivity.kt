package com.chatty.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import com.chatty.app.core.designsystem.theme.GlobalSocialNetworkTheme
import com.chatty.app.feature.home.presentation.HomeRoute

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            GlobalSocialNetworkTheme {
                HomeRoute()
            }
        }
    }
}
