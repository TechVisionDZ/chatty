package chatty.techvisiondz.com.feature.post.presentation

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Button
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.Comment
import chatty.techvisiondz.com.core.model.Post
import chatty.techvisiondz.com.core.ui.Avatar
import chatty.techvisiondz.com.core.ui.EmptyState
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.InfoBanner
import chatty.techvisiondz.com.core.ui.LoadingRow
import chatty.techvisiondz.com.core.ui.PostActions
import chatty.techvisiondz.com.core.ui.PostCard
import chatty.techvisiondz.com.core.ui.ReportDialog
import chatty.techvisiondz.com.core.ui.ScreenHeader
import chatty.techvisiondz.com.core.util.formatRelative
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class PostDetailUiState(
    val post: Post? = null,
    val comments: List<Comment> = emptyList(),
    val isLoading: Boolean = true,
    val isSubmitting: Boolean = false,
    val error: String? = null,
    val message: String? = null,
)

class PostDetailViewModel(
    private val postId: String,
    private val viewerId: String,
    private val repo: ChattyRepository = ChattyRepository(),
) : ViewModel() {
    private val _uiState = MutableStateFlow(PostDetailUiState())
    val uiState: StateFlow<PostDetailUiState> = _uiState.asStateFlow()

    init {
        refresh()
    }

    fun refresh() {
        _uiState.update { it.copy(isLoading = true, error = null) }
        viewModelScope.launch {
            runCatching {
                val post = repo.fetchPost(postId, viewerId)
                val comments = repo.fetchComments(postId, viewerId)
                post to comments
            }.onSuccess { (post, comments) ->
                _uiState.update { it.copy(post = post, comments = comments, isLoading = false) }
            }.onFailure { cause ->
                _uiState.update { it.copy(isLoading = false, error = cause.userMessage()) }
            }
        }
    }

    private fun act(block: suspend () -> Unit) {
        if (_uiState.value.isSubmitting) return
        _uiState.update { it.copy(isSubmitting = true) }
        viewModelScope.launch {
            runCatching { block() }
                .onSuccess { _uiState.update { it.copy(isSubmitting = false) } }
                .onFailure { cause -> _uiState.update { it.copy(isSubmitting = false, message = cause.userMessage()) } }
        }
    }

    private fun updatePost(transform: (Post) -> Post) {
        _uiState.update { state ->
            val current = state.post ?: return@update state
            state.copy(post = transform(current))
        }
    }

    fun toggleLike() = act {
        val post = _uiState.value.post ?: return@act
        repo.togglePostLike(post.id, viewerId, post.liked)
        updatePost { it.copy(liked = !it.liked, likesCount = (it.likesCount + if (it.liked) -1 else 1).coerceAtLeast(0)) }
    }

    fun toggleBookmark() = act {
        val post = _uiState.value.post ?: return@act
        repo.toggleBookmark(post.id, viewerId, post.bookmarked)
        updatePost { it.copy(bookmarked = !it.bookmarked) }
    }

    fun repost() = act {
        val post = _uiState.value.post ?: return@act
        if (post.repostOf != null && post.authorId == viewerId) repo.unrepost(post.repostOf, viewerId) else repo.repost(post.id)
        refresh()
    }

    fun vote(optionId: String) = act {
        if (_uiState.value.post?.votedOptionId == optionId) return@act
        repo.votePoll(optionId)
        refresh()
    }

    fun deletePost(onDeleted: () -> Unit) = act {
        repo.deletePost(postId)
        onDeleted()
    }

    fun editPost(content: String) = act {
        repo.updatePostContent(postId, content)
        refresh()
    }

    fun addComment(content: String, parentId: String?) {
        if (content.isBlank() || _uiState.value.isSubmitting) return
        _uiState.update { it.copy(isSubmitting = true, error = null) }
        viewModelScope.launch {
            runCatching { repo.addComment(postId, viewerId, parentId, content) }
                .onSuccess {
                    _uiState.update { it.copy(isSubmitting = false, message = if (parentId == null) "Comment posted." else "Reply posted.") }
                    refresh()
                }
                .onFailure { cause -> _uiState.update { it.copy(isSubmitting = false, message = cause.userMessage()) } }
        }
    }

    fun deleteComment(commentId: String) = act {
        repo.deleteComment(commentId)
        refresh()
    }

    fun toggleCommentLike(comment: Comment) = act {
        repo.toggleCommentLike(comment.id, viewerId, comment.liked)
        _uiState.update { state ->
            state.copy(comments = state.comments.map {
                if (it.id == comment.id) it.copy(liked = !it.liked, likesCount = (it.likesCount + if (it.liked) -1 else 1).coerceAtLeast(0)) else it
            })
        }
    }

    fun report(targetType: String, targetId: String, reason: String, details: String) = act {
        repo.reportContent(targetType, targetId, reason, details)
        _uiState.update { it.copy(message = "Report submitted.") }
    }
}

@Composable
fun PostDetailRoute(
    postId: String,
    viewerId: String,
    onBack: () -> Unit,
    onOpenProfile: (String) -> Unit,
    onQuote: (String) -> Unit,
    viewModel: PostDetailViewModel = viewModel(key = "post-$postId-$viewerId") { PostDetailViewModel(postId, viewerId) },
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    PostDetailScreen(
        state = state,
        viewerId = viewerId,
        onBack = onBack,
        onRefresh = viewModel::refresh,
        onOpenProfile = onOpenProfile,
        onQuote = onQuote,
        onLike = viewModel::toggleLike,
        onBookmark = viewModel::toggleBookmark,
        onRepost = viewModel::repost,
        onVote = viewModel::vote,
        onDeletePost = { viewModel.deletePost(onBack) },
        onEditPost = viewModel::editPost,
        onAddComment = viewModel::addComment,
        onDeleteComment = viewModel::deleteComment,
        onLikeComment = viewModel::toggleCommentLike,
        onReport = viewModel::report,
    )
}

@Composable
fun PostDetailScreen(
    state: PostDetailUiState,
    viewerId: String,
    onBack: () -> Unit,
    onRefresh: () -> Unit,
    onOpenProfile: (String) -> Unit,
    onQuote: (String) -> Unit,
    onLike: () -> Unit,
    onBookmark: () -> Unit,
    onRepost: () -> Unit,
    onVote: (String) -> Unit,
    onDeletePost: () -> Unit,
    onEditPost: (String) -> Unit,
    onAddComment: (String, String?) -> Unit,
    onDeleteComment: (String) -> Unit,
    onLikeComment: (Comment) -> Unit,
    onReport: (String, String, String, String) -> Unit,
) {
    var commentText by remember { mutableStateOf("") }
    var replyTo by remember { mutableStateOf<Comment?>(null) }
    var reportPost by remember { mutableStateOf(false) }
    var reportComment by remember { mutableStateOf<Comment?>(null) }
    var editing by remember { mutableStateOf(false) }
    var editText by remember { mutableStateOf("") }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "Post", onBack = onBack, actions = { TextButton(onClick = onRefresh) { Text("Refresh") } })
        ErrorBanner(state.error, onRetry = onRefresh)
        ErrorBanner(state.message)
        val post = state.post
        if (state.isLoading && post == null) {
            LoadingRow("Loading post…")
        } else if (post == null) {
            EmptyState("Post is unavailable or was removed.")
        } else {
            LazyColumn(Modifier.fillMaxSize()) {
                item {
                    PostCard(
                        post = post,
                        viewerId = viewerId,
                        actions = PostActions(
                            onOpenProfile = onOpenProfile,
                            onLike = { onLike() },
                            onBookmark = { onBookmark() },
                            onRepost = { onRepost() },
                            onQuote = { onQuote(post.id) },
                            onComment = {},
                            onReport = { reportPost = true },
                            onDelete = if (post.authorId == viewerId) ({ onDeletePost() }) else null,
                        ),
                    )
                }
                if (post.poll.isNotEmpty()) {
                    item {
                        Row(
                            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            post.poll.forEach { option ->
                                OutlinedButton(onClick = { onVote(option.id) }) { Text(option.optionText.take(20)) }
                            }
                        }
                    }
                }
                if (post.authorId == viewerId) {
                    item {
                        Row(Modifier.padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            TextButton(onClick = { editing = !editing; editText = post.content }) {
                                Text(if (editing) "Cancel edit" else "Edit post")
                            }
                        }
                    }
                }
                if (editing) {
                    item {
                        Column(Modifier.padding(horizontal = 16.dp)) {
                            OutlinedTextField(value = editText, onValueChange = { editText = it.take(2000) }, modifier = Modifier.fillMaxWidth())
                            Button(onClick = { onEditPost(editText); editing = false }) { Text("Save changes") }
                        }
                    }
                }
                item {
                    Text(
                        "Comments (${state.comments.size})",
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                        fontWeight = FontWeight.SemiBold,
                    )
                }
                if (state.comments.isEmpty()) {
                    item { EmptyState("No comments yet. Start the conversation.") }
                }
                items(state.comments, key = { it.id }) { comment ->
                    val depth = commentDepth(comment, state.comments)
                    Column(Modifier.padding(start = (16 + depth * 20).dp, end = 16.dp, top = 6.dp, bottom = 6.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Avatar(comment.author.displayName, comment.author.avatarUrl, size = 30.dp)
                            Column {
                                Text(comment.author.displayName, fontWeight = FontWeight.Medium, style = MaterialTheme.typography.bodyMedium)
                                Text(
                                    "@${comment.author.username} · ${formatRelative(comment.createdAt)}" +
                                        if (comment.parentId != null) " · reply" else "",
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                        }
                        Text(comment.content, modifier = Modifier.padding(top = 4.dp))
                        Row {
                            TextButton(onClick = { onLikeComment(comment) }) {
                                Text((if (comment.liked) "Liked " else "Like ") + comment.likesCount)
                            }
                            TextButton(onClick = { replyTo = comment }) { Text("Reply") }
                            TextButton(onClick = { reportComment = comment }) { Text("Report") }
                            if (comment.authorId == viewerId) {
                                TextButton(onClick = { onDeleteComment(comment.id) }) { Text("Delete") }
                            }
                        }
                    }
                }
                item {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        replyTo?.let { target ->
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text("Replying to @${target.author.username}", style = MaterialTheme.typography.bodySmall, modifier = Modifier.weight(1f))
                                TextButton(onClick = { replyTo = null }) { Text("Cancel") }
                            }
                        }
                        OutlinedTextField(
                            value = commentText,
                            onValueChange = { commentText = it.take(1000) },
                            label = { Text(if (replyTo != null) "Write a reply…" else "Write a comment…") },
                            modifier = Modifier.fillMaxWidth(),
                        )
                        Button(
                            onClick = {
                                onAddComment(commentText, replyTo?.id)
                                commentText = ""
                                replyTo = null
                            },
                            enabled = commentText.isNotBlank() && !state.isSubmitting,
                        ) { Text(if (state.isSubmitting) "Posting…" else "Post comment") }
                    }
                }
            }
        }
    }

    if (reportPost) {
        ReportDialog(
            targetLabel = "post",
            onDismiss = { reportPost = false },
            onSubmit = { reason, details ->
                onReport("post", state.post?.id.orEmpty(), reason, details)
                reportPost = false
            },
        )
    }
    reportComment?.let { comment ->
        ReportDialog(
            targetLabel = "comment",
            onDismiss = { reportComment = null },
            onSubmit = { reason, details ->
                onReport("comment", comment.id, reason, details)
                reportComment = null
            },
        )
    }
}

private fun commentDepth(comment: Comment, all: List<Comment>): Int {
    var depth = 0
    var current = comment
    val seen = mutableSetOf<String>()
    while (current.parentId != null && depth < 6 && seen.add(current.id)) {
        val parent = all.firstOrNull { it.id == current.parentId } ?: break
        depth += 1
        current = parent
    }
    return depth
}
