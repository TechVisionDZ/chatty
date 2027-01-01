package chatty.techvisiondz.com.feature.settings.presentation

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
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.BlockedOrMutedUser
import chatty.techvisiondz.com.core.model.UserPreferences
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.LabeledCheckbox
import chatty.techvisiondz.com.core.ui.LoadingRow
import chatty.techvisiondz.com.core.ui.ScreenHeader
import chatty.techvisiondz.com.core.ui.UserRow
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class SettingsUiState(
    val preferences: UserPreferences? = null,
    val blocked: List<BlockedOrMutedUser> = emptyList(),
    val muted: List<BlockedOrMutedUser> = emptyList(),
    val roles: Set<String> = emptySet(),
    val exportJson: String? = null,
    val isLoading: Boolean = true,
    val isBusy: Boolean = false,
    val message: String? = null,
)

class SettingsViewModel(
    private val viewerId: String,
    private val repo: ChattyRepository = ChattyRepository(),
) : ViewModel() {
    private val _uiState = MutableStateFlow(SettingsUiState())
    val uiState: StateFlow<SettingsUiState> = _uiState.asStateFlow()

    init {
        load()
    }

    fun load() {
        _uiState.update { it.copy(isLoading = true) }
        viewModelScope.launch {
            runCatching {
                val prefs = repo.fetchPreferences(viewerId)
                val blocked = runCatching { repo.listBlockedUsers() }.getOrDefault(emptyList())
                val muted = runCatching { repo.listMutedUsers() }.getOrDefault(emptyList())
                val roles = runCatching { repo.fetchMyRoles(viewerId) }.getOrDefault(emptySet())
                SettingsBundle(prefs, blocked, muted, roles)
            }.onSuccess { bundle ->
                _uiState.update {
                    it.copy(
                        preferences = bundle.prefs,
                        blocked = bundle.blocked,
                        muted = bundle.muted,
                        roles = bundle.roles,
                        isLoading = false,
                        message = null,
                    )
                }
            }.onFailure { cause ->
                _uiState.update { it.copy(isLoading = false, message = cause.userMessage()) }
            }
        }
    }

    private data class SettingsBundle(
        val prefs: UserPreferences,
        val blocked: List<BlockedOrMutedUser>,
        val muted: List<BlockedOrMutedUser>,
        val roles: Set<String>,
    )

    fun savePreferences(transform: (UserPreferences) -> UserPreferences) {
        val current = _uiState.value.preferences ?: return
        val next = transform(current)
        _uiState.update { it.copy(preferences = next) }
        viewModelScope.launch {
            runCatching { repo.savePreferences(next) }
                .onFailure { cause ->
                    _uiState.update { it.copy(preferences = current, message = cause.userMessage()) }
                }
        }
    }

    fun unblock(userId: String) {
        viewModelScope.launch {
            runCatching { repo.unblockUser(userId) }
                .onSuccess { load() }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun unmute(userId: String) {
        viewModelScope.launch {
            runCatching { repo.unmuteUser(userId) }
                .onSuccess { load() }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun exportData() {
        _uiState.update { it.copy(isBusy = true) }
        viewModelScope.launch {
            runCatching { repo.exportMyData() }
                .onSuccess { json -> _uiState.update { it.copy(isBusy = false, exportJson = json) } }
                .onFailure { cause -> _uiState.update { it.copy(isBusy = false, message = cause.userMessage()) } }
        }
    }

    fun closeExport() = _uiState.update { it.copy(exportJson = null) }

    fun deactivate() {
        _uiState.update { it.copy(isBusy = true) }
        viewModelScope.launch {
            runCatching { repo.deactivateMyAccount() }
                .onSuccess { _uiState.update { it.copy(isBusy = false, message = "Account deactivated. Sign in again to reactivate.") } }
                .onFailure { cause -> _uiState.update { it.copy(isBusy = false, message = cause.userMessage()) } }
        }
    }

    fun reactivate() {
        _uiState.update { it.copy(isBusy = true) }
        viewModelScope.launch {
            runCatching { repo.reactivateMyAccount() }
                .onSuccess {
                    _uiState.update { it.copy(isBusy = false, message = "Account reactivated.") }
                    load()
                }
                .onFailure { cause -> _uiState.update { it.copy(isBusy = false, message = cause.userMessage()) } }
        }
    }

    fun deleteAccount(onDeleted: () -> Unit) {
        _uiState.update { it.copy(isBusy = true) }
        viewModelScope.launch {
            runCatching { repo.deleteMyAccount() }
                .onSuccess {
                    _uiState.update { it.copy(isBusy = false) }
                    onDeleted()
                }
                .onFailure { cause -> _uiState.update { it.copy(isBusy = false, message = cause.userMessage()) } }
        }
    }

    fun clearMessage() = _uiState.update { it.copy(message = null) }
}

@Composable
fun SettingsRoute(
    viewerId: String,
    onBack: () -> Unit,
    onDeleted: () -> Unit,
    onOpenModeration: () -> Unit,
    viewModel: SettingsViewModel = viewModel(key = "settings-$viewerId") { SettingsViewModel(viewerId) },
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    SettingsScreen(
        state = state,
        onBack = onBack,
        onRefresh = viewModel::load,
        onSave = viewModel::savePreferences,
        onUnblock = viewModel::unblock,
        onUnmute = viewModel::unmute,
        onExport = viewModel::exportData,
        onCloseExport = viewModel::closeExport,
        onDeactivate = viewModel::deactivate,
        onReactivate = viewModel::reactivate,
        onDelete = { viewModel.deleteAccount(onDeleted) },
        onOpenModeration = onOpenModeration,
        onDismissMessage = viewModel::clearMessage,
    )
}

@Composable
fun SettingsScreen(
    state: SettingsUiState,
    onBack: () -> Unit,
    onRefresh: () -> Unit,
    onSave: ((UserPreferences) -> UserPreferences) -> Unit,
    onUnblock: (String) -> Unit,
    onUnmute: (String) -> Unit,
    onExport: () -> Unit,
    onCloseExport: () -> Unit,
    onDeactivate: () -> Unit,
    onReactivate: () -> Unit,
    onDelete: () -> Unit,
    onOpenModeration: () -> Unit,
    onDismissMessage: () -> Unit,
) {
    var confirmDeactivate by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    val clipboard = LocalClipboardManager.current
    val prefs = state.preferences
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "Settings", onBack = onBack, actions = {
            TextButton(onClick = onRefresh) { Text("Refresh") }
        })
        ErrorBanner(state.message, onDismiss = onDismissMessage)
        if (state.isLoading && prefs == null) LoadingRow("Loading settings…")
        if (state.isBusy) LoadingRow("Saving…")
        LazyColumn(Modifier.fillMaxSize()) {
            if (prefs != null) {
                item {
                    SettingsSection("Appearance") {
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            listOf("system" to "System", "light" to "Light", "dark" to "Dark").forEach { (value, label) ->
                                OutlinedButton(onClick = { onSave { it.copy(theme = value) } }) {
                                    Text(if (prefs.theme == value) "● $label" else label)
                                }
                            }
                        }
                    }
                }
                item {
                    SettingsSection("Notifications") {
                        LabeledCheckbox("Email notifications", prefs.emailNotifications) { value ->
                            onSave { it.copy(emailNotifications = value) }
                        }
                        LabeledCheckbox("In-app notifications", prefs.inAppNotifications) { value ->
                            onSave { it.copy(inAppNotifications = value) }
                        }
                        LabeledCheckbox("Push notifications", prefs.pushNotifications) { value ->
                            onSave { it.copy(pushNotifications = value) }
                        }
                    }
                }
                item {
                    SettingsSection("Privacy") {
                        AudienceSelector("Who can mention you", prefs.allowMentions) { value ->
                            onSave { it.copy(allowMentions = value) }
                        }
                        AudienceSelector("Who can message you", prefs.allowMessages) { value ->
                            onSave { it.copy(allowMessages = value) }
                        }
                        LabeledCheckbox("Show activity status", prefs.showActivityStatus) { value ->
                            onSave { it.copy(showActivityStatus = value) }
                        }
                    }
                }
            }
            item {
                SettingsSection("Data and account") {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(onClick = onExport, enabled = !state.isBusy) { Text("Export my data") }
                        OutlinedButton(onClick = onReactivate, enabled = !state.isBusy) { Text("Reactivate account") }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(onClick = { confirmDeactivate = true }, enabled = !state.isBusy) { Text("Deactivate account") }
                        OutlinedButton(onClick = { confirmDelete = true }, enabled = !state.isBusy) { Text("Delete account") }
                    }
                }
            }
            item {
                SettingsSection("Blocked users") {
                    if (state.blocked.isEmpty()) {
                        Text("You have not blocked anyone.", style = MaterialTheme.typography.bodySmall)
                    }
                    state.blocked.forEach { user ->
                        UserRow(
                            name = user.displayName,
                            username = user.username,
                            avatarUrl = user.avatarUrl,
                            trailing = { TextButton(onClick = { onUnblock(user.id) }) { Text("Unblock") } },
                        )
                    }
                }
            }
            item {
                SettingsSection("Muted users") {
                    if (state.muted.isEmpty()) {
                        Text("You have not muted anyone.", style = MaterialTheme.typography.bodySmall)
                    }
                    state.muted.forEach { user ->
                        UserRow(
                            name = user.displayName,
                            username = user.username,
                            avatarUrl = user.avatarUrl,
                            trailing = { TextButton(onClick = { onUnmute(user.id) }) { Text("Unmute") } },
                        )
                    }
                }
            }
            if (state.roles.contains("moderator") || state.roles.contains("admin")) {
                item {
                    SettingsSection("Moderation") {
                        OutlinedButton(onClick = onOpenModeration) { Text("Open moderation queue") }
                    }
                }
            }
        }
    }

    if (confirmDeactivate) {
        AlertDialog(
            onDismissRequest = { confirmDeactivate = false },
            title = { Text("Deactivate account?") },
            text = { Text("Your profile and posts will be hidden until you reactivate by signing in and choosing Reactivate account.") },
            confirmButton = {
                Button(onClick = { confirmDeactivate = false; onDeactivate() }) { Text("Deactivate") }
            },
            dismissButton = { TextButton(onClick = { confirmDeactivate = false }) { Text("Cancel") } },
        )
    }
    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text("Delete account permanently?") },
            text = { Text("This deletes your profile, posts, messages and relationships. This cannot be undone.") },
            confirmButton = {
                Button(onClick = { confirmDelete = false; onDelete() }) { Text("Delete permanently") }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text("Cancel") } },
        )
    }
    state.exportJson?.let { json ->
        AlertDialog(
            onDismissRequest = onCloseExport,
            title = { Text("Your data export") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Copy the JSON export below.", style = MaterialTheme.typography.bodySmall)
                    Text(json.take(1500), style = MaterialTheme.typography.bodySmall, maxLines = 20)
                }
            },
            confirmButton = {
                Button(onClick = {
                    clipboard.setText(AnnotatedString(json))
                    onCloseExport()
                }) { Text("Copy JSON") }
            },
            dismissButton = { TextButton(onClick = onCloseExport) { Text("Close") } },
        )
    }
}

@Composable
private fun SettingsSection(title: String, content: @Composable () -> Unit) {
    Card(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
    ) {
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(title, fontWeight = FontWeight.SemiBold)
            content()
        }
    }
}

@Composable
private fun AudienceSelector(label: String, value: String, onChange: (String) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(label, style = MaterialTheme.typography.bodySmall)
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf("everyone" to "Everyone", "followers" to "Followers", "nobody" to "Nobody").forEach { (key, text) ->
                OutlinedButton(onClick = { onChange(key) }) {
                    Text(if (value == key) "● $text" else text, style = MaterialTheme.typography.labelSmall)
                }
            }
        }
    }
}
