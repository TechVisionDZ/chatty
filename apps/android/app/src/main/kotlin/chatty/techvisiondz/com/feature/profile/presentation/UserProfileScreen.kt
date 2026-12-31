package chatty.techvisiondz.com.feature.profile.presentation

import android.content.Intent
import android.net.Uri
import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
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
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import coil3.compose.AsyncImage
import chatty.techvisiondz.com.core.model.Post
import chatty.techvisiondz.com.core.model.SocialLink
import chatty.techvisiondz.com.core.util.SocialLinks
import chatty.techvisiondz.com.core.ui.Avatar
import chatty.techvisiondz.com.core.ui.EmptyState
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.InfoBanner
import chatty.techvisiondz.com.core.ui.LabeledCheckbox
import chatty.techvisiondz.com.core.ui.LoadingRow
import chatty.techvisiondz.com.core.ui.PostActions
import chatty.techvisiondz.com.core.ui.PostCard
import chatty.techvisiondz.com.core.ui.ReportDialog
import chatty.techvisiondz.com.core.ui.ScreenHeader
import chatty.techvisiondz.com.core.ui.UserRow
import chatty.techvisiondz.com.core.ui.VerifiedBadge
import chatty.techvisiondz.com.core.ui.readPickedFile
import chatty.techvisiondz.com.core.util.formatCount

@Composable
fun UserProfileRoute(
    userId: String,
    viewerId: String,
    onBack: (() -> Unit)? = null,
    onOpenPost: (String) -> Unit = {},
    onOpenProfile: (String) -> Unit = {},
    onOpenSettings: () -> Unit = {},
    onOpenModeration: () -> Unit = {},
    onOpenConversation: (String, String) -> Unit = { _, _ -> },
    onQuote: (String) -> Unit = {},
    viewModel: UserProfileViewModel = viewModel(key = "profile-$userId-$viewerId") {
        UserProfileViewModel(userId, viewerId)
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
    UserProfileScreen(
        state = state,
        onBack = onBack,
        onRetry = viewModel::load,
        onTabSelected = viewModel::selectTab,
        onOpenPost = onOpenPost,
        onOpenProfile = onOpenProfile,
        onOpenSettings = onOpenSettings,
        onOpenModeration = onOpenModeration,
        onOpenConversation = onOpenConversation,
        onQuote = onQuote,
        onToggleFollow = viewModel::toggleFollow,
        onToggleBlock = viewModel::toggleBlock,
        onToggleMute = viewModel::toggleMute,
        onToggleFriend = viewModel::toggleFriend,
        onToggleHide = viewModel::toggleHide,
        onReportUser = viewModel::report,
        onReportPost = viewModel::reportPost,
        onAcceptRequest = viewModel::acceptRequest,
        onRejectRequest = viewModel::rejectRequest,
        onSaveProfile = viewModel::saveProfile,
        onPickAvatar = { avatarPicker.launch("image/*") },
        onPickCover = { coverPicker.launch("image/*") },
        onMessageUser = { viewModel.startConversation(onOpenConversation) },
        onLike = viewModel::toggleLike,
        onBookmark = viewModel::toggleBookmark,
        onRepost = viewModel::repost,
        onVote = viewModel::vote,
        onDeletePost = viewModel::deletePost,
        onDismissMessage = viewModel::clearMessage,
        onRequestVerification = viewModel::requestVerification,
    )
}

@Composable
fun UserProfileScreen(
    state: UserProfileUiState,
    onBack: (() -> Unit)?,
    onRetry: () -> Unit,
    onTabSelected: (String) -> Unit,
    onOpenPost: (String) -> Unit,
    onOpenProfile: (String) -> Unit,
    onOpenSettings: () -> Unit,
    onOpenModeration: () -> Unit,
    onOpenConversation: (String, String) -> Unit,
    onQuote: (String) -> Unit,
    onToggleFollow: () -> Unit,
    onToggleBlock: () -> Unit,
    onToggleMute: () -> Unit,
    onToggleFriend: () -> Unit = {},
    onToggleHide: () -> Unit = {},
    onReportUser: (String, String) -> Unit,
    onReportPost: (Post, String, String) -> Unit,
    onAcceptRequest: (String) -> Unit,
    onRejectRequest: (String) -> Unit,
    onSaveProfile: (String, String, String, String, Boolean, Boolean, List<SocialLink>) -> Unit,
    onPickAvatar: () -> Unit,
    onPickCover: () -> Unit,
    onMessageUser: () -> Unit,
    onLike: (Post) -> Unit,
    onBookmark: (Post) -> Unit,
    onRepost: (Post) -> Unit,
    onVote: (String, Post) -> Unit,
    onDeletePost: (Post) -> Unit,
    onDismissMessage: () -> Unit,
    onRequestVerification: (String?, String?, String?, String?, List<String>, String?) -> Unit = { _, _, _, _, _, _ -> },
) {
    val profile = state.profile
    val context = LocalContext.current
    val clipboard = LocalClipboardManager.current
    var editing by remember { mutableStateOf(false) }
    var reportingUser by remember { mutableStateOf(false) }
    var showVerification by remember { mutableStateOf(false) }
    var verificationCategory by remember { mutableStateOf("") }
    var verificationName by remember { mutableStateOf(profile?.displayName.orEmpty()) }
    var verificationUsername by remember { mutableStateOf(profile?.username.orEmpty()) }
    var verificationIdentification by remember { mutableStateOf("") }
    var verificationEvidence by remember { mutableStateOf("") }
    var verificationReason by remember { mutableStateOf("") }
    var reportPost by remember { mutableStateOf<Post?>(null) }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(
            title = if (state.isOwnProfile) "My profile" else "Profile",
            onBack = onBack,
            actions = {
                if (state.isOwnProfile) {
                    TextButton(onClick = onOpenSettings) { Text("Settings") }
                }
            },
        )
        ErrorBanner(state.message, onDismiss = onDismissMessage)
        ErrorBanner(state.errorMessage, onRetry = onRetry)
        if (state.isLoading && profile == null) LoadingRow("Loading profile…")
        if (profile != null) {
            LazyColumn(Modifier.fillMaxSize()) {
                item {
                    Column(Modifier.fillMaxWidth()) {
                        if (!profile.coverUrl.isNullOrBlank()) {
                            AsyncImage(
                                model = profile.coverUrl,
                                contentDescription = "Cover image",
                                contentScale = ContentScale.Crop,
                                modifier = Modifier.fillMaxWidth().height(130.dp),
                            )
                        }
                        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                Avatar(profile.displayName, profile.avatarUrl, size = 64.dp)
                                Column(Modifier.weight(1f)) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                                    ) {
                                        Text(
                                            profile.displayName,
                                            style = MaterialTheme.typography.titleMedium,
                                            fontWeight = FontWeight.Bold,
                                            maxLines = 1,
                                            overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis,
                                            modifier = Modifier.weight(1f, fill = false),
                                        )
                                        if (profile.isVip || profile.verified) {
                                            VerifiedBadge(isOwner = profile.isVip)
                                        }
                                    }
                                    Text(
                                        "@${profile.username}",
                                        color = MaterialTheme.colorScheme.primary,
                                        maxLines = 1,
                                        overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis,
                                    )
                                    if (profile.isPrivate) Text("Private account", style = MaterialTheme.typography.labelSmall)
                                }
                            }
                            if (showVerification) {
                                AlertDialog(
                                    onDismissRequest = { showVerification = false },
                                    confirmButton = {
                                        TextButton(onClick = {
                                            onRequestVerification(
                                                verificationCategory.ifBlank { null },
                                                verificationName.ifBlank { null },
                                                verificationUsername.ifBlank { null },
                                                verificationIdentification.ifBlank { null },
                                                verificationEvidence.lines().map { it.trim() }.filter { it.isNotBlank() },
                                                verificationReason.ifBlank { null },
                                            )
                                            showVerification = false
                                        }) { Text("Submit") }
                                    },
                                    dismissButton = { TextButton(onClick = { showVerification = false }) { Text("Cancel") } },
                                    title = { Text("Request verification") },
                                    text = {
                                        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                            OutlinedTextField(value = verificationCategory, onValueChange = { verificationCategory = it }, label = { Text("Category") })
                                            OutlinedTextField(value = verificationName, onValueChange = { verificationName = it }, label = { Text("Official name") })
                                            OutlinedTextField(value = verificationUsername, onValueChange = { verificationUsername = it }, label = { Text("Username") })
                                            OutlinedTextField(value = verificationIdentification, onValueChange = { verificationIdentification = it }, label = { Text("Identification") })
                                            OutlinedTextField(value = verificationEvidence, onValueChange = { verificationEvidence = it }, label = { Text("Evidence URLs (one per line)") })
                                            OutlinedTextField(value = verificationReason, onValueChange = { verificationReason = it }, label = { Text("Reason") })
                                        }
                                    },
                                )
                            }
                            profile.bio?.takeIf { it.isNotBlank() }?.let { Text(it) }
                            profile.website?.takeIf { it.isNotBlank() }?.let { Text(it, color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.bodySmall) }
                            profile.socialLinks.forEach { link ->
                                val safeUrl = SocialLinks.normalizeUrl(link.url).url ?: return@forEach
                                TextButton(
                                    onClick = {
                                        runCatching {
                                            context.startActivity(
                                                Intent(Intent.ACTION_VIEW, Uri.parse(safeUrl))
                                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                                            )
                                        }
                                    },
                                ) {
                                    Text("${link.platform}: ${link.url}")
                                }
                            }
                            if (state.isOwnProfile && !profile.verified && !profile.isVip) {
                                OutlinedButton(onClick = { showVerification = true }) { Text("Request verification") }
                                state.verificationRequests.forEach { request ->
                                    Text("Verification: ${request.status}${request.rejectionReason?.let { " - $it" } ?: ""}", style = MaterialTheme.typography.bodySmall)
                                }
                            }
                            profile.location?.takeIf { it.isNotBlank() && (profile.locationVisible || state.isOwnProfile) }?.let {
                                Text(it, style = MaterialTheme.typography.bodySmall)
                            }
                            Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                                Text("${formatCount(profile.followersCount)} Followers", fontWeight = FontWeight.Medium)
                                Text("${formatCount(profile.followingCount)} Following", fontWeight = FontWeight.Medium)
                                Text("${state.posts.size} Posts", fontWeight = FontWeight.Medium)
                            }
                            if (state.isOwnProfile) {
                                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Button(onClick = { editing = true }) { Text("Edit profile") }
                                    OutlinedButton(onClick = { onTabSelected("saved") }) { Text("Saved") }
                                    if (state.isModerator) {
                                        OutlinedButton(onClick = onOpenModeration) { Text("Moderation") }
                                    }
                                }
                            } else {
                                Row(
                                    modifier = Modifier.horizontalScroll(rememberScrollState()),
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                ) {
                                    OutlinedButton(
                                        onClick = onToggleFriend,
                                        enabled = !state.isActionBusy && !state.blockedByMe,
                                    ) {
                                        Text(
                                            when (state.friendStatus) {
                                                "friends" -> "Friends"
                                                "pending_out" -> "Friend requested"
                                                "pending_in" -> "Accept friend request"
                                                else -> "Add friend"
                                            },
                                        )
                                    }
                                    if (!state.blockedByMe) {
                                        Button(onClick = onToggleFollow) {
                                            Text(
                                                when (state.followStatus) {
                                                    "accepted" -> "Following"
                                                    "pending" -> "Requested"
                                                    else -> "Follow"
                                                },
                                            )
                                        }
                                        OutlinedButton(onClick = onMessageUser) { Text("Message") }
                                    }
                                    OutlinedButton(onClick = onToggleMute) { Text(if (state.mutedByMe) "Unmute" else "Mute") }
                                    OutlinedButton(onClick = onToggleBlock) { Text(if (state.blockedByMe) "Unblock" else "Block") }
                                    OutlinedButton(onClick = onToggleHide) { Text(if (state.hiddenByMe) "Unhide" else "Hide") }
                                    OutlinedButton(onClick = {
                                        clipboard.setText(AnnotatedString("https://chatty.app/#/u/${profile.id}"))
                                        Toast.makeText(context, "Profile link copied", Toast.LENGTH_SHORT).show()
                                    }) { Text("Share") }
                                    TextButton(onClick = { reportingUser = true }) { Text("Report") }
                                }
                            }
                        }
                    }
                }
                if (state.isOwnProfile && state.followRequests.isNotEmpty()) {
                    item {
                        Column(Modifier.padding(horizontal = 16.dp, vertical = 6.dp)) {
                            Text("Follow requests", fontWeight = FontWeight.SemiBold)
                            state.followRequests.forEach { request ->
                                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Avatar(request.displayName, request.avatarUrl, size = 32.dp)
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
                item {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .horizontalScroll(rememberScrollState())
                            .padding(horizontal = 8.dp, vertical = 4.dp),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        val tabs = if (state.isOwnProfile) listOf("posts" to "Posts", "followers" to "Followers", "following" to "Following", "saved" to "Saved")
                        else listOf("posts" to "Posts", "followers" to "Followers", "following" to "Following")
                        tabs.forEach { (key, label) ->
                            OutlinedButton(onClick = { onTabSelected(key) }) {
                                Text(
                                    if (state.tab == key) "● $label" else label,
                                    style = MaterialTheme.typography.labelSmall,
                                    maxLines = 1,
                                    softWrap = false,
                                )
                            }
                        }
                    }
                }
                when (state.tab) {
                    "followers", "following" -> {
                        if (state.followList.isEmpty()) {
                            item { EmptyState("No users to show.") }
                        }
                        items(state.followList, key = { "fl-${it.id}" }) { user ->
                            UserRow(
                                name = user.displayName,
                                username = user.username,
                                avatarUrl = user.avatarUrl,
                                onClick = { onOpenProfile(user.id) },
                            )
                        }
                    }
                    "saved" -> {
                        if (state.savedPosts.isEmpty()) item { EmptyState("No saved posts yet.") }
                        items(state.savedPosts, key = { "saved-${it.id}" }) { post ->
                            PostCard(
                                post = post,
                                viewerId = viewerIdOf(state),
                                actions = PostActions(
                                    onOpen = { onOpenPost(it.id) },
                                    onOpenProfile = onOpenProfile,
                                    onLike = onLike,
                                    onBookmark = onBookmark,
                                    onRepost = onRepost,
                                    onQuote = { onQuote(it.id) },
                                    onComment = { onOpenPost(it.id) },
                                    onReport = { reportPost = it },
                                ),
                            )
                        }
                    }
                    else -> {
                        if (state.blockedByMe) {
                            item { EmptyState("You blocked this user. Unblock to see their posts.") }
                        } else if (state.posts.isEmpty()) {
                            item { EmptyState(if (profile.isPrivate && !state.isOwnProfile && state.followStatus != "accepted") "This account is private." else "No posts yet.") }
                        }
                        items(state.posts, key = { "p-${it.id}" }) { post ->
                            PostCard(
                                post = post,
                                viewerId = viewerIdOf(state),
                                actions = PostActions(
                                    onOpen = { onOpenPost(it.id) },
                                    onOpenProfile = onOpenProfile,
                                    onLike = onLike,
                                    onBookmark = onBookmark,
                                    onRepost = onRepost,
                                    onQuote = { onQuote(it.id) },
                                    onComment = { onOpenPost(it.id) },
                                    onReport = { reportPost = it },
                                    onDelete = if (post.authorId == profile.id && state.isOwnProfile) onDeletePost else null,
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

    if (editing && profile != null) {
        var displayName by remember(profile.id) { mutableStateOf(profile.displayName) }
        var bio by remember(profile.id) { mutableStateOf(profile.bio.orEmpty()) }
        var website by remember(profile.id) { mutableStateOf(profile.website.orEmpty()) }
        var location by remember(profile.id) { mutableStateOf(profile.location.orEmpty()) }
        var locationVisible by remember(profile.id) { mutableStateOf(profile.locationVisible) }
        var isPrivate by remember(profile.id) { mutableStateOf(profile.isPrivate) }
        var editSocialLinks by remember(profile.id) { mutableStateOf(profile.socialLinks) }
        var editError by remember(profile.id) { mutableStateOf<String?>(null) }
        AlertDialog(
            onDismissRequest = { editing = false },
            title = { Text("Edit profile") },
            text = {
                Column(
                    modifier = Modifier.verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(onClick = onPickAvatar) { Text("Change avatar") }
                        OutlinedButton(onClick = onPickCover) { Text("Change cover") }
                    }
                    OutlinedTextField(value = displayName, onValueChange = { displayName = it.take(50) }, label = { Text("Display name") })
                    OutlinedTextField(value = bio, onValueChange = { bio = it.take(255) }, label = { Text("Bio") })
                    OutlinedTextField(value = website, onValueChange = { website = it.take(200) }, label = { Text("Website") })
                    OutlinedTextField(value = location, onValueChange = { location = it.take(100) }, label = { Text("Location") })
                    LabeledCheckbox("Show location on profile", locationVisible) { locationVisible = it }
                    LabeledCheckbox("Private account", isPrivate) { isPrivate = it }
                    Text("Social links", fontWeight = FontWeight.SemiBold)
                    Text(
                        "Add any platform or website. Up to ${SocialLinks.MAX_LINKS} links.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Row(
                        modifier = Modifier.horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        SocialLinks.SUGGESTIONS.forEach { suggestion ->
                            TextButton(
                                onClick = {
                                    if (editSocialLinks.size < SocialLinks.MAX_LINKS) {
                                        editSocialLinks = editSocialLinks + SocialLink(suggestion, "")
                                    }
                                },
                            ) { Text(suggestion, style = MaterialTheme.typography.labelSmall) }
                        }
                    }
                    editSocialLinks.forEachIndexed { index, link ->
                        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(4.dp),
                            ) {
                                OutlinedTextField(
                                    value = link.platform,
                                    onValueChange = { value ->
                                        val limited = value.take(SocialLinks.MAX_PLATFORM_LENGTH)
                                        editSocialLinks = editSocialLinks.mapIndexed { itemIndex, item ->
                                            if (itemIndex == index) item.copy(platform = limited) else item
                                        }
                                    },
                                    label = { Text("Platform") },
                                    modifier = Modifier.weight(1f),
                                )
                                TextButton(
                                    onClick = {
                                        editSocialLinks = editSocialLinks.filterIndexed { itemIndex, _ -> itemIndex != index }
                                    },
                                ) { Text("Remove") }
                            }
                            OutlinedTextField(
                                value = link.url,
                                onValueChange = { value ->
                                    val limited = value.take(SocialLinks.MAX_URL_LENGTH)
                                    editSocialLinks = editSocialLinks.mapIndexed { itemIndex, item ->
                                        if (itemIndex == index) item.copy(url = limited) else item
                                    }
                                },
                                label = { Text("URL") },
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }
                    }
                    OutlinedButton(
                        onClick = {
                            if (editSocialLinks.size < SocialLinks.MAX_LINKS) {
                                editSocialLinks = editSocialLinks + SocialLink("", "")
                            }
                        },
                        enabled = editSocialLinks.size < SocialLinks.MAX_LINKS,
                    ) { Text("Add social link") }
                    editError?.let { message ->
                        Text(
                            message,
                            color = MaterialTheme.colorScheme.error,
                            style = MaterialTheme.typography.bodySmall,
                        )
                    }
                }
            },
            confirmButton = {
                Button(onClick = {
                    val (normalized, validationError) = SocialLinks.validate(editSocialLinks)
                    if (validationError != null) {
                        editError = validationError
                    } else {
                        editError = null
                        onSaveProfile(displayName, bio, website, location, locationVisible, isPrivate, normalized)
                        editing = false
                    }
                }) { Text("Save") }
            },
            dismissButton = { TextButton(onClick = { editing = false }) { Text("Cancel") } },
        )
    }

    if (reportingUser) {
        ReportDialog(
            targetLabel = "user",
            onDismiss = { reportingUser = false },
            onSubmit = { reason, details ->
                onReportUser(reason, details)
                reportingUser = false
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

// The profile route shows saved posts on the owner's profile; PostCard needs the signed-in id
// only to show Delete actions, which are already controlled by the parent action.
private fun viewerIdOf(state: UserProfileUiState): String? =
    state.viewerId.takeIf { it.isNotBlank() } ?: if (state.isOwnProfile) state.profile?.id else null
