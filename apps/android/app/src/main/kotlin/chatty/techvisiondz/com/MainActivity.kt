package chatty.techvisiondz.com

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AddCircle
import androidx.compose.material.icons.filled.ChatBubble
import androidx.compose.material.icons.filled.Groups
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Card
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import chatty.techvisiondz.com.core.designsystem.theme.GlobalSocialNetworkTheme
import chatty.techvisiondz.com.core.network.SupabaseClientInstance
import chatty.techvisiondz.com.feature.auth.presentation.AuthRoute
import chatty.techvisiondz.com.feature.auth.presentation.AuthViewModel
import chatty.techvisiondz.com.feature.communities.presentation.CommunitiesRoute
import chatty.techvisiondz.com.feature.communities.presentation.CommunityDetailRoute
import chatty.techvisiondz.com.feature.compose.presentation.ComposeRoute
import chatty.techvisiondz.com.feature.explore.presentation.ExploreRoute
import chatty.techvisiondz.com.feature.feed.presentation.FeedRoute
import chatty.techvisiondz.com.feature.messages.presentation.ChatRoute
import chatty.techvisiondz.com.feature.messages.presentation.MessagesRoute
import chatty.techvisiondz.com.feature.moderation.presentation.ModerationRoute
import chatty.techvisiondz.com.feature.notifications.presentation.NotificationsRoute
import chatty.techvisiondz.com.feature.pages.presentation.PageDetailRoute
import chatty.techvisiondz.com.feature.pages.presentation.PagesRoute
import chatty.techvisiondz.com.feature.post.presentation.PostDetailRoute
import chatty.techvisiondz.com.feature.profile.presentation.UserProfileRoute
import chatty.techvisiondz.com.feature.settings.presentation.SettingsRoute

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

/** Chooses between setup instructions, authentication, and the signed-in application shell. */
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
        ChattyShell(userId = user.id, onSignOut = authViewModel::logout)
    }
}

sealed interface ChattyScreen {
    data object Feed : ChattyScreen
    data object Explore : ChattyScreen
    data class Compose(val quotedPostId: String? = null, val communityId: String? = null) : ChattyScreen
    data object Messages : ChattyScreen
    data object Communities : ChattyScreen
    data object Pages : ChattyScreen
    data class PageDetail(val pageId: String) : ChattyScreen
    data class Profile(val userId: String) : ChattyScreen
    data object Notifications : ChattyScreen
    data class PostDetail(val postId: String) : ChattyScreen
    data class Chat(val conversationId: String) : ChattyScreen
    data class CommunityDetail(val communityId: String) : ChattyScreen
    data object Settings : ChattyScreen
    data object Moderation : ChattyScreen
}

@Composable
private fun ChattyShell(userId: String, onSignOut: () -> Unit) {
    val stack = remember { mutableStateListOf<ChattyScreen>(ChattyScreen.Feed) }
    val current = stack.last()

    fun navigate(screen: ChattyScreen) {
        stack.add(screen)
    }

    fun back() {
        if (stack.size > 1) stack.removeAt(stack.lastIndex)
    }

    fun selectRoot(screen: ChattyScreen) {
        stack.clear()
        stack.add(screen)
    }

    BackHandler(enabled = stack.size > 1) { back() }

    Scaffold(
        bottomBar = {
            if (stack.size == 1) {
                val tabs: List<Triple<ChattyScreen, String, ImageVector>> = listOf(
                    Triple(ChattyScreen.Feed, "Home", Icons.Filled.Home),
                    Triple(ChattyScreen.Explore, "Explore", Icons.Filled.Search),
                    Triple(ChattyScreen.Compose(), "Post", Icons.Filled.AddCircle),
                    Triple(ChattyScreen.Messages, "Chats", Icons.Filled.ChatBubble),
                    Triple(ChattyScreen.Communities, "Groups", Icons.Filled.Groups),
                    Triple(ChattyScreen.Pages, "Pages", Icons.Filled.Home),
                    Triple(ChattyScreen.Profile(userId), "Me", Icons.Filled.Person),
                )
                NavigationBar {
                    tabs.forEach { (screen, label, icon) ->
                        NavigationBarItem(
                            selected = current == screen,
                            onClick = { selectRoot(screen) },
                            icon = { Icon(icon, contentDescription = label) },
                            label = { Text(label) },
                        )
                    }
                }
            }
        },
    ) { innerPadding ->
        Box(Modifier.fillMaxSize().padding(innerPadding)) {
            when (current) {
                ChattyScreen.Feed -> FeedRoute(
                    viewerId = userId,
                    onOpenPost = { navigate(ChattyScreen.PostDetail(it)) },
                    onOpenProfile = { navigate(ChattyScreen.Profile(it)) },
                    onQuote = { navigate(ChattyScreen.Compose(quotedPostId = it)) },
                    onOpenNotifications = { navigate(ChattyScreen.Notifications) },
                )
                ChattyScreen.Explore -> ExploreRoute(
                    viewerId = userId,
                    onOpenPost = { navigate(ChattyScreen.PostDetail(it)) },
                    onOpenProfile = { navigate(ChattyScreen.Profile(it)) },
                    onOpenCommunity = { navigate(ChattyScreen.CommunityDetail(it)) },
                    onQuote = { navigate(ChattyScreen.Compose(quotedPostId = it)) },
                )
                is ChattyScreen.Compose -> ComposeRoute(
                    viewerId = userId,
                    quotedPostId = current.quotedPostId,
                    onPublished = { postId ->
                        if (stack.size > 1) stack.removeAt(stack.lastIndex) else stack.clear()
                        if (stack.isEmpty()) stack.add(ChattyScreen.Feed)
                        navigate(ChattyScreen.PostDetail(postId))
                    },
                    onBack = { back() },
                )
                ChattyScreen.Messages -> MessagesRoute(
                    viewerId = userId,
                    onOpenConversation = { id, _ -> navigate(ChattyScreen.Chat(id)) },
                )
                ChattyScreen.Communities -> CommunitiesRoute(
                    viewerId = userId,
                    onOpenCommunity = { navigate(ChattyScreen.CommunityDetail(it)) },
                )
                is ChattyScreen.Profile -> UserProfileRoute(
                    userId = current.userId,
                    viewerId = userId,
                    onBack = if (stack.size > 1) ({ back() }) else null,
                    onOpenPost = { navigate(ChattyScreen.PostDetail(it)) },
                    onOpenProfile = { navigate(ChattyScreen.Profile(it)) },
                    onOpenSettings = { navigate(ChattyScreen.Settings) },
                    onOpenModeration = { navigate(ChattyScreen.Moderation) },
                    onOpenConversation = { id, _ -> navigate(ChattyScreen.Chat(id)) },
                    onQuote = { navigate(ChattyScreen.Compose(quotedPostId = it)) },
                )
                ChattyScreen.Notifications -> NotificationsRoute(
                    viewerId = userId,
                    onOpenPost = { navigate(ChattyScreen.PostDetail(it)) },
                )
                is ChattyScreen.PostDetail -> PostDetailRoute(
                    postId = current.postId,
                    viewerId = userId,
                    onBack = { back() },
                    onOpenProfile = { navigate(ChattyScreen.Profile(it)) },
                    onQuote = { navigate(ChattyScreen.Compose(quotedPostId = it)) },
                )
                is ChattyScreen.Chat -> ChatRoute(
                    conversationId = current.conversationId,
                    viewerId = userId,
                    onBack = { back() },
                )
                is ChattyScreen.PageDetail -> PageDetailRoute(
                    pageId = current.pageId,
                    viewerId = userId,
                    onBack = { back() },
                )
                ChattyScreen.Pages -> PagesRoute(
                    viewerId = userId,
                    onOpenPage = { navigate(ChattyScreen.PageDetail(it)) },
                    onBack = { back() },
                )
                is ChattyScreen.CommunityDetail -> CommunityDetailRoute(
                    communityId = current.communityId,
                    viewerId = userId,
                    onBack = { back() },
                    onOpenPost = { navigate(ChattyScreen.PostDetail(it)) },
                    onOpenProfile = { navigate(ChattyScreen.Profile(it)) },
                    onComposeInCommunity = { navigate(ChattyScreen.Compose(communityId = it)) },
                    onQuote = { navigate(ChattyScreen.Compose(quotedPostId = it)) },
                )
                ChattyScreen.Settings -> SettingsRoute(
                    viewerId = userId,
                    onBack = { back() },
                    onDeleted = onSignOut,
                    onOpenModeration = { navigate(ChattyScreen.Moderation) },
                )
                ChattyScreen.Moderation -> ModerationRoute(onBack = { back() })
            }
        }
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
