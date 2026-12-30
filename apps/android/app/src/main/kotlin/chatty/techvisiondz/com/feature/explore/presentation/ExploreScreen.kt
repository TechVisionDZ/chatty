package chatty.techvisiondz.com.feature.explore.presentation

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Button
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
import chatty.techvisiondz.com.core.model.Community
import chatty.techvisiondz.com.core.model.Post
import chatty.techvisiondz.com.core.model.SearchUserRow
import chatty.techvisiondz.com.core.model.SuggestedUser
import chatty.techvisiondz.com.core.model.TrendingTag
import chatty.techvisiondz.com.core.ui.EmptyState
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.LoadingRow
import chatty.techvisiondz.com.core.ui.PostActions
import chatty.techvisiondz.com.core.ui.PostCard
import chatty.techvisiondz.com.core.ui.ReportDialog
import chatty.techvisiondz.com.core.ui.ScreenHeader
import chatty.techvisiondz.com.core.ui.UserRow
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class ExploreUiState(
    val query: String = "",
    val posts: List<Post> = emptyList(),
    val users: List<SearchUserRow> = emptyList(),
    val communities: List<Community> = emptyList(),
    val trending: List<TrendingTag> = emptyList(),
    val suggested: List<SuggestedUser> = emptyList(),
    val isLoading: Boolean = false,
    val hasSearched: Boolean = false,
    val error: String? = null,
    val message: String? = null,
)

class ExploreViewModel(
    private val viewerId: String,
    private val repo: ChattyRepository = ChattyRepository(),
) : ViewModel() {
    private val _uiState = MutableStateFlow(ExploreUiState())
    val uiState: StateFlow<ExploreUiState> = _uiState.asStateFlow()

    init {
        loadDiscovery()
    }

    private fun loadDiscovery() {
        viewModelScope.launch {
            runCatching {
                repo.trendingHashtags(10) to repo.suggestedUsers(10)
            }.onSuccess { (trending, suggested) ->
                _uiState.update { it.copy(trending = trending, suggested = suggested) }
            }
        }
    }

    fun updateQuery(value: String) = _uiState.update { it.copy(query = value) }

    fun search() {
        val query = _uiState.value.query.trim()
        if (query.isEmpty()) {
            _uiState.update { it.copy(posts = emptyList(), users = emptyList(), communities = emptyList(), hasSearched = false, error = null) }
            return
        }
        _uiState.update { it.copy(isLoading = true, error = null) }
        viewModelScope.launch {
            runCatching {
                val hashtag = if (query.startsWith("#")) query.removePrefix("#") else null
                val posts = repo.searchPosts(viewerId, if (hashtag != null) "" else query, hashtag)
                val users = if (hashtag != null) emptyList() else repo.searchUsers(query)
                val communities = repo.searchCommunities(if (hashtag != null) "" else query)
                Triple(posts, users, communities)
            }.onSuccess { (posts, users, communities) ->
                _uiState.update {
                    it.copy(posts = posts, users = users, communities = communities, isLoading = false, hasSearched = true)
                }
            }.onFailure { cause ->
                _uiState.update { it.copy(isLoading = false, error = cause.userMessage()) }
            }
        }
    }

    fun searchTag(tag: String) {
        _uiState.update { it.copy(query = "#$tag") }
        search()
    }

    fun toggleFollow(user: SearchUserRow) {
        viewModelScope.launch {
            runCatching {
                if (user.relationshipStatus == "none") repo.followUser(user.id) else repo.unfollowUser(user.id)
            }.onSuccess {
                _uiState.update { state ->
                    state.copy(
                        users = state.users.map {
                            if (it.id != user.id) it
                            else it.copy(
                                relationshipStatus = if (user.relationshipStatus == "none") "accepted" else "none",
                                followersCount = if (user.relationshipStatus == "none") it.followersCount + 1 else (it.followersCount - 1).coerceAtLeast(0),
                            )
                        },
                    )
                }
            }.onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun toggleSuggestedFollow(user: SuggestedUser) {
        viewModelScope.launch {
            runCatching { repo.followUser(user.id) }
                .onSuccess { _uiState.update { it.copy(message = "Follow request sent to @${user.username}.") } }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun toggleCommunityMembership(community: Community) {
        viewModelScope.launch {
            runCatching {
                if (community.isMember) repo.leaveCommunity(community.id) else repo.joinCommunity(community.id)
            }.onSuccess { status ->
                _uiState.update { state ->
                    state.copy(
                        communities = state.communities.map {
                            if (it.id == community.id) it.copy(
                                isMember = !community.isMember,
                                membersCount = if (community.isMember) (it.membersCount - 1).coerceAtLeast(0) else it.membersCount + 1,
                            ) else it
                        },
                        message = if (!community.isMember && status == "pending") "Join request sent." else null,
                    )
                }
            }.onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    private fun updatePost(postId: String, transform: (Post) -> Post) {
        _uiState.update { state ->
            state.copy(posts = state.posts.map { post ->
                when {
                    post.id == postId -> transform(post)
                    post.repost?.id == postId -> post.copy(repost = transform(post.repost))
                    post.quoted?.id == postId -> post.copy(quoted = transform(post.quoted))
                    else -> post
                }
            })
        }
    }

    private fun target(post: Post): Post =
        if (post.repostOf != null && post.content.isBlank()) post.repost ?: post else post

    fun toggleLike(post: Post) {
        val actual = target(post)
        viewModelScope.launch {
            runCatching { repo.togglePostLike(actual.id, viewerId, actual.liked) }
                .onSuccess { updatePost(actual.id) { it.copy(liked = !it.liked, likesCount = (it.likesCount + if (it.liked) -1 else 1).coerceAtLeast(0)) } }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun toggleBookmark(post: Post) {
        val actual = target(post)
        viewModelScope.launch {
            runCatching { repo.toggleBookmark(actual.id, viewerId, actual.bookmarked) }
                .onSuccess { updatePost(actual.id) { it.copy(bookmarked = !it.bookmarked) } }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun repost(post: Post) {
        val actual = target(post)
        viewModelScope.launch {
            runCatching {
                if (actual.repostOf != null && actual.authorId == viewerId) repo.unrepost(actual.repostOf, viewerId) else repo.repost(actual.id)
            }.onSuccess { search() }.onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun vote(optionId: String, post: Post) {
        val actual = target(post)
        if (actual.votedOptionId == optionId) return
        viewModelScope.launch {
            runCatching { repo.votePoll(optionId) }.onSuccess { search() }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun reportPost(post: Post, reason: String, details: String) {
        viewModelScope.launch {
            runCatching { repo.reportContent("post", target(post).id, reason, details) }
                .onSuccess { _uiState.update { it.copy(message = "Report submitted.") } }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }
}

@Composable
fun ExploreRoute(
    viewerId: String,
    onOpenPost: (String) -> Unit,
    onOpenProfile: (String) -> Unit,
    onOpenCommunity: (String) -> Unit,
    onQuote: (String) -> Unit,
    viewModel: ExploreViewModel = viewModel(key = "explore-$viewerId") { ExploreViewModel(viewerId) },
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    ExploreScreen(
        state = state,
        viewerId = viewerId,
        onQueryChange = viewModel::updateQuery,
        onSearch = viewModel::search,
        onSearchTag = viewModel::searchTag,
        onOpenPost = onOpenPost,
        onOpenProfile = onOpenProfile,
        onOpenCommunity = onOpenCommunity,
        onQuote = onQuote,
        onToggleFollow = viewModel::toggleFollow,
        onSuggestedFollow = viewModel::toggleSuggestedFollow,
        onCommunityToggle = viewModel::toggleCommunityMembership,
        onLike = viewModel::toggleLike,
        onBookmark = viewModel::toggleBookmark,
        onRepost = viewModel::repost,
        onVote = viewModel::vote,
        onReport = viewModel::reportPost,
    )
}

@Composable
fun ExploreScreen(
    state: ExploreUiState,
    viewerId: String,
    onQueryChange: (String) -> Unit,
    onSearch: () -> Unit,
    onSearchTag: (String) -> Unit,
    onOpenPost: (String) -> Unit,
    onOpenProfile: (String) -> Unit,
    onOpenCommunity: (String) -> Unit,
    onQuote: (String) -> Unit,
    onToggleFollow: (SearchUserRow) -> Unit,
    onSuggestedFollow: (SuggestedUser) -> Unit,
    onCommunityToggle: (Community) -> Unit,
    onLike: (Post) -> Unit,
    onBookmark: (Post) -> Unit,
    onRepost: (Post) -> Unit,
    onVote: (String, Post) -> Unit,
    onReport: (Post, String, String) -> Unit,
) {
    var reportTarget by remember { mutableStateOf<Post?>(null) }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "Explore")
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
                value = state.query,
                onValueChange = onQueryChange,
                label = { Text("Search posts, #hashtags, people, communities") },
                modifier = Modifier.weight(1f),
                singleLine = true,
            )
            Button(onClick = onSearch, modifier = Modifier.padding(start = 8.dp)) { Text("Search") }
        }
        ErrorBanner(state.error)
        ErrorBanner(state.message)
        if (state.isLoading) LoadingRow("Searching…")
        LazyColumn(Modifier.fillMaxSize()) {
            if (state.trending.isNotEmpty() && !state.hasSearched) {
                item {
                    Text("Trending hashtags", fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp))
                    LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp), contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 12.dp)) {
                        items(state.trending) { tag ->
                            OutlinedButton(onClick = { onSearchTag(tag.tag) }) { Text("#${tag.tag} · ${tag.postCount}") }
                        }
                    }
                }
            }
            if (state.hasSearched) {
                if (state.users.isNotEmpty()) {
                    item { Text("People", fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp)) }
                    items(state.users, key = { "user-${it.id}" }) { user ->
                        UserRow(
                            name = user.displayName,
                            username = user.username,
                            avatarUrl = user.avatarUrl,
                            onClick = { onOpenProfile(user.id) },
                            trailing = {
                                TextButton(onClick = { onToggleFollow(user) }) {
                                    Text(
                                        when (user.relationshipStatus) {
                                            "accepted" -> "Following"
                                            "pending" -> "Requested"
                                            else -> "Follow"
                                        },
                                    )
                                }
                            },
                        )
                    }
                }
                if (state.communities.isNotEmpty()) {
                    item { Text("Communities", fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp)) }
                    items(state.communities, key = { "community-${it.id}" }) { community ->
                        UserRow(
                            name = community.name,
                            username = community.slug,
                            avatarUrl = community.avatarUrl,
                            onClick = { onOpenCommunity(community.id) },
                            trailing = {
                                OutlinedButton(onClick = { onCommunityToggle(community) }) {
                                    Text(
                                        when {
                                            community.isMember -> "Leave"
                                            community.isPrivate -> "Request"
                                            else -> "Join"
                                        },
                                    )
                                }
                            },
                        )
                    }
                }
                item { Text("Posts", fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp)) }
                if (state.posts.isEmpty()) {
                    item { EmptyState("No posts matched your search.") }
                }
                items(state.posts, key = { "post-${it.id}" }) { post ->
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
                        ),
                    )
                }
            } else {
                item {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("Suggested people", fontWeight = FontWeight.SemiBold)
                        if (state.suggested.isEmpty()) {
                            Text("Search to find people and communities.", style = androidx.compose.material3.MaterialTheme.typography.bodySmall)
                        }
                        state.suggested.forEach { suggestion ->
                            UserRow(
                                name = suggestion.displayName,
                                username = suggestion.username,
                                avatarUrl = suggestion.avatarUrl,
                                onClick = { onOpenProfile(suggestion.id) },
                                trailing = { TextButton(onClick = { onSuggestedFollow(suggestion) }) { Text("Follow") } },
                            )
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
}
