package chatty.techvisiondz.com.feature.settings.presentation

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import chatty.techvisiondz.com.BuildConfig
import chatty.techvisiondz.com.R
import chatty.techvisiondz.com.core.ui.ScreenHeader

private const val LEGAL_UPDATED = "25 December 2026"
private const val WEBSITE_URL = "https://github.com/TechVisionDZ/chatty"
private const val SUPPORT_URL = "https://github.com/TechVisionDZ/chatty/issues"

@Composable
private fun LegalSection(title: String, content: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
        content()
    }
}

@Composable
private fun LegalBody(text: String) {
    Text(
        text,
        style = MaterialTheme.typography.bodyMedium,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
}

@Composable
fun TermsScreen(onBack: () -> Unit) {
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "Terms of Service", onBack = onBack)
        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Text("Last updated: $LEGAL_UPDATED", style = MaterialTheme.typography.bodySmall)
            LegalSection("1. About Chatty") {
                LegalBody(
                    "Chatty is a social network that lets people publish posts, stories, comments and messages, " +
                        "join communities, and follow each other. By creating an account or using the service " +
                        "you agree to these Terms.",
                )
            }
            LegalSection("2. Your account") {
                LegalBody(
                    "You must provide accurate registration details and keep your credentials secure. You are " +
                        "responsible for activity under your account. You must be old enough to consent to " +
                        "digital services in your jurisdiction.",
                )
            }
            LegalSection("3. Content and conduct") {
                LegalBody(
                    "You keep ownership of content you create. You grant Chatty a non-exclusive licence to " +
                        "host, display and distribute that content to operate the service. You must follow " +
                        "the Community Guidelines and applicable law.",
                )
                LegalBody(
                    "Moderators may hide content, restrict accounts, or remove communities that violate the " +
                        "rules. Automated external moderation and video transcoding are not connected on this " +
                        "deployment; moderation is performed by authorised staff through the admin console.",
                )
            }
            LegalSection("4. Termination") {
                LegalBody(
                    "You can deactivate or permanently delete your account at any time from Settings. We may " +
                        "suspend accounts that breach these Terms or the law.",
                )
            }
            LegalSection("5. Disclaimers and liability") {
                LegalBody(
                    "The service is provided \"as is\" to the extent permitted by law. We are not liable for " +
                        "user-generated content or for indirect or consequential losses.",
                )
            }
            LegalSection("6. Changes") {
                LegalBody(
                    "We may update these Terms as the product evolves. Material changes will be announced in " +
                        "the app. Continued use after changes take effect constitutes acceptance.",
                )
            }
        }
    }
}

@Composable
fun PrivacyPolicyScreen(onBack: () -> Unit) {
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "Privacy Policy", onBack = onBack)
        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Text("Last updated: $LEGAL_UPDATED", style = MaterialTheme.typography.bodySmall)
            LegalSection("What we store") {
                LegalBody(
                    "Account data (email address managed by our authentication provider, username, display " +
                        "name, bio, optional website and location), the content you create (posts, media, " +
                        "comments, stories, messages, community memberships), your settings, and moderation " +
                        "records. Passwords are never stored by Chatty; authentication is handled by Supabase Auth.",
                )
            }
            LegalSection("How we use it") {
                LegalBody(
                    "To provide and secure the service, personalise what you see (for example private accounts " +
                        "and followers-only posts), deliver in-app notifications, and enforce our rules. Row " +
                        "Level Security policies enforce who can read or change each record.",
                )
            }
            LegalSection("Cookies and analytics") {
                LegalBody(
                    "Chatty stores a session token in your browser so you stay signed in. Analytics cookies are " +
                        "off by default and no third-party analytics or advertising script is loaded by this " +
                        "build. If you enable the analytics preference in Settings, only data you have " +
                        "consented to would be used.",
                )
            }
            LegalSection("Sharing") {
                LegalBody(
                    "We do not sell personal data. Hosting and database infrastructure is provided by Supabase " +
                        "and your data is processed on that infrastructure. Email and push notification " +
                        "providers and an external media-transcoding service are not connected on this deployment.",
                )
            }
            LegalSection("Your rights") {
                LegalBody(
                    "From Settings you can access, export a machine-readable copy of your data, correct your " +
                        "profile, deactivate your account, or permanently delete your account and associated " +
                        "data. To make another privacy request, contact the project maintainers through the repository.",
                )
            }
            LegalSection("Retention") {
                LegalBody(
                    "Data is kept while your account is active. Deactivated accounts are hidden from other " +
                        "users. Deletion removes your account and cascades to your content; moderation logs may " +
                        "retain limited records for integrity and legal compliance.",
                )
            }
        }
    }
}

@Composable
fun GuidelinesScreen(onBack: () -> Unit) {
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "Community Guidelines", onBack = onBack)
        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            LegalSection("Be respectful") {
                LegalBody(
                    "No harassment, threats, hate speech, doxxing, or targeted abuse. Disagree with ideas, " +
                        "not people.",
                )
            }
            LegalSection("Keep it lawful") {
                LegalBody(
                    "No illegal content, fraud, impersonation, non-consensual intimate imagery, or content that " +
                        "exploits minors.",
                )
            }
            LegalSection("No spam or manipulation") {
                LegalBody(
                    "No bulk spam, fake engagement, scams, malware links, or automated manipulation. Use " +
                        "#hashtags and mentions honestly.",
                )
            }
            LegalSection("Respect privacy") {
                LegalBody(
                    "Do not share other people's private information. Private accounts and followers-only posts " +
                        "are enforced by the platform, do not try to circumvent them.",
                )
            }
            LegalSection("Reporting and appeals") {
                LegalBody(
                    "Every post, comment, profile, message and community can be reported. Moderators review " +
                        "open reports in the admin console and record a resolution. If you believe a moderation " +
                        "decision is wrong, contact the maintainers through the repository with the details of " +
                        "your case.",
                )
            }
        }
    }
}

@Composable
fun PermissionsScreen(onBack: () -> Unit) {
    val context = LocalContext.current
    var notificationsGranted by remember {
        mutableStateOf(
            Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.POST_NOTIFICATIONS,
                ) == PackageManager.PERMISSION_GRANTED,
        )
    }
    val launcher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission(),
    ) { granted -> notificationsGranted = granted }

    fun openSystemSettings() {
        val intent = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", context.packageName, null),
        ).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
        context.startActivity(intent)
    }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "Permissions", onBack = onBack)
        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(
                "Chatty asks for a permission only when a feature needs it. You can change any " +
                    "permission from Android system settings.",
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            PermissionCard(
                title = "Notifications",
                status = if (notificationsGranted) "Granted" else "Not granted",
                explanation = "Needed to show Chatty alerts for messages, comments, reactions and " +
                    "followers. Chatty does not request it at startup.",
                actionLabel = if (notificationsGranted) "Granted" else "Allow notifications",
                actionEnabled = !notificationsGranted,
                onAction = {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        launcher.launch(Manifest.permission.POST_NOTIFICATIONS)
                    }
                },
            )
            PermissionCard(
                title = "Photos and videos",
                status = "No permission needed",
                explanation = "Chatty uses the Android system photo picker to select images and videos " +
                    "for posts, profiles, Pages and Groups. The picker gives Chatty access only to the " +
                    "files you choose.",
                actionLabel = null,
                actionEnabled = false,
                onAction = {},
            )
            PermissionCard(
                title = "Camera",
                status = "Not requested",
                explanation = "The current Chatty build does not open the camera directly. Photos are " +
                    "taken with the system photo picker or camera app, so Chatty does not request the " +
                    "camera permission.",
                actionLabel = null,
                actionEnabled = false,
                onAction = {},
            )
            PermissionCard(
                title = "Microphone",
                status = "Not requested",
                explanation = "Chatty does not record audio in this build, so it does not request the " +
                    "microphone permission.",
                actionLabel = null,
                actionEnabled = false,
                onAction = {},
            )
            OutlinedButton(onClick = { openSystemSettings() }) {
                Text("Open Android app settings")
            }
        }
    }
}

@Composable
private fun PermissionCard(
    title: String,
    status: String,
    explanation: String,
    actionLabel: String?,
    actionEnabled: Boolean,
    onAction: () -> Unit,
) {
    Card(
        modifier = Modifier.fillMaxWidth(),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
    ) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(title, fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.titleSmall)
                Text(status, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.primary)
            }
            Text(explanation, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (actionLabel != null) {
                Button(onClick = onAction, enabled = actionEnabled) { Text(actionLabel) }
            }
        }
    }
}

@Composable
fun AboutScreen(onBack: () -> Unit) {
    val context = LocalContext.current
    fun openUrl(url: String) {
        runCatching {
            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
    }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "About Chatty", onBack = onBack)
        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Image(
                painter = painterResource(R.drawable.chatty_android_logo),
                contentDescription = "Chatty",
                modifier = Modifier.size(88.dp),
            )
            Text("Chatty", style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
            Text("Version ${BuildConfig.VERSION_NAME}", style = MaterialTheme.typography.bodyMedium)
            Text(
                "Chatty is a modern social network for sharing posts, stories, pages and groups " +
                    "with people around the world.",
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Text("Developer: TECH VISION DZ", style = MaterialTheme.typography.bodyMedium)
            Text("Owned by Younes Meliani", style = MaterialTheme.typography.bodyMedium)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                TextButton(onClick = { openUrl(WEBSITE_URL) }) { Text("Website") }
                TextButton(onClick = { openUrl(SUPPORT_URL) }) { Text("Support") }
            }
            Text(
                "Open-source licences: Kotlin, Jetpack Compose, Material 3, Supabase-kt, Coil, Ktor (Apache-2.0 / MIT).",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}
