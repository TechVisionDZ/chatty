package chatty.techvisiondz.com.feature.pages.presentation

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.PageSummary
import chatty.techvisiondz.com.core.ui.ScreenHeader
import kotlinx.coroutines.launch

@Composable
fun PageDetailRoute(pageId: String, viewerId: String, onBack: (() -> Unit)? = null) {
    val repo = remember { ChattyRepository() }
    var page by remember { mutableStateOf<PageSummary?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()

    LaunchedEffect(pageId) { page = repo.fetchPageById(pageId) }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = page?.name ?: "Page", onBack = onBack)
        val p = page
        if (p != null) {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(p.name, style = MaterialTheme.typography.titleLarge)
                Text("@${p.username}")
                Text(if (p.isOwnerPage) "🟡 Platform Owner Page" else if (p.verified) "🔵 Verified Page" else "Unverified")
                p.description?.takeIf { it.isNotBlank() }?.let { Text(it) }
                if (p.ownerId == viewerId && !p.isOwnerPage && !p.verified) {
                    Button(onClick = {
                        scope.launch {
                            repo.submitVerificationRequest("page", pageId, reason = "Page qualifies")
                            message = "Page verification request submitted."
                        }
                    }) { Text("Request page verification") }
                }
                if (p.ownerId != viewerId) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Button(onClick = { scope.launch { repo.followPage(pageId); message = "Followed" } }) { Text("Follow") }
                        OutlinedButton(onClick = { scope.launch { repo.unfollowPage(pageId, viewerId); message = "Unfollowed" } }) { Text("Unfollow") }
                    }
                }
                message?.let { Text(it, color = MaterialTheme.colorScheme.primary) }
            }
        }
    }
}