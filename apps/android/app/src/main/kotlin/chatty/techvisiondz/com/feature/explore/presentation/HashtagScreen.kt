package chatty.techvisiondz.com.feature.explore.presentation

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.HashtagOverview
import chatty.techvisiondz.com.core.model.Post
import chatty.techvisiondz.com.core.model.ShortItem
import chatty.techvisiondz.com.core.ui.EmptyState
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.LoadingRow
import chatty.techvisiondz.com.core.ui.PostActions
import chatty.techvisiondz.com.core.ui.PostCard
import chatty.techvisiondz.com.core.ui.ScreenHeader
import chatty.techvisiondz.com.core.util.formatCount
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.async
import kotlinx.coroutines.launch

@Composable
fun HashtagRoute(
    viewerId: String,
    tag: String,
    onOpenPost: (Post) -> Unit = {},
    onOpenProfile: (String) -> Unit = {},
    onOpenShort: (String) -> Unit = {},
    onHashtagClick: (String) -> Unit = {},
    onBack: (() -> Unit)? = null,
) {
    val repo = remember { ChattyRepository() }
    val scope = rememberCoroutineScope()
    val normalized = remember(tag) { tag.trim().removePrefix("#").lowercase() }

    var overview by remember { mutableStateOf<HashtagOverview?>(null) }
    var posts by remember { mutableStateOf<List<Post>>(emptyList()) }
    var shorts by remember { mutableStateOf<List<ShortItem>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }

    fun load() {
        scope.launch {
            loading = true
            runCatching {
                val ovDeferred = async { repo.fetchHashtagOverview(normalized) }
                val psDeferred = async { repo.fetchHashtagPosts(viewerId, normalized, 30) }
                val shDeferred = async { repo.fetchShortsFeed(limit = 30, hashtag = normalized) }
                overview = ovDeferred.await()
                posts = psDeferred.await()
                shorts = shDeferred.await()
                error = null
            }.onFailure {
                error = it.userMessage()
            }
            loading = false
        }
    }

    LaunchedEffect(normalized, viewerId) {
        load()
    }

    Column(modifier = Modifier.fillMaxSize()) {
        ScreenHeader(
            title = "#$normalized",
            onBack = onBack
        )

        ErrorBanner(error)

        if (loading && posts.isEmpty() && shorts.isEmpty()) {
            LoadingRow("Loading hashtag data…")
        } else {
            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                // Overview metrics card
                overview?.let { ov ->
                    item {
                        Card(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 16.dp, vertical = 4.dp),
                            colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant)
                        ) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(16.dp),
                                horizontalArrangement = Arrangement.SpaceAround
                            ) {
                                MetricColumn("Posts", formatCount(ov.postCount.toInt()))
                                MetricColumn("Shorts", formatCount(ov.shortCount.toInt()))
                                MetricColumn("7 Days", formatCount(ov.weeklyCount.toInt()))
                                MetricColumn("Rank", if (ov.rank != null) "#${ov.rank}" else "—")
                            }
                        }
                    }
                }

                // Shorts Section
                if (shorts.isNotEmpty()) {
                    item {
                        Column(modifier = Modifier.padding(horizontal = 16.dp)) {
                            Text(
                                "SHORTS",
                                style = MaterialTheme.typography.labelMedium,
                                fontWeight = FontWeight.Bold,
                                color = MaterialTheme.colorScheme.primary
                            )
                            Spacer(Modifier.height(8.dp))
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                shorts.take(4).forEach { short ->
                                    Card(
                                        modifier = Modifier
                                            .weight(1f)
                                            .aspectRatio(0.6f)
                                            .clickable { onOpenShort(short.id) },
                                        shape = RoundedCornerShape(12.dp)
                                    ) {
                                        Box(
                                            modifier = Modifier.fillMaxSize(),
                                            contentAlignment = Alignment.BottomStart
                                        ) {
                                            Surface(
                                                color = MaterialTheme.colorScheme.surfaceTint.copy(alpha = 0.2f),
                                                modifier = Modifier.fillMaxSize()
                                            ) {
                                                Box(contentAlignment = Alignment.Center) {
                                                    Text("▶", fontSize = 24.sp)
                                                }
                                            }
                                            Column(modifier = Modifier.padding(6.dp)) {
                                                Text(
                                                    short.authorDisplayName,
                                                    style = MaterialTheme.typography.labelSmall,
                                                    fontWeight = FontWeight.Bold,
                                                    color = MaterialTheme.colorScheme.onSurface
                                                )
                                                Text(
                                                    "👁 ${formatCount(short.viewsCount)}",
                                                    style = MaterialTheme.typography.labelSmall,
                                                    fontSize = 10.sp
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Posts Section
                item {
                    Text(
                        "POSTS",
                        style = MaterialTheme.typography.labelMedium,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp)
                    )
                }

                if (posts.isEmpty()) {
                    item {
                        EmptyState("No posts found for #$normalized.")
                    }
                } else {
                    items(posts, key = { it.id }) { post ->
                        PostCard(
                            post = post,
                            viewerId = viewerId,
                            actions = PostActions(
                                onOpen = onOpenPost,
                                onOpenProfile = onOpenProfile,
                                onLike = { p ->
                                    scope.launch {
                                        runCatching { repo.togglePostLike(p.id, viewerId, p.liked) }
                                            .onSuccess { load() }
                                    }
                                },
                                onBookmark = { p ->
                                    scope.launch {
                                        runCatching { repo.toggleBookmark(p.id, viewerId, p.bookmarked) }
                                            .onSuccess { load() }
                                    }
                                },
                                onHashtagClick = onHashtagClick
                            )
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun MetricColumn(label: String, value: String) {
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Text(label, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
    }
}
