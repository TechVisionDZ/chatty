package chatty.techvisiondz.com.feature.shorts.presentation

import android.content.Intent
import android.media.MediaPlayer
import android.net.Uri
import android.widget.VideoView
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.VerticalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.ShortComment
import chatty.techvisiondz.com.core.model.ShortItem
import chatty.techvisiondz.com.core.ui.Avatar
import chatty.techvisiondz.com.core.ui.EmptyState
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.LoadingRow
import chatty.techvisiondz.com.core.ui.ReportDialog
import chatty.techvisiondz.com.core.ui.ShareToChatDialog
import chatty.techvisiondz.com.core.ui.extensionForMime
import chatty.techvisiondz.com.core.ui.readPickedFile
import chatty.techvisiondz.com.core.util.formatCount
import chatty.techvisiondz.com.core.util.formatRelative
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.launch

@Composable
fun ShortsRoute(
    viewerId: String,
    hashtag: String? = null,
    focusShortId: String? = null,
    onOpenProfile: (String) -> Unit = {},
    onBack: (() -> Unit)? = null,
) {
    val repo = remember { ChattyRepository() }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current

    var shorts by remember { mutableStateOf<List<ShortItem>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var notice by remember { mutableStateOf<String?>(null) }
    var caption by remember { mutableStateOf("") }
    var uploading by remember { mutableStateOf(false) }
    var showCreateDialog by remember { mutableStateOf(false) }
    var commentsFor by remember { mutableStateOf<ShortItem?>(null) }
    var comments by remember { mutableStateOf<List<ShortComment>>(emptyList()) }
    var commentText by remember { mutableStateOf("") }
    var activeTag by remember { mutableStateOf(hashtag) }
    var shareFor by remember { mutableStateOf<ShortItem?>(null) }
    var reportFor by remember { mutableStateOf<ShortItem?>(null) }
    var followStates by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    var muted by remember { mutableStateOf(false) }
    var isLifecycleResumed by remember { mutableStateOf(true) }

    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            isLifecycleResumed = event.targetState.isAtLeast(Lifecycle.State.RESUMED)
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    fun reload() {
        scope.launch {
            loading = true
            runCatching { repo.fetchShortsFeed(limit = 30, hashtag = activeTag) }
                .onSuccess { rows ->
                    shorts = rows
                    error = null
                    followStates = rows.map { it.authorId }.distinct().associateWith { authorId ->
                        if (authorId == viewerId) "self"
                        else runCatching { repo.fetchFollowStatus(viewerId, authorId) }.getOrDefault("none")
                    }
                }
                .onFailure { error = it.userMessage() }
            loading = false
        }
    }

    LaunchedEffect(viewerId, activeTag) {
        reload()
    }

    val picker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) {
            val file = context.readPickedFile(uri)
            if (file == null) {
                error = "Could not read the selected video."
            } else {
                uploading = true
                scope.launch {
                    runCatching {
                        val allowedMimes = listOf("video/mp4", "video/webm", "video/quicktime")
                        if (file.bytes.size > 100 * 1024 * 1024) {
                            throw IllegalArgumentException("Video must be 100 MB or smaller.")
                        }
                        if (file.mime.isNotBlank() && file.mime !in allowedMimes) {
                            throw IllegalArgumentException("Video must be MP4, WebM or MOV.")
                        }
                        val uploaded = repo.uploadPublicMedia(
                            bucket = "shorts",
                            userId = viewerId,
                            bytes = file.bytes,
                            mime = file.mime.ifBlank { "video/mp4" },
                            extension = extensionForMime(file.mime).ifBlank { "mp4" },
                        )
                        repo.createShort(
                            videoPath = uploaded.storagePath,
                            videoUrl = uploaded.url,
                            caption = caption.ifBlank { null },
                        )
                    }.onSuccess {
                        caption = ""
                        notice = "Short published."
                        showCreateDialog = false
                        reload()
                    }.onFailure { error = it.userMessage() }
                    uploading = false
                }
            }
        }
    }

    val initialIndex = remember(shorts, focusShortId) {
        if (!focusShortId.isNullOrBlank()) {
            val idx = shorts.indexOfFirst { it.id == focusShortId }
            if (idx >= 0) idx else 0
        } else 0
    }

    val pagerState = rememberPagerState(initialPage = initialIndex) { shorts.size }

    // Track views for active short
    LaunchedEffect(pagerState.currentPage, shorts.size) {
        val currentShort = shorts.getOrNull(pagerState.currentPage)
        if (currentShort != null) {
            runCatching { repo.recordShortView(currentShort.id) }
        }
    }

    Box(modifier = Modifier.fillMaxSize().background(Color.Black)) {
        if (loading && shorts.isEmpty()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                LoadingRow("Loading Shorts…")
            }
        } else if (shorts.isEmpty()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    EmptyState(if (activeTag != null) "No Shorts for #$activeTag" else "No Shorts available yet.")
                    Spacer(Modifier.height(16.dp))
                    Button(onClick = { showCreateDialog = true }) { Text("Publish a Short") }
                }
            }
        } else {
            VerticalPager(
                state = pagerState,
                modifier = Modifier.fillMaxSize(),
                key = { page -> shorts.getOrNull(page)?.id ?: page }
            ) { page ->
                val short = shorts.getOrNull(page)
                if (short != null) {
                    val isActive = (page == pagerState.currentPage) && isLifecycleResumed
                    ShortPlayerItem(
                        short = short,
                        isActive = isActive,
                        muted = muted,
                        viewerId = viewerId,
                        followStatus = followStates[short.authorId] ?: "none",
                        onOpenProfile = { onOpenProfile(short.authorId) },
                        onToggleLike = {
                            scope.launch {
                                runCatching { repo.toggleShortLike(short.id) }
                                    .onSuccess { reload() }
                                    .onFailure { error = it.userMessage() }
                            }
                        },
                        onOpenComments = {
                            commentsFor = short
                            scope.launch {
                                runCatching { repo.getShortComments(short.id) }
                                    .onSuccess { comments = it }
                                    .onFailure { error = it.userMessage() }
                            }
                        },
                        onToggleMute = { muted = !muted },
                        onShare = {
                            val send = Intent(Intent.ACTION_SEND).apply {
                                type = "text/plain"
                                putExtra(Intent.EXTRA_TEXT, "https://chatty.app/#/shorts/${short.id}")
                            }
                            context.startActivity(Intent.createChooser(send, "Share short"))
                        },
                        onShareToChat = { shareFor = short },
                        onReport = { reportFor = short },
                        onDelete = {
                            scope.launch {
                                runCatching { repo.deleteShort(short.id) }
                                    .onSuccess { notice = "Short deleted."; reload() }
                                    .onFailure { error = it.userMessage() }
                            }
                        },
                        onFollow = {
                            scope.launch {
                                runCatching {
                                    val currentStatus = followStates[short.authorId] ?: "none"
                                    if (currentStatus == "accepted") {
                                        repo.unfollowUser(short.authorId)
                                        "none"
                                    } else {
                                        repo.followUser(short.authorId)
                                    }
                                }.onSuccess { next ->
                                    followStates = followStates + (short.authorId to next)
                                }.onFailure { error = it.userMessage() }
                            }
                        },
                        onTagClick = { tag -> activeTag = tag }
                    )
                }
            }
        }

        // Top Header Overlay
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(Brush.verticalGradient(colors = listOf(Color.Black.copy(alpha = 0.7f), Color.Transparent)))
                .padding(horizontal = 16.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (onBack != null) {
                    TextButton(onClick = onBack) {
                        Text("← Back", color = Color.White, fontWeight = FontWeight.Bold)
                    }
                }
                Text(
                    text = if (activeTag != null) "#$activeTag" else "Shorts",
                    color = Color.White,
                    fontWeight = FontWeight.Bold,
                    fontSize = 20.sp
                )
                if (activeTag != null) {
                    TextButton(onClick = { activeTag = null }) {
                        Text("Clear tag", color = Color.White.copy(alpha = 0.8f), fontSize = 12.sp)
                    }
                }
            }
            Button(
                onClick = { showCreateDialog = true },
                colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.primary)
            ) {
                Text("+ Create", color = Color.White, fontWeight = FontWeight.SemiBold)
            }
        }

        ErrorBanner(error)
        if (!notice.isNullOrBlank()) {
            Surface(
                color = Color.Black.copy(alpha = 0.8f),
                shape = RoundedCornerShape(20.dp),
                modifier = Modifier.align(Alignment.TopCenter).padding(top = 60.dp)
            ) {
                Text(
                    notice ?: "",
                    color = Color.Green,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                    fontSize = 13.sp
                )
            }
        }
    }

    // Create Short Dialog
    if (showCreateDialog) {
        AlertDialog(
            onDismissRequest = { if (!uploading) showCreateDialog = false },
            title = { Text("Publish a Short") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text("Select a video and add an optional caption with hashtags.")
                    OutlinedTextField(
                        value = caption,
                        onValueChange = { caption = it.take(2200) },
                        label = { Text("Caption and #hashtags") },
                        modifier = Modifier.fillMaxWidth(),
                        maxLines = 3,
                    )
                }
            },
            confirmButton = {
                Button(
                    onClick = { picker.launch("video/*") },
                    enabled = !uploading
                ) {
                    Text(if (uploading) "Uploading…" else "Pick Video & Upload")
                }
            },
            dismissButton = {
                TextButton(
                    onClick = { showCreateDialog = false },
                    enabled = !uploading
                ) {
                    Text("Cancel")
                }
            }
        )
    }

    // Comments Modal
    commentsFor?.let { short ->
        AlertDialog(
            onDismissRequest = { commentsFor = null },
            title = { Text("Comments (${short.commentsCount})") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (comments.isEmpty()) {
                        Text("No comments yet. Be the first to comment!", style = MaterialTheme.typography.bodyMedium)
                    }
                    comments.take(30).forEach { comment ->
                        Column(modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(
                                    "${comment.authorDisplayName} · ${formatRelative(comment.createdAt)}",
                                    style = MaterialTheme.typography.labelSmall,
                                    fontWeight = FontWeight.SemiBold,
                                    modifier = Modifier.weight(1f),
                                )
                                if (comment.authorId == viewerId) {
                                    TextButton(onClick = {
                                        scope.launch {
                                            runCatching { repo.deleteShortComment(comment.id) }
                                                .onSuccess {
                                                    comments = repo.getShortComments(short.id)
                                                    reload()
                                                }
                                                .onFailure { error = it.userMessage() }
                                        }
                                    }) { Text("Delete", style = MaterialTheme.typography.labelSmall, color = Color.Red) }
                                }
                            }
                            Text(comment.content, style = MaterialTheme.typography.bodyMedium)
                        }
                    }
                    OutlinedTextField(
                        value = commentText,
                        onValueChange = { commentText = it.take(1000) },
                        label = { Text("Add a comment…") },
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            },
            confirmButton = {
                Button(
                    enabled = commentText.isNotBlank(),
                    onClick = {
                        scope.launch {
                            runCatching { repo.addShortComment(short.id, commentText) }
                                .onSuccess {
                                    commentText = ""
                                    comments = repo.getShortComments(short.id)
                                    commentsFor = short.copy(commentsCount = short.commentsCount + 1)
                                    reload()
                                }
                                .onFailure { error = it.userMessage() }
                        }
                    },
                ) { Text("Post") }
            },
            dismissButton = {
                TextButton(onClick = { commentsFor = null }) { Text("Close") }
            },
        )
    }

    // Share to Chat Dialog
    shareFor?.let { short ->
        ShareToChatDialog(
            viewerId = viewerId,
            sharedType = "short",
            sharedId = short.id,
            onDismiss = { shareFor = null },
            onShared = { title -> notice = "Shared short to $title." },
        )
    }

    // Report Dialog
    reportFor?.let { short ->
        ReportDialog(
            targetLabel = "short",
            onDismiss = { reportFor = null },
            onSubmit = { reason, details ->
                scope.launch {
                    runCatching { repo.reportContent("short", short.id, reason, details.ifBlank { null }) }
                        .onSuccess { notice = "Report submitted." }
                        .onFailure { error = it.userMessage() }
                }
                reportFor = null
            },
        )
    }
}

@Composable
private fun ShortPlayerItem(
    short: ShortItem,
    isActive: Boolean,
    muted: Boolean,
    viewerId: String,
    followStatus: String,
    onOpenProfile: () -> Unit,
    onToggleLike: () -> Unit,
    onOpenComments: () -> Unit,
    onToggleMute: () -> Unit,
    onShare: () -> Unit,
    onShareToChat: () -> Unit,
    onReport: () -> Unit,
    onDelete: () -> Unit,
    onFollow: () -> Unit,
    onTagClick: (String) -> Unit
) {
    var mediaPlayerInstance by remember { mutableStateOf<MediaPlayer?>(null) }

    Box(modifier = Modifier.fillMaxSize().background(Color.Black)) {
        // Video View Component
        AndroidView(
            modifier = Modifier.fillMaxSize(),
            factory = { ctx ->
                VideoView(ctx).apply {
                    setVideoURI(Uri.parse(short.videoUrl))
                    setOnPreparedListener { mp ->
                        mp.isLooping = true
                        mediaPlayerInstance = mp
                        val volume = if (muted || !isActive) 0f else 1f
                        mp.setVolume(volume, volume)
                        if (isActive) mp.start()
                    }
                }
            },
            update = { videoView ->
                mediaPlayerInstance?.let { mp ->
                    val volume = if (muted || !isActive) 0f else 1f
                    mp.setVolume(volume, volume)
                    if (isActive) {
                        if (!videoView.isPlaying) videoView.start()
                    } else {
                        if (videoView.isPlaying) videoView.pause()
                    }
                }
            }
        )

        // Overlay Gradient for readability
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.verticalGradient(
                        colors = listOf(
                            Color.Transparent,
                            Color.Black.copy(alpha = 0.2f),
                            Color.Black.copy(alpha = 0.85f)
                        ),
                        startY = 300f
                    )
                )
        )

        // Content & Details (Bottom Left)
        Column(
            modifier = Modifier
                .align(Alignment.BottomStart)
                .fillMaxWidth(0.78f)
                .padding(start = 16.dp, bottom = 24.dp, end = 8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            // Author row
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.clickable { onOpenProfile() }
            ) {
                Avatar(short.authorDisplayName, short.authorAvatarUrl, size = 40.dp)
                Column {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(
                            text = short.authorDisplayName + if (short.authorVerified) " ✓" else "",
                            color = Color.White,
                            fontWeight = FontWeight.Bold,
                            fontSize = 15.sp
                        )
                        if (short.authorId != viewerId && followStatus != "self") {
                            TextButton(
                                onClick = onFollow,
                                colors = ButtonDefaults.textButtonColors(contentColor = Color.White)
                            ) {
                                Text(
                                    text = when (followStatus) {
                                        "accepted" -> "Following"
                                        "pending" -> "Requested"
                                        else -> "+ Follow"
                                    },
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Bold
                                )
                            }
                        }
                    }
                    Text(
                        text = "@${short.authorUsername} · ${formatRelative(short.createdAt)}",
                        color = Color.White.copy(alpha = 0.7f),
                        fontSize = 12.sp
                    )
                }
            }

            // Caption
            if (!short.caption.isNullOrBlank()) {
                Text(
                    text = short.caption,
                    color = Color.White,
                    fontSize = 14.sp,
                    maxLines = 4
                )
            }

            // Hashtags
            if (short.hashtags.isNotEmpty()) {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    short.hashtags.forEach { tag ->
                        Surface(
                            color = Color.White.copy(alpha = 0.2f),
                            shape = RoundedCornerShape(12.dp),
                            modifier = Modifier.clickable { onTagClick(tag) }
                        ) {
                            Text(
                                text = "#$tag",
                                color = Color.White,
                                fontSize = 12.sp,
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp)
                            )
                        }
                    }
                }
            }
        }

        // Action Buttons Column (Bottom Right)
        Column(
            modifier = Modifier
                .align(Alignment.BottomEnd)
                .padding(end = 12.dp, bottom = 28.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            // Like
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                IconButton(
                    onClick = onToggleLike,
                    modifier = Modifier
                        .size(44.dp)
                        .background(Color.White.copy(alpha = 0.15f), CircleShape)
                ) {
                    Text(
                        text = if (short.likedByMe) "♥" else "♡",
                        color = if (short.likedByMe) Color.Red else Color.White,
                        fontSize = 22.sp
                    )
                }
                Text(formatCount(short.likesCount), color = Color.White, fontSize = 11.sp)
            }

            // Comments
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                IconButton(
                    onClick = onOpenComments,
                    modifier = Modifier
                        .size(44.dp)
                        .background(Color.White.copy(alpha = 0.15f), CircleShape)
                ) {
                    Text("💬", color = Color.White, fontSize = 20.sp)
                }
                Text("${short.commentsCount}", color = Color.White, fontSize = 11.sp)
            }

            // Mute / Unmute
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                IconButton(
                    onClick = onToggleMute,
                    modifier = Modifier
                        .size(44.dp)
                        .background(Color.White.copy(alpha = 0.15f), CircleShape)
                ) {
                    Text(if (muted) "🔇" else "🔊", color = Color.White, fontSize = 18.sp)
                }
                Text(if (muted) "Muted" else "Sound", color = Color.White, fontSize = 11.sp)
            }

            // Share
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                IconButton(
                    onClick = onShare,
                    modifier = Modifier
                        .size(44.dp)
                        .background(Color.White.copy(alpha = 0.15f), CircleShape)
                ) {
                    Text("↗", color = Color.White, fontSize = 20.sp)
                }
                Text("Share", color = Color.White, fontSize = 11.sp)
            }

            // Views
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Text("👁 ${formatCount(short.viewsCount)}", color = Color.White.copy(alpha = 0.8f), fontSize = 11.sp)
            }

            // Delete / Report
            if (short.authorId == viewerId) {
                TextButton(onClick = onDelete) {
                    Text("Delete", color = Color.Red.copy(alpha = 0.9f), fontSize = 11.sp)
                }
            } else {
                TextButton(onClick = onReport) {
                    Text("Report", color = Color.White.copy(alpha = 0.7f), fontSize = 11.sp)
                }
            }
        }
    }
}
