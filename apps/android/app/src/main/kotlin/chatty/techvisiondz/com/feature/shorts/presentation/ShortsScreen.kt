package chatty.techvisiondz.com.feature.shorts.presentation

import android.content.Intent
import android.net.Uri
import android.widget.MediaController
import android.widget.VideoView
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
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
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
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
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.ShortComment
import chatty.techvisiondz.com.core.model.ShortItem
import chatty.techvisiondz.com.core.ui.Avatar
import chatty.techvisiondz.com.core.ui.EmptyState
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.LoadingRow
import chatty.techvisiondz.com.core.ui.ReportDialog
import chatty.techvisiondz.com.core.ui.ScreenHeader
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
    var shorts by remember { mutableStateOf<List<ShortItem>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var notice by remember { mutableStateOf<String?>(null) }
    var caption by remember { mutableStateOf("") }
    var uploading by remember { mutableStateOf(false) }
    var playing by remember { mutableStateOf<ShortItem?>(null) }
    var commentsFor by remember { mutableStateOf<ShortItem?>(null) }
    var comments by remember { mutableStateOf<List<ShortComment>>(emptyList()) }
    var commentText by remember { mutableStateOf("") }
    var activeTag by remember { mutableStateOf(hashtag) }
    var shareFor by remember { mutableStateOf<ShortItem?>(null) }
    var reportFor by remember { mutableStateOf<ShortItem?>(null) }
    var followStates by remember { mutableStateOf<Map<String, String>>(emptyMap()) }

    fun reload() {
        scope.launch {
            loading = true
            runCatching { repo.fetchShortsFeed(limit = 30, hashtag = activeTag) }
                .onSuccess { rows ->
                    shorts = rows
                    error = null
                    followStates = rows.map { it.authorId }.distinct().associateWith { authorId ->
                        if (authorId == viewerId) "self" else runCatching { repo.fetchFollowStatus(viewerId, authorId) }.getOrDefault("none")
                    }
                }
                .onFailure { error = it.userMessage() }
            loading = false
        }
    }

    LaunchedEffect(viewerId, activeTag, focusShortId) {
        reload()
        if (!focusShortId.isNullOrBlank()) {
            runCatching { repo.fetchShort(focusShortId) }.onSuccess { item ->
                if (item != null) playing = item
            }
        }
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
                        reload()
                    }.onFailure { error = it.userMessage() }
                    uploading = false
                }
            }
        }
    }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = if (activeTag != null) "#$activeTag" else "Shorts", onBack = onBack, actions = {
            if (activeTag != null) TextButton(onClick = { activeTag = null }) { Text("Clear tag") }
            TextButton(onClick = { reload() }) { Text("Refresh") }
        })
        ErrorBanner(error)
        if (!notice.isNullOrBlank()) {
            Text(notice ?: "", modifier = Modifier.padding(horizontal = 16.dp), color = MaterialTheme.colorScheme.primary)
        }
        Card(Modifier.fillMaxWidth().padding(12.dp)) {
            Column(Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text("Create a short", fontWeight = FontWeight.SemiBold)
                OutlinedTextField(
                    value = caption,
                    onValueChange = { caption = it.take(2200) },
                    label = { Text("Caption and #hashtags") },
                    modifier = Modifier.fillMaxWidth(),
                    maxLines = 3,
                )
                Button(onClick = { picker.launch("video/*") }, enabled = !uploading) {
                    Text(if (uploading) "Uploading…" else "Pick video and publish")
                }
            }
        }
        if (loading && shorts.isEmpty()) LoadingRow("Loading shorts…")
        LazyColumn(Modifier.fillMaxSize()) {
            if (!loading && shorts.isEmpty()) item { EmptyState("No shorts yet. Upload the first one!") }
            items(shorts, key = { it.id }) { short ->
                Card(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp)) {
                    Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Avatar(short.authorDisplayName, short.authorAvatarUrl, size = 36.dp)
                            Column(Modifier.weight(1f)) {
                                TextButton(onClick = { onOpenProfile(short.authorId) }) {
                                    Text(short.authorDisplayName + if (short.authorVerified) " ✓" else "")
                                }
                                Text("@${short.authorUsername} · ${formatRelative(short.createdAt)}", style = MaterialTheme.typography.labelSmall)
                            }
                        }
                        if (!short.caption.isNullOrBlank()) Text(short.caption)
                        if (short.hashtags.isNotEmpty()) {
                            Row {
                                short.hashtags.forEach { tag ->
                                    TextButton(onClick = { activeTag = tag }) {
                                        Text("#$tag", style = MaterialTheme.typography.labelSmall)
                                    }
                                }
                            }
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            if (short.authorId != viewerId) {
                                val status = followStates[short.authorId] ?: "none"
                                TextButton(onClick = {
                                    scope.launch {
                                        runCatching {
                                            if (status == "accepted") {
                                                repo.unfollowUser(short.authorId)
                                                "none"
                                            } else {
                                                repo.followUser(short.authorId)
                                            }
                                        }.onSuccess { next ->
                                            followStates = followStates + (short.authorId to next)
                                        }.onFailure { error = it.userMessage() }
                                    }
                                }) {
                                    Text(
                                        when (status) {
                                            "accepted" -> "Following"
                                            "pending" -> "Requested"
                                            else -> "Follow"
                                        },
                                    )
                                }
                            }
                            OutlinedButton(onClick = { playing = short }) { Text("Play") }
                            OutlinedButton(onClick = {
                                scope.launch {
                                    runCatching { repo.toggleShortLike(short.id) }
                                        .onSuccess { reload() }
                                        .onFailure { error = it.userMessage() }
                                }
                            }) { Text((if (short.likedByMe) "♥" else "♡") + " ${formatCount(short.likesCount)}") }
                            OutlinedButton(onClick = {
                                commentsFor = short
                                scope.launch {
                                    runCatching { repo.getShortComments(short.id) }
                                        .onSuccess { comments = it }
                                        .onFailure { error = it.userMessage() }
                                }
                            }) { Text("Comments ${short.commentsCount}") }
                            OutlinedButton(onClick = {
                                val send = Intent(Intent.ACTION_SEND).apply {
                                    type = "text/plain"
                                    putExtra(Intent.EXTRA_TEXT, "https://chatty.app/#/shorts/${short.id}")
                                }
                                context.startActivity(Intent.createChooser(send, "Share short"))
                            }) { Text("Share") }
                            if (short.authorId != viewerId) {
                                OutlinedButton(onClick = { shareFor = short }) { Text("Share to chat") }
                            }
                        }
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text("👁 ${formatCount(short.viewsCount)}", style = MaterialTheme.typography.labelSmall)
                            if (short.authorId != viewerId) {
                                TextButton(onClick = { reportFor = short }) { Text("Report") }
                            } else {
                                TextButton(onClick = {
                                    scope.launch {
                                        runCatching { repo.deleteShort(short.id) }
                                            .onSuccess { notice = "Short deleted."; reload() }
                                            .onFailure { error = it.userMessage() }
                                    }
                                }) { Text("Delete") }
                            }
                        }
                    }
                }
            }
        }
    }

    playing?.let { short ->
        AlertDialog(
            onDismissRequest = { playing = null },
            title = { Text(short.authorDisplayName) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    AndroidView(
                        modifier = Modifier.fillMaxWidth().height(360.dp),
                        factory = { ctx ->
                            VideoView(ctx).apply {
                                val controller = MediaController(ctx)
                                controller.setAnchorView(this)
                                setMediaController(controller)
                                setVideoURI(Uri.parse(short.videoUrl))
                                setOnPreparedListener { it.isLooping = true; start() }
                            }
                        },
                    )
                    if (!short.caption.isNullOrBlank()) Text(short.caption)
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    scope.launch { runCatching { repo.recordShortView(short.id) } }
                    playing = null
                }) { Text("Close") }
            },
        )
    }

    commentsFor?.let { short ->
        AlertDialog(
            onDismissRequest = { commentsFor = null },
            title = { Text("Comments (${short.commentsCount})") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    if (comments.isEmpty()) Text("No comments yet.")
                    comments.take(20).forEach { comment ->
                        Column {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(
                                    "${comment.authorDisplayName} - ${formatRelative(comment.createdAt)}",
                                    style = MaterialTheme.typography.labelSmall,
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
                                    }) { Text("Delete", style = MaterialTheme.typography.labelSmall) }
                                }
                            }
                            Text(comment.content)
                        }
                    }
                    OutlinedTextField(
                        value = commentText,
                        onValueChange = { commentText = it.take(1000) },
                        label = { Text("Add a comment") },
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
                                    reload()
                                }
                                .onFailure { error = it.userMessage() }
                        }
                    },
                ) { Text("Post") }
            },
            dismissButton = { TextButton(onClick = { commentsFor = null }) { Text("Close") } },
        )
    }

    shareFor?.let { short ->
        ShareToChatDialog(
            viewerId = viewerId,
            sharedType = "short",
            sharedId = short.id,
            onDismiss = { shareFor = null },
            onShared = { title -> notice = "Shared short to $title." },
        )
    }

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
