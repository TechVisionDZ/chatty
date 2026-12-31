package chatty.techvisiondz.com.feature.communities.presentation

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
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
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import coil3.compose.AsyncImage
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.Community
import chatty.techvisiondz.com.core.model.CommunityMember
import chatty.techvisiondz.com.core.model.Post
import chatty.techvisiondz.com.core.model.SearchUserRow
import chatty.techvisiondz.com.core.ui.Avatar
import chatty.techvisiondz.com.core.ui.EmptyState
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.LabeledCheckbox
import chatty.techvisiondz.com.core.ui.LoadingRow
import chatty.techvisiondz.com.core.ui.extensionForMime
import chatty.techvisiondz.com.core.ui.readPickedFile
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

data class CommunityDetailUiState(
    val community: Community? = null,
    val posts: List<Post> = emptyList(),
    val members: List<CommunityMember> = emptyList(),
    val pendingRequests: List<CommunityMember> = emptyList(),
    val inviteResults: List<SearchUserRow> = emptyList(),
    val tab: String = "posts",
    val isLoading: Boolean = true,
    val canManage: Boolean = false,
    val message: String? = null,
)

class CommunityDetailViewModel(
    private val communityId: String,
    private val viewerId: String,
    private val repo: ChattyRepository = ChattyRepository(),
) : ViewModel() {
    private val _uiState = MutableStateFlow(CommunityDetailUiState())
    val uiState: StateFlow<CommunityDetailUiState> = _uiState.asStateFlow()

    init {
        refresh()
    }

    fun refresh() {
        _uiState.update { it.copy(isLoading = true) }
        viewModelScope.launch {
            runCatching {
                val community = repo.fetchCommunity(communityId, viewerId)
                val canManage = community?.membershipStatus == "active" &&
                    community.membershipRole in listOf("owner", "admin", "moderator")
                val posts = if (community != null && (community.isMember || !community.isPrivate)) {
                    runCatching { repo.fetchFeed(viewerId, communityId = communityId) }.getOrDefault(emptyList())
                } else {
                    emptyList()
                }
                val members = if (community != null && (community.isMember || !community.isPrivate)) {
                    runCatching { repo.fetchCommunityMembers(communityId) }.getOrDefault(emptyList())
                } else {
                    emptyList()
                }
                val pending = if (canManage) {
                    runCatching { repo.fetchCommunityPendingRequests(communityId) }.getOrDefault(emptyList())
                } else {
                    emptyList()
                }
                CommunityBundle(community, posts, members, pending, canManage)
            }.onSuccess { bundle ->
                _uiState.update {
                    it.copy(
                        community = bundle.community,
                        posts = bundle.posts,
                        members = bundle.members,
                        pendingRequests = bundle.pending,
                        canManage = bundle.canManage,
                        isLoading = false,
                        message = null,
                    )
                }
            }.onFailure { cause ->
                _uiState.update { it.copy(isLoading = false, message = cause.userMessage()) }
            }
        }
    }

    private data class CommunityBundle(
        val community: Community?,
        val posts: List<Post>,
        val members: List<CommunityMember>,
        val pending: List<CommunityMember>,
        val canManage: Boolean,
    )

    private fun act(block: suspend () -> Unit) {
        viewModelScope.launch {
            runCatching { block() }
                .onSuccess { refresh() }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun selectTab(tab: String) = _uiState.update { it.copy(tab = tab) }

    fun toggleMembership() = act {
        val community = _uiState.value.community ?: return@act
        if (community.isMember) repo.leaveCommunity(communityId) else repo.joinCommunity(communityId)
    }

    fun approve(userId: String) = act { repo.approveCommunityRequest(communityId, userId) }
    fun reject(userId: String) = act { repo.rejectCommunityRequest(communityId, userId) }
    fun invite(userId: String) = act { repo.inviteToCommunity(communityId, userId) }
    fun setRole(userId: String, role: String) = act { repo.setCommunityMemberRole(communityId, userId, role) }
    fun removeMember(userId: String) = act { repo.removeCommunityMember(communityId, userId) }
    fun ban(userId: String, banned: Boolean) = act { repo.setCommunityBan(communityId, userId, banned) }

    fun searchInvitees(query: String) {
        if (query.isBlank()) {
            _uiState.update { it.copy(inviteResults = emptyList()) }
            return
        }
        viewModelScope.launch {
            runCatching { repo.searchUsers(query, 15) }
                .onSuccess { results -> _uiState.update { it.copy(inviteResults = results) } }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun reportCommunity(reason: String, details: String) = act {
        repo.reportContent("community", communityId, reason, details)
    }

    fun updateCommunity(name: String, description: String?, rules: String?, isPrivate: Boolean) = act {
        repo.updateCommunity(communityId, name = name, description = description, rules = rules, isPrivate = isPrivate)
    }

    fun uploadImage(kind: String, bytes: ByteArray, mime: String) = act {
        repo.uploadCommunityImage(communityId, viewerId, kind, bytes, mime, extensionForMime(mime))
    }

    private fun target(post: Post): Post = if (post.repostOf != null && post.content.isBlank()) post.repost ?: post else post

    private fun updatePost(postId: String, transform: (Post) -> Post) {
        _uiState.update { state ->
            state.copy(posts = state.posts.map { post ->
                if (post.id == postId) transform(post)
                else if (post.repost?.id == postId) post.copy(repost = transform(post.repost))
                else post
            })
        }
    }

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
            }.onSuccess { refresh() }.onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun vote(optionId: String, post: Post) {
        val actual = target(post)
        if (actual.votedOptionId == optionId) return
        viewModelScope.launch {
            runCatching { repo.votePoll(optionId) }.onSuccess { refresh() }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun deletePost(post: Post) {
        viewModelScope.launch {
            runCatching { repo.deletePost(target(post).id) }.onSuccess { refresh() }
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
fun CommunityDetailRoute(
    communityId: String,
    viewerId: String,
    onBack: () -> Unit,
    onOpenPost: (String) -> Unit,
    onOpenProfile: (String) -> Unit,
    onComposeInCommunity: (String) -> Unit,
    onQuote: (String) -> Unit,
    viewModel: CommunityDetailViewModel = viewModel(key = "community-$communityId-$viewerId") {
        CommunityDetailViewModel(communityId, viewerId)
    },
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val avatarPicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) context.readPickedFile(uri)?.let { viewModel.uploadImage("avatar", it.bytes, it.mime) }
    }
    val coverPicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) context.readPickedFile(uri)?.let { viewModel.uploadImage("cover", it.bytes, it.mime) }
    }
    CommunityDetailScreen(
        state = state,
        viewerId = viewerId,
        onBack = onBack,
        onRefresh = viewModel::refresh,
        onTabSelected = viewModel::selectTab,
        onToggleMembership = viewModel::toggleMembership,
        onOpenPost = onOpenPost,
        onOpenProfile = onOpenProfile,
        onCompose = { onComposeInCommunity(communityId) },
        onQuote = onQuote,
        onLike = viewModel::toggleLike,
        onBookmark = viewModel::toggleBookmark,
        onRepost = viewModel::repost,
        onVote = viewModel::vote,
        onDeletePost = viewModel::deletePost,
        onReportPost = viewModel::reportPost,
        onReportCommunity = viewModel::reportCommunity,
        onApprove = viewModel::approve,
        onReject = viewModel::reject,
        onInvite = viewModel::invite,
        onSearchInvitees = viewModel::searchInvitees,
        onSetRole = viewModel::setRole,
        onRemoveMember = viewModel::removeMember,
        onBan = viewModel::ban,
        onUpdateCommunity = viewModel::updateCommunity,
        onPickAvatar = { avatarPicker.launch("image/*") },
        onPickCover = { coverPicker.launch("image/*") },
    )
}

@Composable
fun CommunityDetailScreen(
    state: CommunityDetailUiState,
    viewerId: String,
    onBack: () -> Unit,
    onRefresh: () -> Unit,
    onTabSelected: (String) -> Unit,
    onToggleMembership: () -> Unit,
    onOpenPost: (String) -> Unit,
    onOpenProfile: (String) -> Unit,
    onCompose: () -> Unit,
    onQuote: (String) -> Unit,
    onLike: (Post) -> Unit,
    onBookmark: (Post) -> Unit,
    onRepost: (Post) -> Unit,
    onVote: (String, Post) -> Unit,
    onDeletePost: (Post) -> Unit,
    onReportPost: (Post, String, String) -> Unit,
    onReportCommunity: (String, String) -> Unit,
    onApprove: (String) -> Unit,
    onReject: (String) -> Unit,
    onInvite: (String) -> Unit,
    onSearchInvitees: (String) -> Unit,
    onSetRole: (String, String) -> Unit,
    onRemoveMember: (String) -> Unit,
    onBan: (String, Boolean) -> Unit,
    onUpdateCommunity: (String, String?, String?, Boolean) -> Unit = { _, _, _, _ -> },
    onPickAvatar: () -> Unit = {},
    onPickCover: () -> Unit = {},
) {
    var reportCommunity by remember { mutableStateOf(false) }
    var editing by remember { mutableStateOf(false) }
    var reportPost by remember { mutableStateOf<Post?>(null) }
    var inviteQuery by remember { mutableStateOf("") }
    val community = state.community
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = community?.name ?: "Community", onBack = onBack, actions = {
            TextButton(onClick = onRefresh) { Text("Refresh") }
            TextButton(onClick = { reportCommunity = true }) { Text("Report") }
        })
        ErrorBanner(state.message)
        if (state.isLoading && community == null) LoadingRow("Loading community…")
        if (community == null && !state.isLoading) {
            EmptyState("Community is unavailable or private.")
        }
        if (community != null) {
            LazyColumn(Modifier.fillMaxSize()) {
                item {
                    Card(
                        modifier = Modifier.fillMaxWidth().padding(12.dp),
                        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant),
                    ) {
                        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            if (!community.coverUrl.isNullOrBlank()) {
                                AsyncImage(
                                    model = community.coverUrl,
                                    contentDescription = "Group cover",
                                    contentScale = ContentScale.Crop,
                                    modifier = Modifier.fillMaxWidth().height(130.dp),
                                )
                            }
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                Avatar(name = community.name, url = community.avatarUrl, size = 48.dp)
                                Column(Modifier.weight(1f)) {
                                    Text(community.name, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, maxLines = 2)
                                    Text("@${community.slug} · ${community.membersCount} members" + if (community.isPrivate) " · private" else "", style = MaterialTheme.typography.bodySmall)
                                }
                            }
                            community.description?.let { Text(it) }
                            if (!community.rules.isNullOrBlank()) {
                                Text("Rules", fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.labelLarge)
                                Text(community.rules, style = MaterialTheme.typography.bodySmall)
                            }
                            Row(
                                modifier = Modifier.horizontalScroll(rememberScrollState()),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                when {
                                    community.isMember -> {
                                        Button(onClick = onCompose) { Text("New post") }
                                        OutlinedButton(onClick = onToggleMembership) { Text("Leave") }
                                    }
                                    community.membershipStatus == "pending" -> {
                                        OutlinedButton(onClick = onToggleMembership) { Text("Cancel join request") }
                                    }
                                    community.membershipStatus == "banned" -> {
                                        Text("You are banned from this community.", color = MaterialTheme.colorScheme.error)
                                    }
                                    else -> {
                                        Button(onClick = onToggleMembership) { Text(if (community.isPrivate) "Request to join" else "Join") }
                                    }
                                }
                                if (state.canManage) {
                                    OutlinedButton(onClick = { editing = true }) { Text("Manage group") }
                                }
                            }
                        }
                    }
                }
                item {
                    Row(
                        modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 8.dp),
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        val tabs = buildList {
                            add("posts" to "Posts")
                            add("members" to "Members")
                            if (state.canManage) {
                                add("requests" to "Requests ${state.pendingRequests.size}")
                                add("invite" to "Invite")
                            }
                        }
                        tabs.forEach { (key, label) ->
                            OutlinedButton(onClick = { onTabSelected(key) }) {
                                Text(if (state.tab == key) "● $label" else label, style = MaterialTheme.typography.labelSmall, maxLines = 1, softWrap = false)
                            }
                        }
                    }
                }
                when (state.tab) {
                    "members" -> {
                        if (state.members.isEmpty()) item { EmptyState("Members are visible to community members.") }
                        items(state.members, key = { it.userId }) { member ->
                            UserRow(
                                name = member.displayName,
                                username = "${member.username} · ${member.role}",
                                avatarUrl = member.avatarUrl,
                                onClick = { onOpenProfile(member.userId) },
                                trailing = {
                                    if (state.canManage && member.role != "owner") {
                                        Column(horizontalAlignment = Alignment.End) {
                                            Row {
                                                if (member.role == "member") {
                                                    TextButton(onClick = { onSetRole(member.userId, "moderator") }) { Text("Mod") }
                                                } else if (member.role == "moderator") {
                                                    TextButton(onClick = { onSetRole(member.userId, "admin") }) { Text("Admin") }
                                                }
                                                if (member.role != "owner") {
                                                    TextButton(onClick = { onSetRole(member.userId, "member") }) { Text("Demote") }
                                                }
                                            }
                                            Row {
                                                TextButton(onClick = { onRemoveMember(member.userId) }) { Text("Remove") }
                                                TextButton(onClick = { onBan(member.userId, true) }) { Text("Ban") }
                                            }
                                        }
                                    }
                                },
                            )
                        }
                    }
                    "requests" -> {
                        if (state.pendingRequests.isEmpty()) item { EmptyState("No pending join requests.") }
                        items(state.pendingRequests, key = { "req-${it.userId}" }) { request ->
                            UserRow(
                                name = request.displayName,
                                username = request.username,
                                avatarUrl = request.avatarUrl,
                                onClick = { onOpenProfile(request.userId) },
                                trailing = {
                                    Row {
                                        TextButton(onClick = { onApprove(request.userId) }) { Text("Approve") }
                                        TextButton(onClick = { onReject(request.userId) }) { Text("Reject") }
                                    }
                                },
                            )
                        }
                    }
                    "invite" -> {
                        item {
                            Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    OutlinedTextField(
                                        value = inviteQuery,
                                        onValueChange = { inviteQuery = it },
                                        label = { Text("Find people to invite") },
                                        modifier = Modifier.weight(1f),
                                        singleLine = true,
                                    )
                                    Button(onClick = { onSearchInvitees(inviteQuery) }, modifier = Modifier.padding(start = 8.dp)) { Text("Search") }
                                }
                                state.inviteResults.forEach { user ->
                                    UserRow(
                                        name = user.displayName,
                                        username = user.username,
                                        avatarUrl = user.avatarUrl,
                                        trailing = { TextButton(onClick = { onInvite(user.id) }) { Text("Invite") } },
                                    )
                                }
                            }
                        }
                    }
                    else -> {
                        if (state.posts.isEmpty()) item { EmptyState("No posts in this community yet.") }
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
                                    onReport = { reportPost = it },
                                    onDelete = if (post.authorId == viewerId) onDeletePost else null,
                                ),
                            )
                            if (post.poll.isNotEmpty()) {
                                Row(Modifier.padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                    post.poll.forEach { option ->
                                        OutlinedButton(onClick = { onVote(option.id, post) }) { Text(option.optionText.take(16), style = MaterialTheme.typography.labelSmall) }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    if (editing && community != null) {
        var name by remember(community.id) { mutableStateOf(community.name) }
        var description by remember(community.id) { mutableStateOf(community.description.orEmpty()) }
        var rules by remember(community.id) { mutableStateOf(community.rules.orEmpty()) }
        var isPrivate by remember(community.id) { mutableStateOf(community.isPrivate) }
        AlertDialog(
            onDismissRequest = { editing = false },
            title = { Text("Manage group") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(onClick = onPickAvatar) { Text("Change picture") }
                        OutlinedButton(onClick = onPickCover) { Text("Change cover") }
                    }
                    OutlinedTextField(value = name, onValueChange = { name = it.take(80) }, label = { Text("Name") }, singleLine = true)
                    OutlinedTextField(value = description, onValueChange = { description = it.take(1000) }, label = { Text("Description") })
                    OutlinedTextField(value = rules, onValueChange = { rules = it.take(1000) }, label = { Text("Rules") })
                    LabeledCheckbox("Private group", isPrivate) { isPrivate = it }
                }
            },
            confirmButton = {
                Button(onClick = {
                    onUpdateCommunity(name, description.ifBlank { null }, rules.ifBlank { null }, isPrivate)
                    editing = false
                }) { Text("Save") }
            },
            dismissButton = { TextButton(onClick = { editing = false }) { Text("Cancel") } },
        )
    }
    if (reportCommunity) {
        ReportDialog(
            targetLabel = "community",
            onDismiss = { reportCommunity = false },
            onSubmit = { reason, details ->
                onReportCommunity(reason, details)
                reportCommunity = false
            },
        )
    }
    reportPost?.let { post ->
        ReportDialog(
            targetLabel = "post",
            onDismiss = { reportPost = null },
            onSubmit = { reason, details ->
                onReportPost(post, reason, details)
                reportPost = null
            },
        )
    }
}
