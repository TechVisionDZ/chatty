package chatty.techvisiondz.com.feature.messages.presentation

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.ConversationItem
import chatty.techvisiondz.com.core.model.Message
import chatty.techvisiondz.com.core.model.SearchUserRow
import chatty.techvisiondz.com.core.ui.EmptyState
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.LoadingRow
import chatty.techvisiondz.com.core.ui.MediaPreview
import chatty.techvisiondz.com.core.ui.ScreenHeader
import chatty.techvisiondz.com.core.ui.readPickedFile
import chatty.techvisiondz.com.core.util.formatRelative
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class ChatUiState(
    val conversation: ConversationItem? = null,
    val messages: List<Message> = emptyList(),
    val attachmentUrls: Map<String, String> = emptyMap(),
    val isLoading: Boolean = true,
    val isSending: Boolean = false,
    val message: String? = null,
    val editingMessageId: String? = null,
    val typingUsers: List<String> = emptyList(),
    val memberSearchQuery: String = "",
    val memberSearchResults: List<SearchUserRow> = emptyList(),
    val isSearchingMembers: Boolean = false,
)

class ChatViewModel(
    private val conversationId: String,
    private val viewerId: String,
    private val repo: ChattyRepository = ChattyRepository(),
) : ViewModel() {
    private val _uiState = MutableStateFlow(ChatUiState())
    val uiState: StateFlow<ChatUiState> = _uiState.asStateFlow()
    private var loadedOnce = false
    private var lastTypingAt = 0L

    init {
        refresh(showLoading = true)
    }

    fun refresh(showLoading: Boolean = false) {
        if (showLoading) _uiState.update { it.copy(isLoading = true) }
        viewModelScope.launch {
            runCatching {
                val conversation = repo.listConversations(viewerId).firstOrNull { it.id == conversationId }
                val messages = repo.getMessages(conversationId)
                val typing = runCatching { repo.getTypingUsers(conversationId) }.getOrDefault(emptyList())
                Triple(conversation, messages, typing)
            }.onSuccess { (conversation, messages, typing) ->
                val existing = _uiState.value.attachmentUrls.toMutableMap()
                val newPaths = messages.mapNotNull { it.attachmentPath }.filter { it !in existing }
                newPaths.forEach { path ->
                    val signed = runCatching { repo.resolveAttachmentUrl(path) }.getOrNull()
                    if (signed != null) existing[path] = signed
                }
                _uiState.update {
                    it.copy(
                        conversation = conversation,
                        messages = messages,
                        attachmentUrls = existing,
                        isLoading = false,
                        message = null,
                        typingUsers = typing.filter { it != viewerId },
                    )
                }
                runCatching { repo.markConversationDelivered(conversationId) }
                runCatching { repo.markConversationRead(conversationId) }
                if (!loadedOnce) {
                    loadedOnce = true
                    if (showLoading) runCatching { repo.touchActivity() }
                }
            }.onFailure { cause ->
                if (_uiState.value.messages.isEmpty()) {
                    _uiState.update { it.copy(isLoading = false, message = cause.userMessage()) }
                }
            }
        }
    }

    fun send(text: String, onSent: () -> Unit) {
        val trimmed = text.trim()
        if (trimmed.isEmpty() || _uiState.value.isSending) return
        val editing = _uiState.value.editingMessageId
        _uiState.update { it.copy(isSending = true) }
        viewModelScope.launch {
            runCatching {
                runCatching { repo.setTyping(conversationId, false) }
                if (editing != null) repo.editMessage(editing, trimmed) else repo.sendMessage(conversationId, viewerId, trimmed)
            }.onSuccess {
                _uiState.update { it.copy(isSending = false, editingMessageId = null) }
                onSent()
                refresh()
            }.onFailure { cause ->
                _uiState.update { it.copy(isSending = false, message = cause.userMessage()) }
            }
        }
    }

    fun startEditing(message: Message) {
        if (message.senderId == viewerId) _uiState.update { it.copy(editingMessageId = message.id) }
    }

    fun cancelEditing() = _uiState.update { it.copy(editingMessageId = null) }

    fun notifyTyping() {
        val now = System.currentTimeMillis()
        if (now - lastTypingAt < 3000) return
        lastTypingAt = now
        viewModelScope.launch { runCatching { repo.setTyping(conversationId, true) } }
    }

    fun sendShared(sharedType: String, sharedId: String, caption: String, onSent: () -> Unit) {
        _uiState.update { it.copy(isSending = true) }
        viewModelScope.launch {
            runCatching { repo.sendSharedMessage(conversationId, viewerId, sharedType, sharedId, caption) }
                .onSuccess {
                    _uiState.update { it.copy(isSending = false) }
                    onSent()
                    refresh()
                }
                .onFailure { cause -> _uiState.update { it.copy(isSending = false, message = cause.userMessage()) } }
        }
    }

    fun sendAttachment(name: String, mime: String, bytes: ByteArray, caption: String, onSent: () -> Unit) {
        if (_uiState.value.isSending) return
        _uiState.update { it.copy(isSending = true) }
        viewModelScope.launch {
            runCatching { repo.sendAttachmentMessage(conversationId, viewerId, name, mime, bytes, caption) }
                .onSuccess {
                    _uiState.update { it.copy(isSending = false) }
                    onSent()
                    refresh()
                }
                .onFailure { cause ->
                    _uiState.update { it.copy(isSending = false, message = "Attachment failed: ${cause.userMessage()}") }
                }
        }
    }

    fun deleteMessage(messageId: String) {
        viewModelScope.launch {
            runCatching { repo.deleteMessage(messageId) }
                .onSuccess { refresh() }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun toggleReaction(message: Message, emoji: String) {
        val mine = message.reactions.any { it.userId == viewerId && it.emoji == emoji }
        viewModelScope.launch {
            runCatching {
                if (mine) repo.removeMessageReaction(message.id, viewerId, emoji)
                else repo.addMessageReaction(message.id, viewerId, emoji)
            }.onSuccess { refresh() }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun toggleMute() {
        val conv = _uiState.value.conversation ?: return
        viewModelScope.launch {
            runCatching { repo.setConversationMuted(conversationId, viewerId, !conv.isMuted) }
                .onSuccess { refresh() }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun leaveConversation(onLeft: () -> Unit) {
        viewModelScope.launch {
            runCatching { repo.leaveConversation(conversationId) }
                .onSuccess { onLeft() }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun updateMemberSearchQuery(value: String) =
        _uiState.update { it.copy(memberSearchQuery = value) }

    fun searchUsersToAdd() {
        val query = _uiState.value.memberSearchQuery.trim()
        if (query.isEmpty()) {
            _uiState.update { it.copy(memberSearchResults = emptyList()) }
            return
        }
        _uiState.update { it.copy(isSearchingMembers = true) }
        viewModelScope.launch {
            runCatching { repo.searchUsers(query, 20) }
                .onSuccess { results ->
                    _uiState.update { it.copy(memberSearchResults = results, isSearchingMembers = false) }
                }
                .onFailure { cause ->
                    _uiState.update { it.copy(isSearchingMembers = false, message = cause.userMessage()) }
                }
        }
    }

    fun addMember(userId: String) {
        viewModelScope.launch {
            runCatching { repo.addConversationMembers(conversationId, listOf(userId)) }
                .onSuccess {
                    _uiState.update {
                        it.copy(
                            memberSearchQuery = "",
                            memberSearchResults = emptyList(),
                            message = "Member added to the group.",
                        )
                    }
                    refresh()
                }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun setMemberRole(userId: String, role: String) {
        viewModelScope.launch {
            runCatching { repo.setConversationMemberRole(conversationId, userId, role) }
                .onSuccess { refresh() }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }
}

@Composable
fun ChatRoute(
    conversationId: String,
    viewerId: String,
    onBack: () -> Unit,
    onOpenShared: (String, String) -> Unit = { _, _ -> },
    viewModel: ChatViewModel = viewModel(key = "chat-$conversationId-$viewerId") {
        ChatViewModel(conversationId, viewerId)
    },
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val attachmentPicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) {
            context.readPickedFile(uri)?.let { viewModel.sendAttachment(it.name, it.mime, it.bytes, "") {} }
        }
    }
    LaunchedEffect(conversationId) {
        while (true) {
            delay(4000)
            viewModel.refresh()
        }
    }
    ChatScreen(
        state = state,
        viewerId = viewerId,
        onBack = onBack,
        onRefresh = { viewModel.refresh() },
        onSend = viewModel::send,
        onTyping = viewModel::notifyTyping,
        onOpenShared = onOpenShared,
        onPickAttachment = { attachmentPicker.launch("*/*") },
        onEditMessage = viewModel::startEditing,
        onCancelEdit = viewModel::cancelEditing,
        onDeleteMessage = viewModel::deleteMessage,
        onReact = viewModel::toggleReaction,
        onToggleMute = viewModel::toggleMute,
        onLeave = { viewModel.leaveConversation(onBack) },
        onMemberSearchQueryChanged = viewModel::updateMemberSearchQuery,
        onSearchMembers = viewModel::searchUsersToAdd,
        onAddMember = viewModel::addMember,
        onSetMemberRole = viewModel::setMemberRole,
    )
}

@Composable
fun ChatScreen(
    state: ChatUiState,
    viewerId: String,
    onBack: () -> Unit,
    onRefresh: () -> Unit,
    onSend: (String, () -> Unit) -> Unit,
    onTyping: () -> Unit,
    onOpenShared: (String, String) -> Unit,
    onPickAttachment: () -> Unit,
    onEditMessage: (Message) -> Unit,
    onCancelEdit: () -> Unit,
    onDeleteMessage: (String) -> Unit,
    onReact: (Message, String) -> Unit,
    onToggleMute: () -> Unit,
    onLeave: () -> Unit,
    onMemberSearchQueryChanged: (String) -> Unit = {},
    onSearchMembers: () -> Unit = {},
    onAddMember: (String) -> Unit = {},
    onSetMemberRole: (String, String) -> Unit = { _, _ -> },
) {
    var input by remember { mutableStateOf("") }
    var showMembers by remember { mutableStateOf(false) }
    val listState = rememberLazyListState()
    val conversation = state.conversation
    val viewerIsOwner = conversation?.members?.any { it.id == viewerId && it.role == "owner" } == true
    LaunchedEffect(state.messages.size) {
        if (state.messages.isNotEmpty()) listState.animateScrollToItem(state.messages.size - 1)
    }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(
            title = conversation?.let { item ->
                if (item.kind == "group") "${item.title} (${item.members.size})" else item.title
            } ?: "Conversation",
            onBack = onBack,
            actions = {
                TextButton(onClick = onRefresh) { Text("Refresh") }
                if (conversation != null) {
                    TextButton(onClick = onToggleMute) { Text(if (conversation.isMuted) "Unmute" else "Mute") }
                    if (conversation.kind == "group") {
                        TextButton(onClick = { showMembers = true }) { Text("Members") }
                        TextButton(onClick = onLeave) { Text("Leave") }
                    }
                }
            },
        )
        ErrorBanner(state.message)
        if (state.isLoading && state.messages.isEmpty()) LoadingRow("Loading messages…")
        LazyColumn(
            modifier = Modifier.weight(1f).fillMaxWidth(),
            state = listState,
            contentPadding = androidx.compose.foundation.layout.PaddingValues(10.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (!state.isLoading && state.messages.isEmpty()) {
                item { EmptyState("No messages yet. Say hello.") }
            }
            items(state.messages, key = { it.id }) { message ->
                val mine = message.senderId == viewerId
                val deleted = message.deletedAt != null
                Column(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalAlignment = if (mine) Alignment.End else Alignment.Start,
                ) {
                    if (conversation?.kind == "group" && !mine) {
                        Text(message.senderName, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    Card(
                        colors = CardDefaults.cardColors(
                            containerColor = if (mine) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceVariant,
                        ),
                        shape = RoundedCornerShape(14.dp),
                    ) {
                        Column(Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            if (deleted) {
                                Text("Message deleted", style = MaterialTheme.typography.bodySmall)
                            } else {
                                if (message.messageType == "shared" && message.sharedType != null && message.sharedId != null) {
                                    Text(
                                        text = "View shared ${message.sharedType.replace('_', ' ')}",
                                        color = MaterialTheme.colorScheme.primary,
                                        fontWeight = FontWeight.SemiBold,
                                        modifier = Modifier.clickable { onOpenShared(message.sharedType, message.sharedId) },
                                    )
                                }
                                if (message.content.isNotBlank()) Text(message.content)
                                val path = message.attachmentPath
                                if (path != null) {
                                    val url = state.attachmentUrls[path]
                                    if (url != null && (message.messageType == "image" || message.messageType == "video")) {
                                        MediaPreview(url = url, mediaType = message.messageType)
                                    } else {
                                        Text(
                                            text = "Attachment: ${message.attachmentName ?: "file"}" +
                                                if (url == null) " (loading link…)" else "",
                                            style = MaterialTheme.typography.bodySmall,
                                            fontWeight = FontWeight.Medium,
                                        )
                                    }
                                }
                            }
                            if (message.reactions.isNotEmpty()) {
                                val grouped = message.reactions.groupBy { it.emoji }
                                Text(
                                    grouped.entries.joinToString("   ") { (emoji, list) -> "$emoji ${list.size}" },
                                    style = MaterialTheme.typography.bodySmall,
                                )
                            }
                            Text(
                                text = formatRelative(message.createdAt) + if (message.editedAt != null) " · edited" else "",
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                    if (!deleted) {
                        Row {
                            listOf("👍", "❤️", "😂").forEach { emoji ->
                                val chosen = message.reactions.any { it.userId == viewerId && it.emoji == emoji }
                                TextButton(onClick = { onReact(message, emoji) }) { Text(if (chosen) "●$emoji" else emoji) }
                            }
                            if (mine) {
                                TextButton(onClick = { onEditMessage(message) }) { Text("Edit") }
                                TextButton(onClick = { onDeleteMessage(message.id) }) { Text("Delete") }
                            }
                        }
                    }
                }
            }
        }
        if (state.typingUsers.isNotEmpty()) {
            Text(
                text = "${state.typingUsers.size} participant(s) typing…",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 14.dp),
            )
        }
        if (state.editingMessageId != null) {
            Row(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text("Editing message", style = MaterialTheme.typography.bodySmall, modifier = Modifier.weight(1f))
                TextButton(onClick = onCancelEdit) { Text("Cancel") }
            }
        }
        Row(
            modifier = Modifier.fillMaxWidth().padding(8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            OutlinedButton(onClick = onPickAttachment, enabled = !state.isSending) { Text("Attach") }
            OutlinedTextField(
                value = input,
                onValueChange = {
                    input = it.take(4000)
                    if (input.isNotBlank()) onTyping()
                },
                label = { Text("Write a message…") },
                modifier = Modifier.weight(1f),
                maxLines = 4,
            )
            Button(
                onClick = {
                    onSend(input) { input = "" }
                },
                enabled = input.isNotBlank() && !state.isSending,
            ) { Text(if (state.isSending) "…" else "Send") }
        }
    }

    if (showMembers && conversation != null && conversation.kind == "group") {
        AlertDialog(
            onDismissRequest = { showMembers = false },
            title = { Text("Group members") },
            confirmButton = {
                TextButton(onClick = { showMembers = false }) { Text("Close") }
            },
            text = {
                Column(
                    modifier = Modifier.verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    conversation.members.forEach { member ->
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            Column(Modifier.weight(1f)) {
                                Text(member.displayName, fontWeight = FontWeight.Medium, maxLines = 1)
                                Text(
                                    "@${member.username} · ${member.role}",
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 1,
                                )
                            }
                            if (viewerIsOwner && member.role != "owner" && member.id != viewerId) {
                                TextButton(
                                    onClick = {
                                        onSetMemberRole(
                                            member.id,
                                            if (member.role == "admin") "member" else "admin",
                                        )
                                    },
                                ) {
                                    Text(
                                        if (member.role == "admin") "Demote" else "Make admin",
                                        maxLines = 1,
                                        softWrap = false,
                                    )
                                }
                            }
                        }
                    }
                    if (viewerIsOwner) {
                        Text(
                            "Add people",
                            style = MaterialTheme.typography.titleSmall,
                            fontWeight = FontWeight.SemiBold,
                        )
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            OutlinedTextField(
                                value = state.memberSearchQuery,
                                onValueChange = onMemberSearchQueryChanged,
                                label = { Text("Search users") },
                                singleLine = true,
                                modifier = Modifier.weight(1f),
                            )
                            Button(
                                onClick = onSearchMembers,
                                enabled = !state.isSearchingMembers && state.memberSearchQuery.isNotBlank(),
                            ) { Text(if (state.isSearchingMembers) "…" else "Search") }
                        }
                        val existingIds = conversation.members.map { it.id }.toSet()
                        state.memberSearchResults
                            .filter { it.id !in existingIds }
                            .forEach { user ->
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                ) {
                                    Column(Modifier.weight(1f)) {
                                        Text(user.displayName, fontWeight = FontWeight.Medium, maxLines = 1)
                                        Text(
                                            "@${user.username}",
                                            style = MaterialTheme.typography.labelSmall,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                    }
                                    TextButton(onClick = { onAddMember(user.id) }) { Text("Add") }
                                }
                            }
                    }
                }
            },
        )
    }
}
