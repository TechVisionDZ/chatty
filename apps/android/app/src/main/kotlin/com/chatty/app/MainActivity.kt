package com.chatty.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Card
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.chatty.app.core.designsystem.theme.GlobalSocialNetworkTheme
import com.chatty.app.core.network.SupabaseClientInstance
import com.chatty.app.feature.auth.presentation.AuthRoute
import com.chatty.app.feature.auth.presentation.AuthViewModel
import com.chatty.app.feature.profile.presentation.UserProfileRoute

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            GlobalSocialNetworkTheme {
                ChattyApp()
            }
        }
    }
}

/** Chooses between setup instructions, authentication, and the signed-in profile. */
@Composable
fun ChattyApp(authViewModel: AuthViewModel = viewModel()) {
    if (!SupabaseClientInstance.isConfigured) {
        ConfigurationScreen()
        return
    }
    val uiState by authViewModel.uiState.collectAsStateWithLifecycle()
    val user = uiState.currentUser
    if (user == null) {
        AuthRoute(viewModel = authViewModel)
    } else {
        UserProfileRoute(userId = user.id, onSignOut = authViewModel::logout)
    }
}

@Composable
private fun ConfigurationScreen() {
    Scaffold { innerPadding ->
        Column(
            modifier =
                Modifier
                    .fillMaxSize()
                    .padding(innerPadding)
                    .padding(24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(
                text = "Chatty needs backend configuration",
                style = MaterialTheme.typography.titleLarge,
                fontWeight = FontWeight.Bold,
            )
            Card {
                Text(
                    text =
                        "Provide CHATTY_SUPABASE_URL and CHATTY_SUPABASE_ANON_KEY as Gradle " +
                            "properties, environment variables, or entries in the untracked " +
                            "apps/android/local.properties file, then rebuild the app. " +
                            "Never commit real keys.",
                    modifier = Modifier.padding(16.dp),
                    style = MaterialTheme.typography.bodyMedium,
                )
            }
        }
    }
}
