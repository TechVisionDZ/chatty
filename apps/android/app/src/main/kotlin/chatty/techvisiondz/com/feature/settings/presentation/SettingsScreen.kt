package chatty.techvisiondz.com.feature.settings.presentation

import androidx.compose.foundation.Image
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import chatty.techvisiondz.com.R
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

val NotificationCategoryLabels: List<Pair<String, String>> = listOf(
    "messages" to "Messages",
    "likes" to "Likes and reactions",
    "comments" to "Comments and replies",
    "follows" to "Followers",
    "communities" to "Pages and Groups activity",
    "mentions" to "Mentions",
    "reposts" to "Reposts and quotes",
    "system" to "System and moderation",
    "friends" to "Friends",
    "jobs" to "Jobs",
    "moderation" to "Moderation alerts",
)

data class SettingsUiState(
    val preferences: UserPreferences? = null,
    val notificationPrefs: Map<String, Boolean> = emptyMap(),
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
                val notificationPrefs = runCatching { repo.fetchNotificationPreferences(viewerId) }
                    .getOrDefault(emptyMap())
                val blocked = runCatching { repo.listBlockedUsers() }.getOrDefault(emptyList())
                val muted = runCatching { repo.listMutedUsers() }.getOrDefault(emptyList())
                val roles = runCatching { repo.fetchMyRoles(viewerId) }.getOrDefault(emptySet())
                SettingsBundle(prefs, notificationPrefs, blocked, muted, roles)
            }.onSuccess { bundle ->
                _uiState.update {
                    it.copy(
                        preferences = bundle.prefs,
                        notificationPrefs = bundle.notificationPrefs,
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
        val notificationPrefs: Map<String, Boolean>,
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

    fun setNotificationCategory(group: String, enabled: Boolean) {
        val previous = _uiState.value.notificationPrefs
        _uiState.update { it.copy(notificationPrefs = previous + (group to enabled)) }
        viewModelScope.launch {
            runCatching { repo.setNotificationPreference(viewerId, group, enabled) }
                .onFailure { cause ->
                    _uiState.update { it.copy(notificationPrefs = previous, message = cause.userMessage()) }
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
    onOpenPrivacy: () -> Unit = {},
    onOpenTerms: () -> Unit = {},
    onOpenPermissions: () -> Unit = {},
    onOpenAbout: () -> Unit = {},
    onOpenSaved: () -> Unit = {},
    onOpenContentPreferences: () -> Unit = {},
    viewModel: SettingsViewModel = viewModel(key = "settings-$viewerId") { SettingsViewModel(viewerId) },
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    SettingsScreen(
        state = state,
        onBack = onBack,
        onRefresh = viewModel::load,
        onSave = viewModel::savePreferences,
        onSetNotificationCategory = viewModel::setNotificationCategory,
        onUnblock = viewModel::unblock,
        onUnmute = viewModel::unmute,
        onExport = viewModel::exportData,
        onCloseExport = viewModel::closeExport,
        onDeactivate = viewModel::deactivate,
        onReactivate = viewModel::reactivate,
        onDelete = { viewModel.deleteAccount(onDeleted) },
        onOpenModeration = onOpenModeration,
        onOpenPrivacy = onOpenPrivacy,
        onOpenTerms = onOpenTerms,
        onOpenPermissions = onOpenPermissions,
        onOpenAbout = onOpenAbout,
        onOpenSaved = onOpenSaved,
        onOpenContentPreferences = onOpenContentPreferences,
        onDismissMessage = viewModel::clearMessage,
    )
}

@Composable
fun SettingsScreen(
    state: SettingsUiState,
    onBack: () -> Unit,
    onRefresh: () -> Unit,
    onSave: ((UserPreferences) -> UserPreferences) -> Unit,
    onSetNotificationCategory: (String, Boolean) -> Unit = { _, _ -> },
    onUnblock: (String) -> Unit,
    onUnmute: (String) -> Unit,
    onExport: () -> Unit,
    onCloseExport: () -> Unit,
    onDeactivate: () -> Unit,
    onReactivate: () -> Unit,
    onDelete: () -> Unit,
    onOpenModeration: () -> Unit,
    onOpenPrivacy: () -> Unit = {},
    onOpenTerms: () -> Unit = {},
    onOpenPermissions: () -> Unit = {},
    onOpenAbout: () -> Unit = {},
    onOpenSaved: () -> Unit = {},
    onOpenContentPreferences: () -> Unit = {},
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
            item {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Image(
                        painter = painterResource(R.drawable.chatty_android_logo),
                        contentDescription = "Chatty",
                        modifier = Modifier.size(48.dp),
                    )
                    Column(Modifier.weight(1f)) {
                        Text("Chatty", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                        Text(
                            "Settings",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }
            item {
                SettingsSection("Content Preferences / تفضيلات المحتوى") {
                    Text(
                        "Choose interests, tune recommendations, filter unwanted content, and review hidden accounts and topics. Shared between Web and Android.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Button(onClick = onOpenContentPreferences) { Text("Open Content Preferences") }
                }
            }
            if (prefs != null) {
                item {
                    SettingsSection("Appearance") {
                        Row(
                            modifier = Modifier.horizontalScroll(rememberScrollState()),
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            listOf("system" to "System", "light" to "Light", "dark" to "Dark").forEach { (value, label) ->
                                OutlinedButton(onClick = { onSave { it.copy(theme = value) } }) {
                                    Text(
                                        if (prefs.theme == value) "● $label" else label,
                                        maxLines = 1,
                                        softWrap = false,
                                    )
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
                        Text(
                            "Notification categories",
                            style = MaterialTheme.typography.labelLarge,
                            fontWeight = FontWeight.SemiBold,
                        )
                        NotificationCategoryLabels.forEach { (key, label) ->
                            LabeledCheckbox(
                                label,
                                state.notificationPrefs[key] ?: true,
                            ) { value -> onSetNotificationCategory(key, value) }
                        }
                    }
                }
                item {
                    SettingsSection("Privacy") {
                        LabeledCheckbox("Show activity status", prefs.showActivityStatus) { value ->
                            onSave { it.copy(showActivityStatus = value) }
                        }
                        AudienceSelector(
                            label = "Who can mention you",
                            value = prefs.allowMentions,
                            options = listOf("everyone" to "Everyone", "followers" to "Followers", "nobody" to "Nobody"),
                        ) { value ->
                            onSave { it.copy(allowMentions = value) }
                        }
                        AudienceSelector(
                            label = "Who can message you",
                            value = prefs.allowMessages,
                            options = listOf(
                                "everyone" to "Everyone",
                                "followers" to "Followers",
                                "friends" to "Friends",
                                "nobody" to "Nobody",
                            ),
                        ) { value ->
                            onSave { it.copy(allowMessages = value) }
                        }
                        OutlinedButton(onClick = onOpenPrivacy) { Text("Read the Privacy Policy") }
                        OutlinedButton(onClick = onOpenSaved) { Text("Saved posts") }
                    }
                }
            }
            item {
                SettingsSection("Terms") {
                    OutlinedButton(onClick = onOpenTerms) { Text("Read the Terms of Service") }
                }
            }
            item {
                SettingsSection("Permissions") {
                    Text(
                        "Manage notification, photo, camera and microphone permissions.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    OutlinedButton(onClick = onOpenPermissions) { Text("Open permissions") }
                }
            }
            item {
                SettingsSection("About") {
                    OutlinedButton(onClick = onOpenAbout) { Text("About Chatty") }
                }
            }
            item {
                SettingsSection("Data and account") {
                    Row(
                        modifier = Modifier.horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        OutlinedButton(onClick = onExport, enabled = !state.isBusy) { Text("Export my data", maxLines = 1, softWrap = false) }
                        OutlinedButton(onClick = onReactivate, enabled = !state.isBusy) { Text("Reactivate account", maxLines = 1, softWrap = false) }
                    }
                    Row(
                        modifier = Modifier.horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        OutlinedButton(onClick = { confirmDeactivate = true }, enabled = !state.isBusy) { Text("Deactivate account", maxLines = 1, softWrap = false) }
                        OutlinedButton(onClick = { confirmDelete = true }, enabled = !state.isBusy) { Text("Delete account", maxLines = 1, softWrap = false) }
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
                    Text(json.take(1500), style = MaterialTheme.typography.bodySmall, maxLines = 20, overflow = TextOverflow.Ellipsis)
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
private fun AudienceSelector(
    label: String,
    value: String,
    options: List<Pair<String, String>>,
    onChange: (String) -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(label, style = MaterialTheme.typography.bodySmall)
        Row(
            modifier = Modifier.horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            options.forEach { (key, text) ->
                OutlinedButton(onClick = { onChange(key) }) {
                    Text(
                        if (value == key) "● $text" else text,
                        style = MaterialTheme.typography.labelSmall,
                        maxLines = 1,
                        softWrap = false,
                    )
                }
            }
        }
    }
}
