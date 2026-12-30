package chatty.techvisiondz.com.feature.messages.presentation

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.CommunityInvitation
import chatty.techvisiondz.com.core.model.ConversationItem
import chatty.techvisiondz.com.core.model.SearchUserRow
import chatty.techvisiondz.com.core.ui.Avatar
import chatty.techvisiondz.com.core.ui.EmptyState
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.LoadingRow
import chatty.techvisiondz.com.core.ui.ScreenHeader
import chatty.techvisiondz.com.core.ui.UserRow
import chatty.techvisiondz.com.core.util.formatRelative
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class MessagesUiState(
    val conversations: List<ConversationItem> = emptyList(),
    val invitations: List<CommunityInvitation> = emptyList(),
    val searchQuery: String = "",
    val searchResults: List<SearchUserRow> = emptyList(),
    val isLoading: Boolean = false,
    val isSearching: Boolean = false,
    val message: String? = null,
)

class MessagesViewModel(
    private val viewerId: String,
    private val repo: ChattyRepository = ChattyRepository(),
) : ViewModel() {
    private val _uiState = MutableStateFlow(MessagesUiState(isLoading = true))
    val uiState: StateFlow<MessagesUiState> = _uiState.asStateFlow()

    init {
        refresh()
    }

    fun refresh() {
        _uiState.update { it.copy(isLoading = true) }
        viewModelScope.launch {
            runCatching {
                val conversations = repo.listConversations(viewerId)
                val invitations = runCatching { repo.fetchMyInvitations(viewerId) }.getOrDefault(emptyList())
                conversations to invitations
            }.onSuccess { (conversations, invitations) ->
                _uiState.update { it.copy(conversations = conversations, invitations = invitations, isLoading = false, message = null) }
            }.onFailure { cause ->
                _uiState.update { it.copy(isLoading = false, message = cause.userMessage()) }
            }
        }
    }

    fun updateSearchQuery(value: String) {
        _uiState.update { it.copy(searchQuery = value) }
    }

    fun searchUsers() {
        val query = _uiState.value.searchQuery.trim()
        if (query.isEmpty()) {
            _uiState.update { it.copy(searchResults = emptyList()) }
            return
        }
        _uiState.update { it.copy(isSearching = true, message = null) }
        viewModelScope.launch {
            runCatching { repo.searchUsers(query, 20) }
                .onSuccess { results -> _uiState.update { it.copy(searchResults = results, isSearching = false) } }
                .onFailure { cause -> _uiState.update { it.copy(isSearching = false, message = cause.userMessage()) } }
        }
    }

    fun startDirect(targetId: String, onOpen: (String, String) -> Unit) {
        viewModelScope.launch {
            runCatching { repo.getOrCreateDirectConversation(targetId) }
                .onSuccess { conversationId ->
                    val title = _uiState.value.searchResults.firstOrNull { it.id == targetId }?.displayName ?: "Direct message"
                    onOpen(conversationId, title)
                }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun createGroup(title: String, memberIds: List<String>, onOpen: (String, String) -> Unit) {
        viewModelScope.launch {
            runCatching { repo.createGroupConversation(title, memberIds) }
                .onSuccess { conversationId ->
                    _uiState.update { it.copy(message = null) }
                    onOpen(conversationId, title.trim())
                }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun respondInvitation(invitation: CommunityInvitation, accept: Boolean) {
        viewModelScope.launch {
            runCatching { repo.respondCommunityInvitation(invitation.id, accept) }
                .onSuccess { refresh() }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }
}

@Composable
fun MessagesRoute(
    viewerId: String,
    onOpenConversation: (String, String) -> Unit,
    viewModel: MessagesViewModel = viewModel(key = "messages-$viewerId") { MessagesViewModel(viewerId) },
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    MessagesScreen(
        state = state,
        viewerId = viewerId,
        onRefresh = viewModel::refresh,
        onQueryChange = viewModel::updateSearchQuery,
        onSearch = viewModel::searchUsers,
        onStartDirect = { id -> viewModel.startDirect(id, onOpenConversation) },
        onCreateGroup = { title, ids -> viewModel.createGroup(title, ids, onOpenConversation) },
        onRespondInvitation = viewModel::respondInvitation,
        onOpenConversation = onOpenConversation,
    )
}

@Composable
fun MessagesScreen(
    state: MessagesUiState,
    viewerId: String,
    onRefresh: () -> Unit,
    onQueryChange: (String) -> Unit,
    onSearch: () -> Unit,
    onStartDirect: (String) -> Unit,
    onCreateGroup: (String, List<String>) -> Unit,
    onRespondInvitation: (CommunityInvitation, Boolean) -> Unit,
    onOpenConversation: (String, String) -> Unit,
) {
    var showGroupDialog by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "Messages", actions = {
            TextButton(onClick = { showGroupDialog = true }) { Text("New group") }
            TextButton(onClick = onRefresh) { Text("Refresh") }
        })
        ErrorBanner(state.message)
        Card(Modifier.fillMaxWidth().padding(12.dp)) {
            Column(Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text("Find people", fontWeight = FontWeight.SemiBold)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    OutlinedTextField(
                        value = state.searchQuery,
                        onValueChange = onQueryChange,
                        label = { Text("Username or display name") },
                        modifier = Modifier.weight(1f),
                        singleLine = true,
                    )
                    Button(onClick = onSearch, modifier = Modifier.padding(start = 8.dp)) { Text("Search") }
                }
                if (state.isSearching) LoadingRow("Searching…")
                state.searchResults.forEach { user ->
                    UserRow(
                        name = user.displayName,
                        username = user.username,
                        avatarUrl = user.avatarUrl,
                        trailing = { TextButton(onClick = { onStartDirect(user.id) }) { Text("Message") } },
                    )
                }
            }
        }
        if (state.invitations.isNotEmpty()) {
            Card(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp),
                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant),
            ) {
                Column(Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text("Community invitations", fontWeight = FontWeight.SemiBold)
                    state.invitations.forEach { invitation ->
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(
                                "${invitation.inviterName} invited you to ${invitation.communityName}",
                                modifier = Modifier.weight(1f),
                                style = MaterialTheme.typography.bodySmall,
                            )
                            TextButton(onClick = { onRespondInvitation(invitation, true) }) { Text("Accept") }
                            TextButton(onClick = { onRespondInvitation(invitation, false) }) { Text("Decline") }
                        }
                    }
                }
            }
        }
        if (state.isLoading && state.conversations.isEmpty()) LoadingRow("Loading conversations…")
        LazyColumn(Modifier.fillMaxSize()) {
            if (!state.isLoading && state.conversations.isEmpty()) {
                item { EmptyState("No conversations yet. Search for a person to start a chat.") }
            }
            items(state.conversations, key = { it.id }) { conversation ->
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable { onOpenConversation(conversation.id, conversation.title) }
                        .padding(horizontal = 14.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Avatar(conversation.title, conversation.avatarUrl)
                    Column(Modifier.weight(1f)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(conversation.title, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                            if (conversation.isMuted) Text("muted", style = MaterialTheme.typography.labelSmall)
                        }
                        Text(
                            text = conversation.lastMessage,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                        )
                    }
                    Column(horizontalAlignment = Alignment.End) {
                        Text(formatRelative(conversation.lastMessageAt), style = MaterialTheme.typography.labelSmall)
                        if (conversation.unreadCount > 0) {
                            Text(
                                text = "${conversation.unreadCount} new",
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.primary,
                                fontWeight = FontWeight.Bold,
                            )
                        }
                    }
                }
            }
        }
    }

    if (showGroupDialog) {
        var title by remember { mutableStateOf("") }
        var query by remember { mutableStateOf("") }
        var results by remember { mutableStateOf<List<SearchUserRow>>(emptyList()) }
        var selected by remember { mutableStateOf(setOf<String>()) }
        val scope = androidx.compose.runtime.rememberCoroutineScope()
        val repo = remember { ChattyRepository() }
        AlertDialog(
            onDismissRequest = { showGroupDialog = false },
            title = { Text("New group conversation") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    OutlinedTextField(value = title, onValueChange = { title = it.take(100) }, label = { Text("Group title") }, singleLine = true)
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        OutlinedTextField(
                            value = query,
                            onValueChange = { query = it },
                            label = { Text("Search members") },
                            modifier = Modifier.weight(1f),
                            singleLine = true,
                        )
                        TextButton(onClick = {
                            scope.launch {
                                results = runCatching { repo.searchUsers(query, 15) }.getOrDefault(emptyList())
                            }
                        }) { Text("Find") }
                    }
                    results.forEach { user ->
                        Row(
                            modifier = Modifier.fillMaxWidth().clickable {
                                selected = if (user.id in selected) selected - user.id else selected + user.id
                            },
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Checkbox(checked = user.id in selected, onCheckedChange = { checked ->
                                selected = if (checked) selected + user.id else selected - user.id
                            })
                            Column {
                                Text(user.displayName, style = MaterialTheme.typography.bodyMedium)
                                Text("@${user.username}", style = MaterialTheme.typography.labelSmall)
                            }
                        }
                    }
                    Text("${selected.size} selected", style = MaterialTheme.typography.labelSmall)
                }
            },
            confirmButton = {
                Button(
                    onClick = {
                        onCreateGroup(title, selected.toList())
                        showGroupDialog = false
                    },
                    enabled = title.isNotBlank() && selected.isNotEmpty(),
                ) { Text("Create group") }
            },
            dismissButton = { TextButton(onClick = { showGroupDialog = false }) { Text("Cancel") } },
        )
    }
}
