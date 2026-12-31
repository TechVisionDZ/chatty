package chatty.techvisiondz.com.feature.saved.presentation

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.Post
import chatty.techvisiondz.com.core.ui.EmptyState
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.LoadingRow
import chatty.techvisiondz.com.core.ui.PostActions
import chatty.techvisiondz.com.core.ui.PostCard
import chatty.techvisiondz.com.core.ui.ScreenHeader
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.launch

@Composable
fun SavedRoute(
    viewerId: String,
    onOpenPost: (String) -> Unit,
    onOpenProfile: (String) -> Unit,
    onQuote: (String) -> Unit,
) {
    val repo = remember { ChattyRepository() }
    val scope = rememberCoroutineScope()
    var posts by remember { mutableStateOf(emptyList<Post>()) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }

    fun load() {
        scope.launch {
            loading = true
            runCatching { repo.fetchBookmarkedPosts(viewerId) }
                .onSuccess {
                    posts = it
                    error = null
                }
                .onFailure { error = it.userMessage() }
            loading = false
        }
    }

    LaunchedEffect(viewerId) { load() }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "Saved", onBack = null)
        ErrorBanner(error)
        if (loading && posts.isEmpty()) LoadingRow("Loading saved posts…")
        if (!loading && posts.isEmpty()) EmptyState("No saved posts yet. Bookmark posts to find them here.")
        LazyColumn(Modifier.fillMaxSize()) {
            items(posts, key = { it.id }) { post ->
                PostCard(
                    post = post,
                    viewerId = viewerId,
                    actions = PostActions(
                        onOpen = { onOpenPost(it.id) },
                        onOpenProfile = onOpenProfile,
                        onLike = { item ->
                            scope.launch {
                                runCatching { repo.togglePostLike(item.id, viewerId, item.liked) }
                                    .onSuccess { load() }
                            }
                        },
                        onBookmark = { item ->
                            scope.launch {
                                runCatching { repo.toggleBookmark(item.id, viewerId, item.bookmarked) }
                                    .onSuccess { load() }
                            }
                        },
                        onComment = { onOpenPost(it.id) },
                        onQuote = { onQuote(it.id) },
                    ),
                )
            }
        }
    }
}
