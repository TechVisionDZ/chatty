package chatty.techvisiondz.com.feature.feed.presentation

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.FollowRequest
import chatty.techvisiondz.com.core.model.Post
import chatty.techvisiondz.com.core.model.RecommendedAccount
import chatty.techvisiondz.com.core.model.RecommendedGroup
import chatty.techvisiondz.com.core.model.RecommendedPage
import chatty.techvisiondz.com.core.model.Story
import chatty.techvisiondz.com.core.model.SuggestedUser
import chatty.techvisiondz.com.core.ui.Avatar
import chatty.techvisiondz.com.core.ui.EmptyState
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.InfoBanner
import chatty.techvisiondz.com.core.ui.LoadingRow
import chatty.techvisiondz.com.core.ui.MediaPreview
import chatty.techvisiondz.com.core.ui.PickedFile
import chatty.techvisiondz.com.core.ui.PostActions
import chatty.techvisiondz.com.core.ui.PostCard
import chatty.techvisiondz.com.core.ui.ReportDialog
import chatty.techvisiondz.com.core.ui.readPickedFile
import chatty.techvisiondz.com.core.ui.ScreenHeader
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class FeedUiState(
    val posts: List<Post> = emptyList(),
    val stories: List<Story> = emptyList(),
    val suggestions: List<SuggestedUser> = emptyList(),
    val followRequests: List<FollowRequest> = emptyList(),
    val recommendedPages: List<RecommendedPage> = emptyList(),
    val recommendedGroups: List<RecommendedGroup> = emptyList(),
    val recommendedAccounts: List<RecommendedAccount> = emptyList(),
    val showReasons: Boolean = true,
    val isLoading: Boolean = false,
    val isActionBusy: Boolean = false,
    val error: String? = null,
    val message: String? = null,
)

class FeedViewModel(
    private val viewerId: String,
    private val repo: ChattyRepository = ChattyRepository(),
) : ViewModel() {
    private val _uiState = MutableStateFlow(FeedUiState(isLoading = true))
    val uiState: StateFlow<FeedUiState> = _uiState.asStateFlow()

    init {
        refresh()
    }

    fun refresh() {
        _uiState.update { it.copy(isLoading = true, error = null) }
        viewModelScope.launch {
            runCatching {
                val prefs = runCatching { repo.fetchContentPreferences(viewerId) }.getOrNull()
                val showReasons = prefs?.showExplanations ?: true
                val rawPosts = repo.fetchRecommendedPosts(viewerId, mode = "home", limit = 30, offset = 0)
                val posts = if (showReasons) rawPosts else rawPosts.map { it.copy(recommendationReason = null) }
                val stories = repo.listActiveStories(viewerId)
                val suggestions = runCatching { repo.suggestedUsers(8) }.getOrDefault(emptyList())
                val requests = runCatching { repo.incomingFollowRequests(10) }.getOrDefault(emptyList())
                val pages = runCatching { repo.fetchRecommendedPages(4) }.getOrDefault(emptyList())
                val groups = runCatching { repo.fetchRecommendedGroups(4) }.getOrDefault(emptyList())
                val accounts = runCatching { repo.fetchRecommendedAccounts(4) }.getOrDefault(emptyList())
                FeedBundle(posts, stories, suggestions, requests, pages, groups, accounts, showReasons)
            }.onSuccess { bundle ->
                _uiState.update {
                    it.copy(
                        posts = bundle.posts,
                        stories = bundle.stories,
                        suggestions = bundle.suggestions,
                        followRequests = bundle.followRequests,
                        recommendedPages = bundle.pages,
                        recommendedGroups = bundle.groups,
                        recommendedAccounts = bundle.accounts,
                        showReasons = bundle.showReasons,
                        isLoading = false,
                        error = null,
                    )
                }
            }.onFailure { cause ->
                _uiState.update { it.copy(isLoading = false, error = cause.userMessage()) }
            }
        }
    }

    private fun act(block: suspend () -> Unit) {
        if (_uiState.value.isActionBusy) return
        _uiState.update { it.copy(isActionBusy = true) }
        viewModelScope.launch {
            runCatching { block() }
                .onSuccess { _uiState.update { it.copy(isActionBusy = false) } }
                .onFailure { cause ->
                    _uiState.update { it.copy(isActionBusy = false, message = cause.userMessage()) }
                }
        }
    }

    private fun updatePost(postId: String, transform: (Post) -> Post) {
        _uiState.update { state ->
            state.copy(
                posts = state.posts.map { post ->
                    when {
                        post.id == postId -> transform(post)
                        post.repost?.id == postId -> post.copy(repost = transform(post.repost))
                        post.quoted?.id == postId -> post.copy(quoted = transform(post.quoted))
                        else -> post
                    }
                },
            )
        }
    }

    fun toggleLike(post: Post) = act {
        val target = resolveNested(post)
        repo.togglePostLike(target.id, viewerId, target.liked)
        updatePost(target.id) {
            it.copy(liked = !it.liked, likesCount = (it.likesCount + if (it.liked) -1 else 1).coerceAtLeast(0))
        }
    }

    fun toggleBookmark(post: Post) = act {
        val target = resolveNested(post)
        repo.toggleBookmark(target.id, viewerId, target.bookmarked)
        updatePost(target.id) { it.copy(bookmarked = !it.bookmarked) }
    }

    fun repost(post: Post) = act {
        val target = resolveNested(post)
        if (target.repostOf != null && target.authorId == viewerId) {
            repo.unrepost(target.repostOf, viewerId)
        } else {
            repo.repost(target.id)
        }
        refresh()
    }

    fun vote(optionId: String, post: Post) = act {
        val target = resolveNested(post)
        if (target.votedOptionId != optionId) {
            repo.votePoll(optionId)
            refresh()
        }
    }

    fun deletePost(post: Post) = act {
        val target = resolveNested(post)
        repo.deletePost(target.id)
        _uiState.update { state -> state.copy(posts = state.posts.filterNot { it.id == target.id }) }
    }

    fun reportPost(post: Post, reason: String, details: String) = act {
        repo.reportContent("post", resolveNested(post).id, reason, details)
        _uiState.update { it.copy(message = "Report submitted.") }
    }

    fun submitFeedback(post: Post, feedback: String) = act {
        val target = resolveNested(post)
        repo.recordContentFeedback(
            feedback = feedback,
            postId = if (feedback == "hide_author") null else target.id,
            authorId = if (feedback == "hide_author") target.authorId else null,
        )
        _uiState.update {
            it.copy(
                message = when (feedback) {
                    "hide_author" -> "You will see fewer posts from this account."
                    "hide_topic" -> "You will see fewer posts on this topic."
                    else -> "Feedback saved. Your feed will adjust."
                },
            )
        }
        refresh()
    }

    private data class FeedBundle(
        val posts: List<Post>,
        val stories: List<Story>,
        val suggestions: List<SuggestedUser>,
        val followRequests: List<FollowRequest>,
        val pages: List<RecommendedPage>,
        val groups: List<RecommendedGroup>,
        val accounts: List<RecommendedAccount>,
        val showReasons: Boolean,
    )

    fun createStory(bytes: ByteArray, mime: String, name: String, caption: String, privacy: String) = act {
        val ext = chatty.techvisiondz.com.core.ui.extensionForMime(mime)
        repo.createStory(viewerId, bytes, mime, ext, caption, privacy)
        refresh()
    }

    fun deleteStory(storyId: String) = act {
        repo.deleteStory(storyId)
        refresh()
    }

    fun markStoryViewed(storyId: String) {
        viewModelScope.launch { runCatching { repo.markStoryViewed(storyId, viewerId) } }
    }

    fun followSuggested(userId: String, status: String) = act {
        if (status == "accepted" || status == "pending") {
            repo.unfollowUser(userId)
        } else {
            repo.followUser(userId)
        }
        refresh()
    }

    fun acceptRequest(followerId: String) = act {
        repo.acceptFollowRequest(followerId)
        refresh()
    }

    fun rejectRequest(followerId: String) = act {
        repo.rejectFollowRequest(followerId)
        refresh()
    }

    fun clearMessage() = _uiState.update { it.copy(message = null) }

    // Unwrap reposts so interactions always target the real post row.
    private fun resolveNested(post: Post): Post =
        if (post.repostOf != null && post.content.isBlank()) post.repost ?: post else post
}

@Composable
fun FeedRoute(
    viewerId: String,
    onOpenPost: (String) -> Unit,
    onOpenProfile: (String) -> Unit,
    onQuote: (String) -> Unit,
    onOpenNotifications: () -> Unit = {},
    onOpenPage: (String) -> Unit = {},
    onOpenCommunity: (String) -> Unit = {},
    viewModel: FeedViewModel = viewModel(key = "feed-$viewerId") { FeedViewModel(viewerId) },
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    androidx.compose.runtime.LaunchedEffect(Unit) { viewModel.refresh() }
    FeedScreen(
        state = state,
        viewerId = viewerId,
        onRefresh = viewModel::refresh,
        onOpenPost = onOpenPost,
        onOpenProfile = onOpenProfile,
        onQuote = onQuote,
        onOpenNotifications = onOpenNotifications,
        onOpenPage = onOpenPage,
        onOpenCommunity = onOpenCommunity,
        onFeedback = viewModel::submitFeedback,
        onLike = viewModel::toggleLike,
        onBookmark = viewModel::toggleBookmark,
        onRepost = viewModel::repost,
        onVote = viewModel::vote,
        onDelete = viewModel::deletePost,
        onReport = viewModel::reportPost,
        onAddStory = viewModel::createStory,
        onDeleteStory = viewModel::deleteStory,
        onStoryViewed = viewModel::markStoryViewed,
        onFollowSuggested = viewModel::followSuggested,
        onAcceptRequest = viewModel::acceptRequest,
        onRejectRequest = viewModel::rejectRequest,
        onDismissMessage = viewModel::clearMessage,
    )
}

@Composable
fun FeedScreen(
    state: FeedUiState,
    viewerId: String,
    onRefresh: () -> Unit,
    onOpenPost: (String) -> Unit,
    onOpenProfile: (String) -> Unit,
    onQuote: (String) -> Unit,
    onOpenNotifications: () -> Unit = {},
    onOpenPage: (String) -> Unit = {},
    onOpenCommunity: (String) -> Unit = {},
    onFeedback: (Post, String) -> Unit = { _, _ -> },
    onLike: (Post) -> Unit,
    onBookmark: (Post) -> Unit,
    onRepost: (Post) -> Unit,
    onVote: (String, Post) -> Unit,
    onDelete: (Post) -> Unit = {},
    onReport: (Post, String, String) -> Unit,
    onAddStory: (ByteArray, String, String, String, String) -> Unit,
    onDeleteStory: (String) -> Unit,
    onStoryViewed: (String) -> Unit,
    onFollowSuggested: (String, String) -> Unit,
    onAcceptRequest: (String) -> Unit,
    onRejectRequest: (String) -> Unit,
    onDismissMessage: () -> Unit,
) {
    var reportTarget by remember { mutableStateOf<Post?>(null) }
    var storyDialogFor by remember { mutableStateOf<Story?>(null) }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "Home", actions = {
            TextButton(onClick = onOpenNotifications) { Text("Alerts") }
            TextButton(onClick = onRefresh) { Text("Refresh") }
        })
        ErrorBanner(state.message, onDismiss = onDismissMessage)
        ErrorBanner(state.error, onRetry = onRefresh)
        if (state.isLoading && state.posts.isEmpty()) {
            LoadingRow("Loading feed…")
        }
        LazyColumn(Modifier.fillMaxSize()) {
            item {
                StoriesRow(
                    viewerId = viewerId,
                    stories = state.stories,
                    onAddStory = onAddStory,
                    onOpenStory = { story ->
                        storyDialogFor = story
                        if (!story.seen) onStoryViewed(story.id)
                    },
                )
            }
            if (state.followRequests.isNotEmpty()) {
                item {
                    Card(
                        modifier = Modifier.fillMaxWidth().padding(12.dp),
                        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant),
                    ) {
                        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text("Follow requests", fontWeight = FontWeight.SemiBold)
                            state.followRequests.forEach { request ->
                                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Avatar(request.displayName, request.avatarUrl, size = 32.dp, modifier = Modifier.clickable { onOpenProfile(request.followerId) })
                                    Column(Modifier.weight(1f)) {
                                        Text(request.displayName, fontWeight = FontWeight.Medium)
                                        Text("@${request.username}", style = MaterialTheme.typography.bodySmall)
                                    }
                                    TextButton(onClick = { onAcceptRequest(request.followerId) }) { Text("Accept") }
                                    TextButton(onClick = { onRejectRequest(request.followerId) }) { Text("Reject") }
                                }
                            }
                        }
                    }
                }
            }
            if (state.posts.isEmpty() && !state.isLoading) {
                item { EmptyState("No posts yet. Follow people or create the first post.") }
            }
            items(state.posts, key = { it.id }) { post ->
                PostCard(
                    post = post,
                    viewerId = viewerId,
                    actions = PostActions(
                        onOpen = { onOpenPost(it.id) },
                        onOpenProfile = onOpenProfile,
                        onLike = onLike,
                        onBookmark = onBookmark,
                        onRepost = onRepost,
                        onQuote = { onQuote(it.id) },
                        onComment = { onOpenPost(it.id) },
                        onReport = { reportTarget = it },
                        onDelete = onDelete,
                        onFeedback = onFeedback,
                    ),
                )
                if (post.poll.isNotEmpty()) {
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        post.poll.forEach { option ->
                            OutlinedButton(onClick = { onVote(option.id, post) }) {
                                Text(option.optionText.take(18), style = MaterialTheme.typography.labelSmall)
                            }
                        }
                    }
                }
            }
            if (state.recommendedPages.isNotEmpty()) {
                item {
                    Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text("Recommended Pages", fontWeight = FontWeight.SemiBold)
                        state.recommendedPages.forEach { page ->
                            Row(
                                modifier = Modifier.fillMaxWidth().clickable { onOpenPage(page.id) }.padding(vertical = 4.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Avatar(page.name, page.avatarUrl, size = 36.dp)
                                Column(Modifier.weight(1f)) {
                                    Text(page.name, fontWeight = FontWeight.Medium)
                                    if (state.showReasons) {
                                        Text(page.reason, style = MaterialTheme.typography.bodySmall)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if (state.recommendedGroups.isNotEmpty()) {
                item {
                    Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text("Recommended Groups", fontWeight = FontWeight.SemiBold)
                        state.recommendedGroups.forEach { group ->
                            Row(
                                modifier = Modifier.fillMaxWidth().clickable { onOpenCommunity(group.id) }.padding(vertical = 4.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Avatar(group.name, group.avatarUrl, size = 36.dp)
                                Column(Modifier.weight(1f)) {
                                    Text(group.name, fontWeight = FontWeight.Medium)
                                    if (state.showReasons) {
                                        Text(group.reason, style = MaterialTheme.typography.bodySmall)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if (state.recommendedAccounts.isNotEmpty()) {
                item {
                    Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text("Recommended Accounts", fontWeight = FontWeight.SemiBold)
                        state.recommendedAccounts.forEach { account ->
                            Row(
                                modifier = Modifier.fillMaxWidth().clickable { onOpenProfile(account.id) }.padding(vertical = 4.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Avatar(account.displayName, account.avatarUrl, size = 36.dp)
                                Column(Modifier.weight(1f)) {
                                    Text(account.displayName, fontWeight = FontWeight.Medium)
                                    if (state.showReasons) {
                                        Text(account.reason, style = MaterialTheme.typography.bodySmall)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if (state.suggestions.isNotEmpty()) {
                item {
                    Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text("Suggested people", fontWeight = FontWeight.SemiBold)
                        state.suggestions.forEach { suggestion ->
                            Row(
                                modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Avatar(suggestion.displayName, suggestion.avatarUrl, size = 36.dp, modifier = Modifier.clickable { onOpenProfile(suggestion.id) })
                                Column(Modifier.weight(1f)) {
                                    Text(suggestion.displayName, fontWeight = FontWeight.Medium)
                                    Text("@${suggestion.username}", style = MaterialTheme.typography.bodySmall)
                                }
                                TextButton(onClick = { onFollowSuggested(suggestion.id, "none") }) { Text("Follow") }
                            }
                        }
                    }
                }
            }
        }
    }

    reportTarget?.let { target ->
        ReportDialog(
            targetLabel = "post",
            onDismiss = { reportTarget = null },
            onSubmit = { reason, details ->
                onReport(target, reason, details)
                reportTarget = null
            },
        )
    }

    storyDialogFor?.let { story ->
        val authorStories = state.stories.filter { it.authorId == story.authorId }.sortedBy { it.createdAt }
        StoryViewerDialog(
            stories = authorStories,
            viewerId = viewerId,
            onDismiss = { storyDialogFor = null },
            onDelete = { onDeleteStory(it); storyDialogFor = null },
        )
    }

}

@Composable
private fun StoriesRow(
    viewerId: String,
    stories: List<Story>,
    onAddStory: (ByteArray, String, String, String, String) -> Unit,
    onOpenStory: (Story) -> Unit,
) {
    var pendingStory by remember { mutableStateOf<PickedFile?>(null) }
    var caption by remember { mutableStateOf("") }
    var privacy by remember { mutableStateOf("followers") }
    val context = androidx.compose.ui.platform.LocalContext.current
    val launcher = androidx.activity.compose.rememberLauncherForActivityResult(
        androidx.activity.result.contract.ActivityResultContracts.GetContent(),
    ) { uri ->
        if (uri != null) pendingStory = context.readPickedFile(uri)
    }
    Column(Modifier.fillMaxWidth().padding(vertical = 8.dp)) {
        LazyRow(
            contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 12.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            item {
                Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.clickable { launcher.launch("image/*") }) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
                        modifier = Modifier.size(60.dp).clip(CircleShape).background(MaterialTheme.colorScheme.primaryContainer)) {
                        Text("+", style = MaterialTheme.typography.titleLarge, color = MaterialTheme.colorScheme.onPrimaryContainer)
                    }
                    Text("Your story", style = MaterialTheme.typography.labelSmall, modifier = Modifier.padding(top = 4.dp))
                }
            }
            val grouped = stories.groupBy { it.authorId }
            items(grouped.values.toList(), key = { it.first().authorId }) { authorStories ->
                val first = authorStories.first()
                Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.clickable { onOpenStory(first) }) {
                    Avatar(
                        name = first.author.displayName,
                        url = first.author.avatarUrl,
                        size = 60.dp,
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(if (authorStories.all { it.seen }) MaterialTheme.colorScheme.surfaceVariant else MaterialTheme.colorScheme.primary),
                    )
                    Text(
                        if (first.authorId == viewerId) "You" else first.author.username.take(12),
                        style = MaterialTheme.typography.labelSmall,
                        maxLines = 1,
                        modifier = Modifier.padding(top = 4.dp),
                    )
                }
            }
        }
    }
    pendingStory?.let { picked ->
        AlertDialog(
            onDismissRequest = { pendingStory = null },
            title = { Text("New story") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(value = caption, onValueChange = { caption = it.take(300) }, label = { Text("Caption") })
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(onClick = { privacy = "followers" }) { Text(if (privacy == "followers") "● Followers" else "○ Followers") }
                        OutlinedButton(onClick = { privacy = "public" }) { Text(if (privacy == "public") "● Public" else "○ Public") }
                    }
                }
            },
            confirmButton = {
                Button(onClick = {
                    onAddStory(picked.bytes, picked.mime, picked.name, caption, privacy)
                    pendingStory = null
                    caption = ""
                }) { Text("Share") }
            },
            dismissButton = { TextButton(onClick = { pendingStory = null }) { Text("Cancel") } },
        )
    }
}

@Composable
fun StoryViewerDialog(
    stories: List<Story>,
    viewerId: String,
    onDismiss: () -> Unit,
    onDelete: (String) -> Unit,
) {
    var index by remember { mutableStateOf(0) }
    val story = stories.getOrNull(index.coerceIn(0, (stories.size - 1).coerceAtLeast(0))) ?: return
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("${story.author.displayName} · @${story.author.username}") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                MediaPreview(url = story.url, mediaType = story.mediaType)
                story.caption?.let { Text(it) }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (stories.size > 1) {
                        TextButton(onClick = { index = (index - 1 + stories.size) % stories.size }) { Text("Previous") }
                        TextButton(onClick = { index = (index + 1) % stories.size }) { Text("Next") }
                    }
                }
            }
        },
        confirmButton = {
            if (story.authorId == viewerId) {
                Button(onClick = { onDelete(story.id) }) { Text("Delete") }
            } else {
                TextButton(onClick = onDismiss) { Text("Close") }
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Close") } },
    )
}
