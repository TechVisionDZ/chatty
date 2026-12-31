package chatty.techvisiondz.com.core.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.ConversationItem
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.launch

/** Picks one of the viewer's conversations and sends a shared-content message into it. */
@Composable
fun ShareToChatDialog(
    viewerId: String,
    sharedType: String,
    sharedId: String,
    onDismiss: () -> Unit,
    onShared: (conversationTitle: String) -> Unit = {},
) {
    val repo = remember { ChattyRepository() }
    val scope = rememberCoroutineScope()
    var conversations by remember { mutableStateOf<List<ConversationItem>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var sending by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(viewerId, sharedType, sharedId) {
        runCatching { repo.listConversations(viewerId) }
            .onSuccess { conversations = it; error = null }
            .onFailure { error = it.userMessage() }
        loading = false
    }

    AlertDialog(
        onDismissRequest = { if (!sending) onDismiss() },
        title = { Text("Share to chat") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                ErrorBanner(error)
                if (loading) {
                    LoadingRow("Loading conversations...")
                } else if (conversations.isEmpty()) {
                    Text("You have no conversations yet. Start a chat first.", style = MaterialTheme.typography.bodySmall)
                } else {
                    LazyColumn(Modifier.fillMaxWidth().heightIn(max = 340.dp)) {
                        items(conversations, key = { it.id }) { conversation ->
                            Card(
                                modifier = Modifier.fillMaxWidth().padding(vertical = 3.dp),
                                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant),
                            ) {
                                Row(
                                    modifier = Modifier.fillMaxWidth().padding(horizontal = 10.dp, vertical = 6.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Column(Modifier.weight(1f)) {
                                        Text(conversation.title, fontWeight = FontWeight.SemiBold, maxLines = 1)
                                        Text(
                                            if (conversation.kind == "group") "Group conversation" else "Direct message",
                                            style = MaterialTheme.typography.labelSmall,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                    }
                                    TextButton(
                                        enabled = !sending,
                                        onClick = {
                                            sending = true
                                            error = null
                                            scope.launch {
                                                runCatching {
                                                    repo.sendSharedMessage(conversation.id, viewerId, sharedType, sharedId)
                                                }.onSuccess {
                                                    onShared(conversation.title)
                                                    onDismiss()
                                                }.onFailure { error = it.userMessage() }
                                                sending = false
                                            }
                                        },
                                    ) { Text(if (sending) "Sending..." else "Send") }
                                }
                            }
                        }
                    }
                }
            }
        },
        confirmButton = {},
        dismissButton = { TextButton(onClick = onDismiss, enabled = !sending) { Text("Cancel") } },
    )
}
