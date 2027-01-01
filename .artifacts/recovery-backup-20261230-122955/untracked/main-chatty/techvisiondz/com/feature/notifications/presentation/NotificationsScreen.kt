package chatty.techvisiondz.com.feature.notifications.presentation

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.NotificationItem
import chatty.techvisiondz.com.core.ui.Avatar
import chatty.techvisiondz.com.core.ui.EmptyState
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.LabeledCheckbox
import chatty.techvisiondz.com.core.ui.LoadingRow
import chatty.techvisiondz.com.core.ui.ScreenHeader
import chatty.techvisiondz.com.core.util.formatRelative
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class NotificationsUiState(
    val items: List<NotificationItem> = emptyList(),
    val preferences: Map<String, Boolean> = emptyMap(),
    val isLoading: Boolean = false,
    val message: String? = null,
)

class NotificationsViewModel(
    private val viewerId: String,
    private val repo: ChattyRepository = ChattyRepository(),
) : ViewModel() {
    private val _uiState = MutableStateFlow(NotificationsUiState(isLoading = true))
    val uiState: StateFlow<NotificationsUiState> = _uiState.asStateFlow()

    init {
        refresh()
    }

    fun refresh() {
        _uiState.update { it.copy(isLoading = true) }
        viewModelScope.launch {
            runCatching {
                repo.listNotifications(viewerId) to repo.fetchNotificationPreferences(viewerId)
            }.onSuccess { (items, preferences) ->
                _uiState.update { it.copy(items = items, preferences = preferences, isLoading = false, message = null) }
            }.onFailure { cause ->
                _uiState.update { it.copy(isLoading = false, message = cause.userMessage()) }
            }
        }
    }

    fun markRead(item: NotificationItem) {
        if (item.isRead) return
        viewModelScope.launch {
            runCatching { repo.markNotificationRead(item.id) }
                .onSuccess { _uiState.update { state -> state.copy(items = state.items.map { if (it.id == item.id) it.copy(isRead = true) else it }) } }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun markAllRead() {
        viewModelScope.launch {
            runCatching { repo.markAllNotificationsRead() }
                .onSuccess { refresh() }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun delete(item: NotificationItem) {
        viewModelScope.launch {
            runCatching { repo.deleteNotification(item.id) }
                .onSuccess { _uiState.update { state -> state.copy(items = state.items.filterNot { it.id == item.id }) } }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun setPreference(group: String, enabled: Boolean) {
        _uiState.update { state -> state.copy(preferences = state.preferences + (group to enabled)) }
        viewModelScope.launch {
            runCatching { repo.setNotificationPreference(viewerId, group, enabled) }
                .onFailure { cause ->
                    _uiState.update { state -> state.copy(preferences = state.preferences + (group to !enabled), message = cause.userMessage()) }
                }
        }
    }
}

private val groupLabels = listOf(
    "follows" to "Follows",
    "likes" to "Likes",
    "comments" to "Comments and replies",
    "mentions" to "Mentions",
    "reposts" to "Reposts and quotes",
    "messages" to "Messages",
    "communities" to "Communities",
    "system" to "System",
)

@Composable
fun NotificationsRoute(
    viewerId: String,
    onOpenPost: (String) -> Unit,
    viewModel: NotificationsViewModel = viewModel(key = "notifications-$viewerId") {
        NotificationsViewModel(viewerId)
    },
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    NotificationsScreen(
        state = state,
        onRefresh = viewModel::refresh,
        onMarkRead = viewModel::markRead,
        onMarkAllRead = viewModel::markAllRead,
        onDelete = viewModel::delete,
        onSetPreference = viewModel::setPreference,
        onOpenPost = onOpenPost,
    )
}

@Composable
fun NotificationsScreen(
    state: NotificationsUiState,
    onRefresh: () -> Unit,
    onMarkRead: (NotificationItem) -> Unit,
    onMarkAllRead: () -> Unit,
    onDelete: (NotificationItem) -> Unit,
    onSetPreference: (String, Boolean) -> Unit,
    onOpenPost: (String) -> Unit,
) {
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "Notifications", actions = {
            TextButton(onClick = onMarkAllRead) { Text("Mark all read") }
            TextButton(onClick = onRefresh) { Text("Refresh") }
        })
        ErrorBanner(state.message)
        if (state.isLoading && state.items.isEmpty()) LoadingRow("Loading notifications…")
        LazyColumn(Modifier.fillMaxSize()) {
            item {
                Card(
                    modifier = Modifier.fillMaxWidth().padding(12.dp),
                    colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant),
                ) {
                    Column(Modifier.padding(10.dp)) {
                        Text("Notification preferences", fontWeight = FontWeight.SemiBold)
                        groupLabels.forEach { (group, label) ->
                            LabeledCheckbox(label, state.preferences[group] ?: true) { enabled ->
                                onSetPreference(group, enabled)
                            }
                        }
                    }
                }
            }
            if (!state.isLoading && state.items.isEmpty()) {
                item { EmptyState("No notifications yet.") }
            }
            items(state.items, key = { it.id }) { item ->
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable {
                            onMarkRead(item)
                            if (item.entityType == "post" && !item.entityId.isNullOrBlank()) onOpenPost(item.entityId)
                        }
                        .padding(horizontal = 14.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Avatar(item.actorName ?: "Chatty", item.actorAvatar, size = 38.dp)
                    Column(Modifier.weight(1f)) {
                        Text(notificationText(item), fontWeight = if (item.isRead) FontWeight.Normal else FontWeight.SemiBold)
                        Text(
                            text = formatRelative(item.createdAt) + if (item.isRead) "" else " · new",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    TextButton(onClick = { onDelete(item) }) { Text("Delete") }
                }
            }
        }
    }
}

private fun notificationText(item: NotificationItem): String {
    val actor = item.actorName ?: "Someone"
    return when (item.type) {
        "follow" -> "$actor followed you"
        "follow_request" -> "$actor requested to follow you"
        "follow_accepted" -> "$actor accepted your follow request"
        "like" -> "$actor liked your post"
        "comment" -> "$actor commented on your post"
        "reply" -> "$actor replied to your comment"
        "mention" -> "$actor mentioned you"
        "repost" -> "$actor reposted your post"
        "quote" -> "$actor quoted your post"
        "message" -> "$actor sent you a message"
        "community_invitation" -> "$actor invited you to a community"
        "community_join_request" -> "$actor requested to join your community"
        "community_approved" -> "Your community request was approved"
        "community_role" -> "Your community role was updated"
        "moderation" -> "A moderation update is available"
        else -> "New notification"
    }
}
