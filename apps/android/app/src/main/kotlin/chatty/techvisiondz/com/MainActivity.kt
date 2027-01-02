package chatty.techvisiondz.com

import android.content.Intent
import android.net.Uri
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
import androidx.compose.material.icons.filled.Bookmarks
import androidx.compose.material.icons.filled.ChatBubble
import androidx.compose.material.icons.filled.Explore
import androidx.compose.material.icons.filled.Groups
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Logout
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.Pages
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.DrawerValue
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalDrawerSheet
import androidx.compose.material3.ModalNavigationDrawer
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationDrawerItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDrawerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import chatty.techvisiondz.com.feature.explore.presentation.HashtagRoute
import kotlinx.coroutines.isActive
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import chatty.techvisiondz.com.core.designsystem.theme.GlobalSocialNetworkTheme
import chatty.techvisiondz.com.core.network.SupabaseClientInstance
import chatty.techvisiondz.com.core.push.ChattyPushManager
import chatty.techvisiondz.com.core.ui.LocalChattyOpenMenu
import chatty.techvisiondz.com.feature.auth.presentation.AuthRoute
import chatty.techvisiondz.com.feature.auth.presentation.AuthViewModel
import chatty.techvisiondz.com.feature.auth.presentation.RecoveryPasswordRoute
import chatty.techvisiondz.com.feature.communities.presentation.CommunitiesRoute
import chatty.techvisiondz.com.feature.communities.presentation.CommunityDetailRoute
import chatty.techvisiondz.com.feature.compose.presentation.ComposeRoute
import chatty.techvisiondz.com.feature.explore.presentation.ExploreRoute
import chatty.techvisiondz.com.feature.feed.presentation.FeedRoute
import chatty.techvisiondz.com.feature.friends.presentation.FriendsRoute
import chatty.techvisiondz.com.feature.jobs.presentation.JobsRoute
import chatty.techvisiondz.com.feature.marketplace.presentation.MarketplaceRoute
import chatty.techvisiondz.com.feature.messages.presentation.ChatRoute
import chatty.techvisiondz.com.feature.messages.presentation.MessagesRoute
import chatty.techvisiondz.com.feature.moderation.presentation.ModerationRoute
import chatty.techvisiondz.com.feature.notifications.presentation.NotificationsRoute
import chatty.techvisiondz.com.feature.pages.presentation.PageDetailRoute
import chatty.techvisiondz.com.feature.pages.presentation.PagesRoute
import chatty.techvisiondz.com.feature.post.presentation.PostDetailRoute
import chatty.techvisiondz.com.feature.profile.presentation.UserProfileRoute
import chatty.techvisiondz.com.feature.saved.presentation.SavedRoute
import chatty.techvisiondz.com.feature.settings.presentation.AboutScreen
import chatty.techvisiondz.com.feature.settings.presentation.ContentPreferencesRoute
import chatty.techvisiondz.com.feature.settings.presentation.GuidelinesScreen
import chatty.techvisiondz.com.feature.settings.presentation.PermissionsScreen
import chatty.techvisiondz.com.feature.settings.presentation.PrivacyPolicyScreen
import chatty.techvisiondz.com.feature.settings.presentation.ReportProblemScreen
import chatty.techvisiondz.com.feature.settings.presentation.SettingsRoute
import chatty.techvisiondz.com.feature.settings.presentation.TermsScreen
import chatty.techvisiondz.com.feature.shorts.presentation.ShortsRoute
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val incomingAuthLink = mutableStateOf<Uri?>(null)
    private val incomingPushRoute = mutableStateOf<String?>(null)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        handleAuthIntent(intent)
        handlePushIntent(intent)
        setContent {
            GlobalSocialNetworkTheme {
                ChattyApp(
                    authLink = incomingAuthLink.value,
                    onAuthLinkConsumed = { incomingAuthLink.value = null },
                    pushRoute = incomingPushRoute.value,
                    onPushRouteConsumed = { incomingPushRoute.value = null },
                )
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleAuthIntent(intent)
        handlePushIntent(intent)
    }

    private fun handleAuthIntent(intent: Intent?) {
        val data = intent?.data ?: return
        if (data.scheme.equals("chatty", ignoreCase = true) &&
            data.host.equals("auth-callback", ignoreCase = true)
        ) {
            incomingAuthLink.value = data
        }
    }

    private fun handlePushIntent(intent: Intent?) {
        if (intent?.action != "CHATTY_PUSH_CLICK") return
        val route = intent.getStringExtra("chatty_push_route")
            ?: intent.getStringExtra("route")
            ?: intent.data?.toString()?.substringAfter("chatty://push/", "")
        incomingPushRoute.value = route?.takeIf { it.isNotBlank() } ?: "notifications"
    }
}

/** Chooses between setup instructions, authentication, recovery, and the signed-in shell. */
@Composable
fun ChattyApp(
    authViewModel: AuthViewModel = viewModel(),
    authLink: Uri? = null,
    onAuthLinkConsumed: () -> Unit = {},
    pushRoute: String? = null,
    onPushRouteConsumed: () -> Unit = {},
) {
    if (!SupabaseClientInstance.isConfigured) {
        ConfigurationScreen()
        return
    }
    val uiState by authViewModel.uiState.collectAsStateWithLifecycle()

    LaunchedEffect(authLink) {
        if (authLink != null) {
            authViewModel.completeAuthLink(authLink.toString())
            onAuthLinkConsumed()
        }
    }

    val user = uiState.currentUser
    when {
        uiState.passwordRecovery -> RecoveryPasswordRoute(viewModel = authViewModel)
        user == null -> AuthRoute(viewModel = authViewModel)
        else -> ChattyShell(
            userId = user.id,
            onSignOut = authViewModel::logout,
            pushRoute = pushRoute,
            onPushRouteConsumed = onPushRouteConsumed,
        )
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
    data object Saved : ChattyScreen
    data class Shorts(val hashtag: String? = null, val shortId: String? = null) : ChattyScreen
    data class Marketplace(val listingId: String? = null) : ChattyScreen
    data class Jobs(val jobId: String? = null) : ChattyScreen
    data object Friends : ChattyScreen
    data class PostDetail(val postId: String) : ChattyScreen
    data class Chat(val conversationId: String) : ChattyScreen
    data class CommunityDetail(val communityId: String) : ChattyScreen
    data object Settings : ChattyScreen
    data object ContentPreferences : ChattyScreen
    data object Moderation : ChattyScreen
    data class Legal(val doc: String) : ChattyScreen
    data object Permissions : ChattyScreen
    data object About : ChattyScreen
    data object ReportProblem : ChattyScreen
    data class Hashtag(val tag: String) : ChattyScreen
}

private data class DrawerDestination(
    val screen: ChattyScreen,
    val label: String,
    val icon: ImageVector,
)

@Composable
private fun ChattyShell(
    userId: String,
    onSignOut: () -> Unit,
    pushRoute: String? = null,
    onPushRouteConsumed: () -> Unit = {},
) {
    val stack = remember { mutableStateListOf<ChattyScreen>(ChattyScreen.Feed) }
    val current = stack.last()
    var showLogoutConfirm by remember { mutableStateOf(false) }
    val drawerState = rememberDrawerState(DrawerValue.Closed)
    val scope = rememberCoroutineScope()
    val repo = remember { chatty.techvisiondz.com.core.data.ChattyRepository() }
    val context = androidx.compose.ui.platform.LocalContext.current.applicationContext
    val lifecycleOwner = androidx.compose.ui.platform.LocalLifecycleOwner.current
    val sessionId = remember(userId) { "android_${userId.take(8)}_${java.util.UUID.randomUUID().toString().take(8)}" }

    androidx.compose.runtime.DisposableEffect(userId, repo, lifecycleOwner) {
        val observer = androidx.lifecycle.LifecycleEventObserver { _, event ->
            if (event == androidx.lifecycle.Lifecycle.Event.ON_START) {
                scope.launch {
                    if (!ChattyPushManager.isConfigured) return@launch
                    val prefs = runCatching { repo.fetchPreferences(userId) }.getOrNull() ?: return@launch
                    if (prefs.pushNotifications && ChattyPushManager.notificationsPermitted(context)) {
                        ChattyPushManager.syncToken(context, repo)
                    } else if (!prefs.pushNotifications) {
                        runCatching { ChattyPushManager.unregisterCurrentToken(repo) }
                    }
                }
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    androidx.compose.runtime.LaunchedEffect(pushRoute) {
        if (pushRoute != null) {
            val target = pushRouteToScreen(pushRoute)
            stack.clear()
            stack.add(target)
            onPushRouteConsumed()
        }
    }

    androidx.compose.runtime.DisposableEffect(userId, sessionId, lifecycleOwner) {
        var isResumed = true
        val observer = androidx.lifecycle.LifecycleEventObserver { _, event ->
            isResumed = event.targetState.isAtLeast(androidx.lifecycle.Lifecycle.State.STARTED)
        }
        lifecycleOwner.lifecycle.addObserver(observer)

        val job = scope.launch {
            while (true) {
                if (isResumed) {
                    runCatching { repo.presenceHeartbeat(sessionId, "android") }
                }
                kotlinx.coroutines.delay(45_000L)
            }
        }

        onDispose {
            job.cancel()
            lifecycleOwner.lifecycle.removeObserver(observer)
            scope.launch { runCatching { repo.presenceEnd(sessionId) } }
        }
    }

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

    BackHandler(enabled = stack.size > 1 || drawerState.isOpen) {
        if (drawerState.isOpen) {
            scope.launch { drawerState.close() }
        } else {
            back()
        }
    }

    val destinations = listOf(
        DrawerDestination(ChattyScreen.Explore, "Explore", Icons.Filled.Explore),
        DrawerDestination(ChattyScreen.Shorts(), "Shorts", Icons.Filled.Explore),
        DrawerDestination(ChattyScreen.Messages, "Messages", Icons.Filled.ChatBubble),
        DrawerDestination(ChattyScreen.Friends, "Friends", Icons.Filled.Groups),
        DrawerDestination(ChattyScreen.Communities, "Groups", Icons.Filled.Groups),
        DrawerDestination(ChattyScreen.Pages, "Pages", Icons.Filled.Pages),
        DrawerDestination(ChattyScreen.Marketplace(), "Marketplace", Icons.Filled.Bookmarks),
        DrawerDestination(ChattyScreen.Jobs(), "Jobs", Icons.Filled.Pages),
        DrawerDestination(ChattyScreen.Notifications, "Notifications", Icons.Filled.Notifications),
        DrawerDestination(ChattyScreen.Saved, "Saved", Icons.Filled.Bookmarks),
        DrawerDestination(ChattyScreen.Settings, "Settings", Icons.Filled.Settings),
    )

    ModalNavigationDrawer(
        drawerState = drawerState,
        gesturesEnabled = true,
        drawerContent = {
            ModalDrawerSheet {
                Column(
                    modifier = Modifier.padding(vertical = 16.dp),
                    verticalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    Text(
                        text = "Chatty",
                        style = MaterialTheme.typography.headlineSmall,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.padding(horizontal = 20.dp, vertical = 10.dp),
                    )
                    destinations.forEach { destination ->
                        val selected = current == destination.screen ||
                            (destination.screen == ChattyScreen.Communities && current is ChattyScreen.CommunityDetail) ||
                            (destination.screen == ChattyScreen.Pages && current is ChattyScreen.PageDetail) ||
                            (destination.screen is ChattyScreen.Shorts && current is ChattyScreen.Shorts) ||
                            (destination.screen is ChattyScreen.Marketplace && current is ChattyScreen.Marketplace) ||
                            (destination.screen is ChattyScreen.Jobs && current is ChattyScreen.Jobs)
                        NavigationDrawerItem(
                            label = { Text(destination.label, maxLines = 1) },
                            icon = { Icon(destination.icon, contentDescription = destination.label) },
                            selected = selected,
                            onClick = {
                                scope.launch { drawerState.close() }
                                selectRoot(destination.screen)
                            },
                            modifier = Modifier.padding(horizontal = 12.dp),
                        )
                    }
                    NavigationDrawerItem(
                        label = { Text("Log out", maxLines = 1) },
                        icon = { Icon(Icons.Filled.Logout, contentDescription = "Log out") },
                        selected = false,
                        onClick = {
                            scope.launch { drawerState.close() }
                            showLogoutConfirm = true
                        },
                        modifier = Modifier.padding(horizontal = 12.dp),
                    )
                }
            }
        },
    ) {
        CompositionLocalProvider(
            LocalChattyOpenMenu provides { scope.launch { drawerState.open() } },
        ) {
            Scaffold(
                bottomBar = {
                    if (stack.size == 1) {
                        val homeSelected = current == ChattyScreen.Feed
                        val meSelected = current == ChattyScreen.Profile(userId)
                        NavigationBar {
                            NavigationBarItem(
                                selected = homeSelected,
                                onClick = { selectRoot(ChattyScreen.Feed) },
                                icon = { Icon(Icons.Filled.Home, contentDescription = "Home") },
                                label = { Text("Home", maxLines = 1, softWrap = false) },
                            )
                            NavigationBarItem(
                                selected = meSelected,
                                onClick = { selectRoot(ChattyScreen.Profile(userId)) },
                                icon = { Icon(Icons.Filled.Person, contentDescription = "Me") },
                                label = { Text("Me", maxLines = 1, softWrap = false) },
                            )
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
                            onOpenPage = { navigate(ChattyScreen.PageDetail(it)) },
                            onOpenCommunity = { navigate(ChattyScreen.CommunityDetail(it)) },
                        )
                        ChattyScreen.Explore -> ExploreRoute(
                            viewerId = userId,
                            onOpenPost = { navigate(ChattyScreen.PostDetail(it)) },
                            onOpenProfile = { navigate(ChattyScreen.Profile(it)) },
                            onOpenCommunity = { navigate(ChattyScreen.CommunityDetail(it)) },
                            onOpenPage = { navigate(ChattyScreen.PageDetail(it)) },
                            onOpenHashtag = { navigate(ChattyScreen.Hashtag(it)) },
                            onQuote = { navigate(ChattyScreen.Compose(quotedPostId = it)) },
                        )
                        is ChattyScreen.Compose -> ComposeRoute(
                            viewerId = userId,
                            quotedPostId = current.quotedPostId,
                            communityId = current.communityId,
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
                        ChattyScreen.Saved -> SavedRoute(
                            viewerId = userId,
                            onOpenPost = { navigate(ChattyScreen.PostDetail(it)) },
                            onOpenProfile = { navigate(ChattyScreen.Profile(it)) },
                            onQuote = { navigate(ChattyScreen.Compose(quotedPostId = it)) },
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
                            onOpenShared = { sharedType, sharedId ->
                                when (sharedType) {
                                    "post" -> navigate(ChattyScreen.PostDetail(sharedId))
                                    "short" -> navigate(ChattyScreen.Shorts(shortId = sharedId))
                                    "marketplace_listing" -> navigate(ChattyScreen.Marketplace(sharedId))
                                    "job" -> navigate(ChattyScreen.Jobs(sharedId))
                                }
                            },
                        )
                        is ChattyScreen.Shorts -> ShortsRoute(
                            viewerId = userId,
                            hashtag = current.hashtag,
                            focusShortId = current.shortId,
                            onOpenProfile = { navigate(ChattyScreen.Profile(it)) },
                            onBack = if (stack.size > 1) ({ back() }) else null,
                        )
                        is ChattyScreen.Marketplace -> MarketplaceRoute(
                            viewerId = userId,
                            focusListingId = current.listingId,
                            onOpenProfile = { navigate(ChattyScreen.Profile(it)) },
                            onOpenConversation = { id, _ -> navigate(ChattyScreen.Chat(id)) },
                            onBack = if (stack.size > 1) ({ back() }) else null,
                        )
                        is ChattyScreen.Jobs -> JobsRoute(
                            viewerId = userId,
                            focusJobId = current.jobId,
                            onOpenProfile = { navigate(ChattyScreen.Profile(it)) },
                            onOpenConversation = { id, _ -> navigate(ChattyScreen.Chat(id)) },
                            onBack = if (stack.size > 1) ({ back() }) else null,
                        )
                        ChattyScreen.Friends -> FriendsRoute(
                            viewerId = userId,
                            onOpenProfile = { navigate(ChattyScreen.Profile(it)) },
                            onBack = if (stack.size > 1) ({ back() }) else null,
                        )
                        is ChattyScreen.PageDetail -> PageDetailRoute(
                            pageId = current.pageId,
                            viewerId = userId,
                            onBack = { back() },
                            onDeleted = { selectRoot(ChattyScreen.Pages) },
                            onOpenPost = { navigate(ChattyScreen.PostDetail(it)) },
                            onOpenProfile = { navigate(ChattyScreen.Profile(it)) },
                            onQuote = { navigate(ChattyScreen.Compose(quotedPostId = it)) },
                        )
                        ChattyScreen.Pages -> PagesRoute(
                            viewerId = userId,
                            onOpenPage = { navigate(ChattyScreen.PageDetail(it)) },
                            onBack = if (stack.size > 1) ({ back() }) else null,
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
                            onDeleted = {
                                scope.launch {
                                    runCatching { ChattyPushManager.unregisterCurrentToken(repo) }
                                    onSignOut()
                                }
                            },
                            onLoggedOut = {
                                scope.launch {
                                    runCatching { ChattyPushManager.unregisterCurrentToken(repo) }
                                    onSignOut()
                                }
                            },
                            onOpenModeration = { navigate(ChattyScreen.Moderation) },
                            onOpenPrivacy = { navigate(ChattyScreen.Legal("privacy")) },
                            onOpenTerms = { navigate(ChattyScreen.Legal("terms")) },
                            onOpenPermissions = { navigate(ChattyScreen.Permissions) },
                            onOpenAbout = { navigate(ChattyScreen.About) },
                            onOpenSaved = { navigate(ChattyScreen.Saved) },
                            onOpenContentPreferences = { navigate(ChattyScreen.ContentPreferences) },
                            onOpenReportProblem = { navigate(ChattyScreen.ReportProblem) },
                        )
                        ChattyScreen.ContentPreferences -> ContentPreferencesRoute(
                            viewerId = userId,
                            onBack = { back() },
                        )
                        ChattyScreen.Moderation -> ModerationRoute(onBack = { back() })
                        is ChattyScreen.Legal -> {
                            val onBack = { back() }
                            when (current.doc) {
                                "privacy" -> PrivacyPolicyScreen(onBack)
                                "terms" -> TermsScreen(onBack)
                                else -> GuidelinesScreen(onBack)
                            }
                        }
                        ChattyScreen.Permissions -> PermissionsScreen(onBack = { back() })
                        ChattyScreen.About -> AboutScreen(onBack = { back() })
                        ChattyScreen.ReportProblem -> ReportProblemScreen(currentUserId = userId, onBack = { back() })
                        is ChattyScreen.Hashtag -> HashtagRoute(
                            viewerId = userId,
                            tag = current.tag,
                            onOpenPost = { navigate(ChattyScreen.PostDetail(it.id)) },
                            onOpenProfile = { navigate(ChattyScreen.Profile(it)) },
                            onOpenShort = { navigate(ChattyScreen.Shorts(shortId = it)) },
                            onHashtagClick = { navigate(ChattyScreen.Hashtag(it)) },
                            onBack = { back() }
                        )
                    }
                }
            }
        }
    }

    if (showLogoutConfirm) {
        AlertDialog(
            onDismissRequest = { showLogoutConfirm = false },
            title = { Text("Log out of Chatty?") },
            text = { Text("You will be signed out on this device. Your saved posts and settings stay in your account.") },
            confirmButton = {
                Button(onClick = {
                    showLogoutConfirm = false
                    scope.launch {
                        runCatching { repo.presenceEnd(sessionId) }
                        runCatching { ChattyPushManager.unregisterCurrentToken(repo) }
                        onSignOut()
                    }
                }) { Text("Log out") }
            },
            dismissButton = {
                TextButton(onClick = { showLogoutConfirm = false }) { Text("Cancel") }
            },
        )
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
