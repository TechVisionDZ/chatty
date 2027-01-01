package chatty.techvisiondz.com.feature.pages.presentation

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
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
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import coil3.compose.AsyncImage
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.PageMember
import chatty.techvisiondz.com.core.model.PageSummary
import chatty.techvisiondz.com.core.model.Post
import chatty.techvisiondz.com.core.ui.Avatar
import chatty.techvisiondz.com.core.ui.EmptyState
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.LabeledCheckbox
import chatty.techvisiondz.com.core.ui.LoadingRow
import chatty.techvisiondz.com.core.ui.PostActions
import chatty.techvisiondz.com.core.ui.PostCard
import chatty.techvisiondz.com.core.ui.ReportDialog
import chatty.techvisiondz.com.core.ui.ScreenHeader
import chatty.techvisiondz.com.core.ui.VerifiedBadge
import chatty.techvisiondz.com.core.ui.extensionForMime
import chatty.techvisiondz.com.core.ui.readPickedFile
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

data class PageDetailUiState(
    val page: PageSummary? = null,
    val posts: List<Post> = emptyList(),
    val members: List<PageMember> = emptyList(),
    val role: String? = null,
    val isFollowing: Boolean = false,
    val isLoading: Boolean = true,
    val isBusy: Boolean = false,
    val message: String? = null,
    val error: String? = null,
    val viewerId: String = "",
) {
    val canManage: Boolean
        get() = page?.ownerId == viewerId || role in listOf("owner", "admin")
}

class PageDetailViewModel(
    private val pageId: String,
    private val viewerId: String,
    private val repo: ChattyRepository = ChattyRepository(),
) : ViewModel() {
    private val _uiState = MutableStateFlow(PageDetailUiState(viewerId = viewerId))
    val uiState: StateFlow<PageDetailUiState> = _uiState.asStateFlow()

    init {
        load()
    }

    fun load() {
        _uiState.update { it.copy(isLoading = true) }
        viewModelScope.launch {
            runCatching {
                val page = repo.fetchPageById(pageId)
                val role = if (page?.ownerId == viewerId) "owner" else repo.fetchPageRole(pageId, viewerId)
                val posts = runCatching { repo.fetchPagePosts(viewerId, pageId) }.getOrDefault(emptyList())
                val members = runCatching { repo.fetchPageMembers(pageId) }.getOrDefault(emptyList())
                PageBundle(page, role, posts, members)
            }.onSuccess { result ->
                _uiState.update {
                    it.copy(
                        page = result.page,
                        role = result.role,
                        posts = result.posts,
                        members = result.members,
                        isFollowing = result.role == "follower",
                        isLoading = false,
                        error = null,
                    )
                }
            }.onFailure { cause ->
                _uiState.update { it.copy(isLoading = false, error = cause.userMessage()) }
            }
        }
    }

    private data class PageBundle(
        val page: PageSummary?,
        val role: String?,
        val posts: List<Post>,
        val members: List<PageMember>,
    )

    fun deletePage(onDeleted: () -> Unit) {
        _uiState.update { it.copy(isBusy = true) }
        viewModelScope.launch {
            runCatching { repo.deletePage(pageId) }
                .onSuccess {
                    _uiState.update { it.copy(isBusy = false) }
                    onDeleted()
                }
                .onFailure { cause ->
                    _uiState.update { it.copy(isBusy = false, message = cause.userMessage()) }
                }
        }
    }

    fun setMemberRole(userId: String, role: String) = act {
        repo.setPageMemberRole(pageId, userId, role)
    }

    fun removeMember(userId: String) = act {
        repo.removePageMember(pageId, userId)
    }

    private fun act(block: suspend () -> Unit) {
        _uiState.update { it.copy(isBusy = true) }
        viewModelScope.launch {
            runCatching { block() }
                .onSuccess {
                    _uiState.update { it.copy(isBusy = false, message = null) }
                    load()
                }
                .onFailure { cause ->
                    _uiState.update { it.copy(isBusy = false, message = cause.userMessage()) }
                }
        }
    }

    fun toggleFollow() = act {
        if (_uiState.value.isFollowing || _uiState.value.role != null) {
            repo.unfollowPage(pageId, viewerId)
        } else {
            repo.followPage(pageId)
        }
    }

    fun updatePage(
        name: String,
        username: String,
        description: String,
        category: String,
        website: String,
        contactInfo: String,
        isPrivate: Boolean,
    ) = act {
        repo.updatePage(
            pageId,
            buildJsonObject {
                put("name", name.trim())
                put("username", username.trim().lowercase())
                put("description", description.trim())
                put("category", category.trim())
                put("website", website.trim())
                put("contact_info", contactInfo.trim())
                put("is_private", isPrivate)
            },
        )
    }

    fun uploadImage(kind: String, bytes: ByteArray, mime: String) = act {
        val ext = extensionForMime(mime)
        repo.uploadPageImage(pageId, viewerId, kind, bytes, mime, ext)
    }

    fun publish(content: String, picked: List<Triple<ByteArray, String, String>>) =
        act {
            val uploaded = mutableListOf<chatty.techvisiondz.com.core.model.UploadedMedia>()
            val types = mutableListOf<String>()
            picked.forEach { (bytes, mime, _) ->
                val isVideo = mime.startsWith("video/")
                val bucket = if (isVideo) "post-videos" else "posts"
                val item = repo.uploadPublicMedia(bucket, viewerId, bytes, mime, extensionForMime(mime))
                uploaded += item
                types += if (isVideo) "video" else "image"
            }
            repo.createPagePost(pageId, content.trim(), uploaded, types)
        }

    private fun updatePost(postId: String, transform: (Post) -> Post) {
        _uiState.update { state ->
            state.copy(posts = state.posts.map { if (it.id == postId) transform(it) else it })
        }
    }

    fun toggleLike(post: Post) {
        viewModelScope.launch {
            runCatching { repo.togglePostLike(post.id, viewerId, post.liked) }
                .onSuccess {
                    updatePost(post.id) {
                        it.copy(liked = !it.liked, likesCount = (it.likesCount + if (it.liked) -1 else 1).coerceAtLeast(0))
                    }
                }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun toggleBookmark(post: Post) {
        viewModelScope.launch {
            runCatching { repo.toggleBookmark(post.id, viewerId, post.bookmarked) }
                .onSuccess { updatePost(post.id) { it.copy(bookmarked = !it.bookmarked) } }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun repost(post: Post) = act {
        if (post.repostOf != null && post.authorId == viewerId) repo.unrepost(post.repostOf, viewerId) else repo.repost(post.id)
    }

    fun deletePost(post: Post) = act { repo.deletePost(post.id) }

    fun reportPost(post: Post, reason: String, details: String) {
        viewModelScope.launch {
            runCatching { repo.reportContent("post", post.id, reason, details) }
                .onSuccess { _uiState.update { it.copy(message = "Report submitted.") } }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun clearMessage() = _uiState.update { it.copy(message = null) }
}

@Composable
fun PageDetailRoute(
    pageId: String,
    viewerId: String,
    onBack: (() -> Unit)? = null,
    onDeleted: () -> Unit = { onBack?.invoke() },
    onOpenPost: (String) -> Unit = {},
    onOpenProfile: (String) -> Unit = {},
    onQuote: (String) -> Unit = {},
    viewModel: PageDetailViewModel = viewModel(key = "page-$pageId-$viewerId") {
        PageDetailViewModel(pageId, viewerId)
    },
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val avatarPicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) context.readPickedFile(uri)?.let {
            viewModel.uploadImage("avatar", it.bytes, it.mime)
        }
    }
    val coverPicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) context.readPickedFile(uri)?.let {
            viewModel.uploadImage("cover", it.bytes, it.mime)
        }
    }
    PageDetailScreen(
        state = state,
        viewerId = viewerId,
        onBack = onBack,
        onRetry = viewModel::load,
        onToggleFollow = viewModel::toggleFollow,
        onUpdatePage = viewModel::updatePage,
        onDeletePage = { viewModel.deletePage(onDeleted) },
        onSetMemberRole = viewModel::setMemberRole,
        onRemoveMember = viewModel::removeMember,
        onPickAvatar = { avatarPicker.launch("image/*") },
        onPickCover = { coverPicker.launch("image/*") },
        onPublish = viewModel::publish,
        onOpenPost = onOpenPost,
        onOpenProfile = onOpenProfile,
        onQuote = onQuote,
        onLike = viewModel::toggleLike,
        onBookmark = viewModel::toggleBookmark,
        onRepost = viewModel::repost,
        onDelete = viewModel::deletePost,
        onReport = viewModel::reportPost,
        onDismissMessage = viewModel::clearMessage,
    )
}

@Composable
fun PageDetailScreen(
    state: PageDetailUiState,
    viewerId: String,
    onBack: (() -> Unit)?,
    onRetry: () -> Unit,
    onToggleFollow: () -> Unit,
    onUpdatePage: (String, String, String, String, String, String, Boolean) -> Unit,
    onDeletePage: () -> Unit = {},
    onSetMemberRole: (String, String) -> Unit = { _, _ -> },
    onRemoveMember: (String) -> Unit = {},
    onPickAvatar: () -> Unit,
    onPickCover: () -> Unit,
    onPublish: (String, List<Triple<ByteArray, String, String>>) -> Unit,
    onOpenPost: (String) -> Unit,
    onOpenProfile: (String) -> Unit,
    onQuote: (String) -> Unit,
    onLike: (Post) -> Unit,
    onBookmark: (Post) -> Unit,
    onRepost: (Post) -> Unit,
    onDelete: (Post) -> Unit,
    onReport: (Post, String, String) -> Unit,
    onDismissMessage: () -> Unit,
) {
    val page = state.page
    val context = LocalContext.current
    var editing by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    var composerText by remember { mutableStateOf("") }
    var picked by remember { mutableStateOf(listOf<Triple<ByteArray, String, String>>()) }
    var composerError by remember { mutableStateOf<String?>(null) }
    var reportPost by remember { mutableStateOf<Post?>(null) }

    val mediaPicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) {
            val pickedFile = context.readPickedFile(uri)
            if (pickedFile != null) {
                val isVideo = pickedFile.mime.startsWith("video/")
                val hasVideo = picked.any { it.second.startsWith("video/") }
                if (picked.size >= 4) {
                    composerError = "A post can include at most 4 media items."
                } else if ((isVideo && picked.isNotEmpty()) || (!isVideo && hasVideo)) {
                    composerError = "A video cannot be combined with other media."
                } else {
                    composerError = null
                    picked = picked + Triple(pickedFile.bytes, pickedFile.mime, pickedFile.name)
                }
            }
        }
    }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = page?.name ?: "Page", onBack = onBack)
        ErrorBanner(state.error, onRetry = onRetry)
        ErrorBanner(state.message, onDismiss = onDismissMessage)
        if (state.isLoading && page == null) LoadingRow("Loading page…")
        if (page == null && !state.isLoading) EmptyState("This page is unavailable or private.")
        if (page != null) {
            LazyColumn(Modifier.fillMaxSize()) {
                item {
                    Column(Modifier.fillMaxWidth()) {
                        if (!page.coverUrl.isNullOrBlank()) {
                            AsyncImage(
                                model = page.coverUrl,
                                contentDescription = "Page cover",
                                contentScale = ContentScale.Crop,
                                modifier = Modifier.fillMaxWidth().height(140.dp),
                            )
                        } else {
                            Card(
                                modifier = Modifier.fillMaxWidth().height(100.dp),
                                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.primaryContainer),
                            ) {}
                        }
                        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(12.dp),
                            ) {
                                Avatar(page.name, page.avatarUrl, size = 64.dp)
                                Column(Modifier.weight(1f)) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                                    ) {
                                        Text(
                                            page.name,
                                            style = MaterialTheme.typography.titleMedium,
                                            fontWeight = FontWeight.Bold,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                            modifier = Modifier.weight(1f, fill = false),
                                        )
                                        if (page.isOwnerPage || page.verified) {
                                            VerifiedBadge(isOwner = page.isOwnerPage)
                                        }
                                    }
                                    Text(
                                        "@${page.username}",
                                        color = MaterialTheme.colorScheme.primary,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                    Text(
                                        buildString {
                                            page.category?.takeIf { it.isNotBlank() }?.let { append("$it · ") }
                                            append(if (page.isPrivate) "Private" else "Public")
                                            append(" · ${page.followersCount} followers")
                                        },
                                        style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                }
                            }
                            page.description?.takeIf { it.isNotBlank() }?.let { Text(it) }
                            page.website?.takeIf { it.isNotBlank() }?.let {
                                Text(it, color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.bodySmall)
                            }
                            page.contactInfo?.takeIf { it.isNotBlank() }?.let {
                                Text(it, style = MaterialTheme.typography.bodySmall)
                            }
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                if (!state.isFollowing && state.role == null) {
                                    Button(onClick = onToggleFollow, enabled = !state.isBusy) { Text("Follow page") }
                                } else if (state.isFollowing) {
                                    OutlinedButton(onClick = onToggleFollow, enabled = !state.isBusy) { Text("Unfollow") }
                                }
                                if (state.canManage) {
                                    OutlinedButton(onClick = { editing = true }) { Text("Manage page") }
                                }
                                if (page.ownerId == viewerId) {
                                    OutlinedButton(onClick = { confirmDelete = true }, enabled = !state.isBusy) {
                                        Text("Delete page")
                                    }
                                }
                            }
                            if (state.members.isNotEmpty()) {
                                Text(
                                    "Members and roles",
                                    fontWeight = FontWeight.SemiBold,
                                    style = MaterialTheme.typography.titleSmall,
                                )
                                state.members.forEach { member ->
                                    val showControls = state.canManage &&
                                        member.role != "owner" &&
                                        member.userId != viewerId
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                                    ) {
                                        Avatar(member.displayName, member.avatarUrl, size = 32.dp)
                                        Column(Modifier.weight(1f)) {
                                            Text(
                                                member.displayName,
                                                style = MaterialTheme.typography.bodyMedium,
                                                fontWeight = FontWeight.Medium,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                            )
                                            Text(
                                                "@${member.username} · ${member.role}",
                                                style = MaterialTheme.typography.labelSmall,
                                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                            )
                                        }
                                    }
                                    if (showControls) {
                                        Row(
                                            modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                                            horizontalArrangement = Arrangement.spacedBy(2.dp),
                                        ) {
                                            listOf("admin", "moderator", "follower").filter { it != member.role }.forEach { role ->
                                                TextButton(
                                                    onClick = { onSetMemberRole(member.userId, role) },
                                                    enabled = !state.isBusy,
                                                ) { Text("Make $role", maxLines = 1, softWrap = false) }
                                            }
                                            TextButton(
                                                onClick = { onRemoveMember(member.userId) },
                                                enabled = !state.isBusy,
                                            ) { Text("Remove", maxLines = 1, softWrap = false) }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                if (state.canManage) {
                    item {
                        Card(
                            modifier = Modifier.fillMaxWidth().padding(12.dp),
                            colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
                        ) {
                            Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                Text("Publish as ${page.name}", fontWeight = FontWeight.SemiBold)
                                OutlinedTextField(
                                    value = composerText,
                                    onValueChange = { composerText = it.take(2000) },
                                    label = { Text("Write a post") },
                                    modifier = Modifier.fillMaxWidth(),
                                )
                                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    OutlinedButton(onClick = { mediaPicker.launch("image/*") }) { Text("Add image") }
                                    OutlinedButton(onClick = { mediaPicker.launch("video/*") }) { Text("Add video") }
                                }
                                if (picked.isNotEmpty()) {
                                    Text("${picked.size} media item(s) attached", style = MaterialTheme.typography.bodySmall)
                                    TextButton(onClick = { picked = emptyList() }) { Text("Clear media") }
                                }
                                composerError?.let { Text(it, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall) }
                                Button(
                                    enabled = !state.isBusy && (composerText.isNotBlank() || picked.isNotEmpty()),
                                    onClick = {
                                        onPublish(composerText, picked)
                                        composerText = ""
                                        picked = emptyList()
                                    },
                                ) { Text(if (state.isBusy) "Publishing…" else "Publish") }
                            }
                        }
                    }
                }
                item {
                    Text(
                        "Page posts",
                        fontWeight = FontWeight.SemiBold,
                        style = MaterialTheme.typography.titleMedium,
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
                    )
                }
                if (state.posts.isEmpty()) {
                    item { EmptyState("No posts from this page yet.") }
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
                            onReport = { reportPost = it },
                            onDelete = if (state.canManage) onDelete else null,
                        ),
                    )
                }
            }
        }
    }

    if (editing && page != null) {
        var name by remember(page.id) { mutableStateOf(page.name) }
        var username by remember(page.id) { mutableStateOf(page.username) }
        var description by remember(page.id) { mutableStateOf(page.description.orEmpty()) }
        var category by remember(page.id) { mutableStateOf(page.category.orEmpty()) }
        var website by remember(page.id) { mutableStateOf(page.website.orEmpty()) }
        var contact by remember(page.id) { mutableStateOf(page.contactInfo.orEmpty()) }
        var isPrivate by remember(page.id) { mutableStateOf(page.isPrivate) }
        AlertDialog(
            onDismissRequest = { editing = false },
            title = { Text("Manage page") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(onClick = onPickAvatar) { Text("Change picture") }
                        OutlinedButton(onClick = onPickCover) { Text("Change cover") }
                    }
                    OutlinedTextField(value = name, onValueChange = { name = it.take(100) }, label = { Text("Page name") }, singleLine = true)
                    OutlinedTextField(value = username, onValueChange = { username = it.take(40) }, label = { Text("Username") }, singleLine = true)
                    OutlinedTextField(value = category, onValueChange = { category = it.take(60) }, label = { Text("Category") }, singleLine = true)
                    OutlinedTextField(value = description, onValueChange = { description = it.take(1000) }, label = { Text("Description") })
                    OutlinedTextField(value = website, onValueChange = { website = it.take(200) }, label = { Text("Website") }, singleLine = true)
                    OutlinedTextField(value = contact, onValueChange = { contact = it.take(200) }, label = { Text("Contact info") }, singleLine = true)
                    LabeledCheckbox("Private page", isPrivate) { isPrivate = it }
                }
            },
            confirmButton = {
                Button(onClick = {
                    onUpdatePage(name, username, description, category, website, contact, isPrivate)
                    editing = false
                }) { Text("Save") }
            },
            dismissButton = { TextButton(onClick = { editing = false }) { Text("Cancel") } },
        )
    }
    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text("Delete this page permanently?") },
            text = { Text("The page, its posts and followers will be removed. This cannot be undone.") },
            confirmButton = {
                Button(onClick = {
                    confirmDelete = false
                    onDeletePage()
                }) { Text("Delete page") }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text("Cancel") } },
        )
    }
    reportPost?.let { post ->
        ReportDialog(
            targetLabel = "post",
            onDismiss = { reportPost = null },
            onSubmit = { reason, details ->
                onReport(post, reason, details)
                reportPost = null
            },
        )
    }
}
