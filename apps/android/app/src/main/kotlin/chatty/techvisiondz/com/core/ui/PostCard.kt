package chatty.techvisiondz.com.core.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.Post
import chatty.techvisiondz.com.core.model.PostReactionSummary
import chatty.techvisiondz.com.core.util.formatCount
import chatty.techvisiondz.com.core.util.formatRelative
import kotlinx.coroutines.launch

private val PostReactionOptions: List<Pair<String, String>> = listOf(
    "like" to "👍",
    "love" to "❤️",
    "haha" to "😂",
    "wow" to "😮",
    "sad" to "😢",
    "angry" to "😠",
    "support" to "🤗",
)

private fun reactionEmoji(type: String): String =
    PostReactionOptions.firstOrNull { it.first == type }?.second ?: type

private fun adjustReactions(
    current: List<PostReactionSummary>,
    previous: String?,
    next: String?,
): List<PostReactionSummary> {
    val counts = current.associate { it.type to it.count }.toMutableMap()
    if (previous != null) counts[previous] = (counts[previous] ?: 1) - 1
    if (next != null) counts[next] = (counts[next] ?: 0) + 1
    return PostReactionOptions.mapNotNull { (type, _) ->
        val count = counts[type] ?: 0
        if (count > 0) PostReactionSummary(type, count) else null
    }
}

data class PostActions(
    val onOpen: (Post) -> Unit = {},
    val onOpenProfile: (String) -> Unit = {},
    val onLike: (Post) -> Unit = {},
    val onBookmark: (Post) -> Unit = {},
    val onRepost: (Post) -> Unit = {},
    val onQuote: (Post) -> Unit = {},
    val onComment: (Post) -> Unit = {},
    val onReport: (Post) -> Unit = {},
    val onDelete: ((Post) -> Unit)? = null,
    val onFeedback: ((Post, String) -> Unit)? = null,
    val onShareToChat: ((Post) -> Unit)? = null,
    val onHashtagClick: ((String) -> Unit)? = null,
)

@Composable
fun PostCard(
    post: Post,
    viewerId: String?,
    actions: PostActions,
    modifier: Modifier = Modifier,
) {
    var shareTarget by remember { mutableStateOf<Post?>(null) }
    var reactionOpen by remember { mutableStateOf(false) }
    var myReaction by remember(post.id, post.myReaction) { mutableStateOf(post.myReaction) }
    var reactions by remember(post.id, post.reactions) { mutableStateOf(post.reactions) }
    val scope = rememberCoroutineScope()
    val repo = remember { ChattyRepository() }
    fun chooseReaction(type: String) {
        val next = if (myReaction == type) null else type
        val previousReaction = myReaction
        val previousReactions = reactions
        myReaction = next
        reactions = adjustReactions(reactions, previousReaction, next)
        reactionOpen = false
        scope.launch {
            runCatching { repo.setPostReaction(post.id, next) }
                .onFailure {
                    myReaction = previousReaction
                    reactions = previousReactions
                }
        }
    }
    Card(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 12.dp, vertical = 6.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
        elevation = CardDefaults.cardElevation(defaultElevation = 1.dp),
    ) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (post.repostOf != null && post.content.isBlank()) {
                Text(
                    text = "Reposted",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                val original = post.repost
                if (original != null) {
                    EmbeddedPost(original, viewerId, actions)
                } else {
                    Text("The original post is unavailable.", style = MaterialTheme.typography.bodySmall)
                }
                return@Column
            }

            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Avatar(
                    name = post.author.displayName,
                    url = post.author.avatarUrl,
                    size = 40.dp,
                    modifier = Modifier.clickable { actions.onOpenProfile(post.authorId) },
                )
                Column(Modifier.weight(1f)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            text = post.author.displayName,
                            fontWeight = FontWeight.SemiBold,
                            modifier = Modifier.clickable { actions.onOpenProfile(post.authorId) },
                        )
                        if (post.author.isVip || post.author.verified) {
                            VerifiedBadge(isOwner = post.author.isVip)
                        }
                    }
                    Text(
                        text = "@${post.author.username} · ${formatRelative(post.createdAt)}" +
                            if (post.editedAt != null) " · edited" else "",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                if (post.visibility != "public") {
                    Text(
                        text = post.visibility,
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }

            post.recommendationReason?.let { reason ->
                Text(
                    text = "Recommended: $reason",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.primary,
                )
            }

            if (post.isAnonymous && post.authorId != viewerId) {
                Text(
                    text = "Anonymous member",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }

            if (post.isHidden) {
                Text(
                    text = "This post was hidden by moderation.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.error,
                )
            }

            val displayed = if (post.visibility == "community" && post.content.isBlank()) post else post
            if (actions.onHashtagClick != null) {
                HashtagText(
                    text = displayed.content,
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurface,
                    onHashtagClick = actions.onHashtagClick!!,
                    modifier = Modifier.clickable { actions.onOpen(displayed) }
                )
            } else {
                Text(
                    text = displayed.content,
                    style = MaterialTheme.typography.bodyMedium,
                    modifier = Modifier.clickable { actions.onOpen(displayed) },
                )
            }

            post.location?.let {
                Text("Location: $it", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            post.linkUrl?.let { url ->
                Column {
                    Text(post.linkTitle ?: url, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold)
                    post.linkDescription?.let { Text(it, style = MaterialTheme.typography.bodySmall) }
                }
            }

            post.media.forEach { media ->
                MediaPreview(url = media.url, mediaType = media.mediaType)
            }

            if (post.poll.isNotEmpty()) {
                PollView(post)
            }

            val quoted = post.quoted
            if (quoted != null) {
                Card(
                    colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant),
                ) {
                    Column(Modifier.padding(10.dp)) {
                        Text(
                            "@${quoted.author.username} · ${formatRelative(quoted.createdAt)}",
                            style = MaterialTheme.typography.labelSmall,
                        )
                        Text(quoted.content, style = MaterialTheme.typography.bodySmall)
                    }
                }
            }

            Row(
                modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                TextButton(onClick = { actions.onComment(post) }) {
                    Text("Comments ${formatCount(post.commentsCount)}", maxLines = 1, softWrap = false)
                }
                TextButton(onClick = { actions.onRepost(post) }) {
                    Text((if (post.repostOf != null) "Undo " else "Repost ") + formatCount(post.repostsCount), maxLines = 1, softWrap = false)
                }
                TextButton(onClick = { actions.onLike(post) }) {
                    Text((if (post.liked) "Liked " else "Like ") + formatCount(post.likesCount), maxLines = 1, softWrap = false)
                }
                TextButton(onClick = { actions.onBookmark(post) }) {
                    Text(if (post.bookmarked) "Saved" else "Save", maxLines = 1, softWrap = false)
                }
                TextButton(onClick = { reactionOpen = !reactionOpen }) {
                    Text(myReaction?.let { "${reactionEmoji(it)} Reacted" } ?: "React", maxLines = 1, softWrap = false)
                }
            }
            if (reactions.isNotEmpty()) {
                Row(
                    modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    reactions.forEach { summary ->
                        TextButton(onClick = { chooseReaction(summary.type) }) {
                            Text(
                                "${reactionEmoji(summary.type)} ${formatCount(summary.count)}",
                                maxLines = 1,
                                softWrap = false,
                            )
                        }
                    }
                }
            }
            if (reactionOpen) {
                Row(
                    modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(2.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    PostReactionOptions.forEach { (type, emoji) ->
                        TextButton(onClick = { chooseReaction(type) }) {
                            Text(if (myReaction == type) "●$emoji" else emoji, maxLines = 1, softWrap = false)
                        }
                    }
                }
            }
            Row(
                modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                TextButton(onClick = { actions.onQuote(post) }) { Text("Quote") }
                if (actions.onShareToChat != null || viewerId != null) {
                    TextButton(
                        onClick = {
                            val share = actions.onShareToChat
                            if (share != null) share(post) else shareTarget = post
                        },
                    ) { Text("Share to chat") }
                }
                TextButton(onClick = { actions.onReport(post) }) { Text("Report") }
                if (viewerId != null && post.authorId == viewerId && actions.onDelete != null) {
                    TextButton(onClick = { actions.onDelete.invoke(post) }) { Text("Delete") }
                }
            }
            actions.onFeedback?.let { feedback ->
                if (viewerId == null || post.authorId != viewerId) {
                    Row(
                        modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(2.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            "Tune feed:",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        TextButton(onClick = { feedback(post, "not_interested") }) { Text("Not interested", maxLines = 1, softWrap = false) }
                        TextButton(onClick = { feedback(post, "show_less") }) { Text("Show less", maxLines = 1, softWrap = false) }
                        TextButton(onClick = { feedback(post, "hide_post") }) { Text("Hide post", maxLines = 1, softWrap = false) }
                        if (!post.isAnonymous) {
                            TextButton(onClick = { feedback(post, "hide_author") }) { Text("Hide account", maxLines = 1, softWrap = false) }
                        }
                        TextButton(onClick = { feedback(post, "hide_topic") }) { Text("Hide topic", maxLines = 1, softWrap = false) }
                    }
                }
            }
        }
    }
    val target = shareTarget
    if (target != null && viewerId != null) {
        ShareToChatDialog(
            viewerId = viewerId,
            sharedType = "post",
            sharedId = if (target.repostOf != null && target.content.isBlank() && target.repost != null) target.repost.id else target.id,
            onDismiss = { shareTarget = null },
        )
    }
}

@Composable
private fun EmbeddedPost(post: Post, viewerId: String?, actions: PostActions) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Avatar(post.author.displayName, post.author.avatarUrl, size = 32.dp)
            Text(post.author.displayName, fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.bodyMedium, maxLines = 1)
            if (post.author.isVip || post.author.verified) {
                VerifiedBadge(isOwner = post.author.isVip)
            }
            Text(
                "@${post.author.username} · ${formatRelative(post.createdAt)}",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        Text(post.content, style = MaterialTheme.typography.bodyMedium)
        post.media.forEach { MediaPreview(it.url, it.mediaType) }
        if (post.poll.isNotEmpty()) PollView(post)
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            TextButton(onClick = { actions.onLike(post) }) {
                Text((if (post.liked) "Liked " else "Like ") + formatCount(post.likesCount))
            }
            TextButton(onClick = { actions.onComment(post) }) { Text("Comments ${formatCount(post.commentsCount)}") }
            TextButton(onClick = { actions.onReport(post) }) { Text("Report") }
        }
        Spacer(Modifier.height(2.dp))
    }
}

@Composable
fun PollView(post: Post) {
    val total = post.poll.sumOf { it.votesCount }.coerceAtLeast(1)
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        post.poll.forEach { option ->
            val selected = post.votedOptionId == option.id
            Column {
                Text(
                    text = (if (selected) "● " else "○ ") + option.optionText,
                    style = MaterialTheme.typography.bodyMedium,
                    fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                )
                LinearProgressIndicator(
                    progress = { option.votesCount.toFloat() / total },
                    modifier = Modifier.fillMaxWidth().padding(top = 3.dp),
                )
                Text(
                    "${option.votesCount} votes",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        Text(
            "Total votes: ${post.poll.sumOf { it.votesCount }}",
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}
