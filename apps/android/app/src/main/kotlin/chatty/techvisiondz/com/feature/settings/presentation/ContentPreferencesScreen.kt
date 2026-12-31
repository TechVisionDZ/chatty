package chatty.techvisiondz.com.feature.settings.presentation

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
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
import chatty.techvisiondz.com.core.model.ContentFeedbackRecord
import chatty.techvisiondz.com.core.model.ContentPreferences
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.InfoBanner
import chatty.techvisiondz.com.core.ui.LabeledCheckbox
import chatty.techvisiondz.com.core.ui.LoadingRow
import chatty.techvisiondz.com.core.ui.ScreenHeader
import chatty.techvisiondz.com.core.util.ContentPreferencesCatalog
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

data class ContentPreferencesUiState(
    val preferences: ContentPreferences? = null,
    val feedback: List<ContentFeedbackRecord> = emptyList(),
    val isLoading: Boolean = true,
    val isBusy: Boolean = false,
    val message: String? = null,
)

class ContentPreferencesViewModel(
    private val viewerId: String,
    private val repo: ChattyRepository = ChattyRepository(),
) : ViewModel() {
    private val _uiState = MutableStateFlow(ContentPreferencesUiState())
    val uiState: StateFlow<ContentPreferencesUiState> = _uiState.asStateFlow()

    init { load() }

    fun load() {
        _uiState.update { it.copy(isLoading = true) }
        viewModelScope.launch {
            runCatching {
                val prefs = repo.fetchContentPreferences(viewerId)
                val feedback = runCatching { repo.fetchHiddenContent(100) }.getOrDefault(emptyList())
                prefs to feedback
            }.onSuccess { (prefs, feedback) ->
                _uiState.update {
                    it.copy(
                        preferences = prefs,
                        feedback = feedback,
                        isLoading = false,
                        message = null,
                    )
                }
            }.onFailure { cause ->
                _uiState.update { it.copy(isLoading = false, message = cause.userMessage()) }
            }
        }
    }

    private fun save(payload: kotlinx.serialization.json.JsonObject, success: String = "Preferences saved.") {
        _uiState.update { it.copy(isBusy = true, message = null) }
        viewModelScope.launch {
            runCatching { repo.saveContentPreferences(viewerId, payload) }
                .onSuccess { saved ->
                    _uiState.update {
                        it.copy(preferences = saved, isBusy = false, message = success)
                    }
                }
                .onFailure { cause ->
                    _uiState.update { it.copy(isBusy = false, message = cause.userMessage()) }
                }
        }
    }

    fun toggleInterest(key: String) {
        val prefs = _uiState.value.preferences ?: return
        val next = if (key in prefs.interests) prefs.interests - key else prefs.interests + key
        save(buildJsonObject { put("interests", JsonArray(next.map { JsonPrimitive(it) })) })
    }

    fun addCustomInterest(raw: String) {
        val prefs = _uiState.value.preferences ?: return
        val (value, error) = ContentPreferencesCatalog.validateCustomInterest(raw)
        if (error != null) {
            _uiState.update { it.copy(message = error) }
            return
        }
        if (prefs.customInterests.any { it.equals(value, ignoreCase = true) }) {
            _uiState.update { it.copy(message = "That interest is already in your list.") }
            return
        }
        if (prefs.customInterests.size >= ContentPreferencesCatalog.MAX_CUSTOM_INTERESTS) {
            _uiState.update { it.copy(message = "You can add up to ${ContentPreferencesCatalog.MAX_CUSTOM_INTERESTS} custom interests.") }
            return
        }
        val next = prefs.customInterests + value
        save(
            buildJsonObject { put("custom_interests", JsonArray(next.map { JsonPrimitive(it) })) },
            "Custom interest added.",
        )
    }

    fun removeCustomInterest(value: String) {
        val prefs = _uiState.value.preferences ?: return
        val next = prefs.customInterests.filterNot { it == value }
        save(buildJsonObject { put("custom_interests", JsonArray(next.map { JsonPrimitive(it) })) })
    }

    fun setToggle(field: String, value: Boolean) {
        save(buildJsonObject { put(field, value) })
    }

    fun setFilterStrength(value: String) {
        save(buildJsonObject { put("filter_strength", value) })
    }

    fun toggleHiddenCategory(key: String) {
        val prefs = _uiState.value.preferences ?: return
        val next = if (key in prefs.hiddenCategories) prefs.hiddenCategories - key else prefs.hiddenCategories + key
        save(buildJsonObject { put("hidden_categories", JsonArray(next.map { JsonPrimitive(it) })) })
    }

    fun restore(item: ContentFeedbackRecord) {
        _uiState.update { it.copy(isBusy = true, message = null) }
        viewModelScope.launch {
            runCatching { repo.deleteContentFeedback(item.id) }
                .onSuccess {
                    _uiState.update { state ->
                        state.copy(
                            feedback = state.feedback.filterNot { it.id == item.id },
                            isBusy = false,
                            message = "Choice undone. You may see this content again.",
                        )
                    }
                }
                .onFailure { cause ->
                    _uiState.update { it.copy(isBusy = false, message = cause.userMessage()) }
                }
        }
    }

    fun clearMessage() = _uiState.update { it.copy(message = null) }
}

@Composable
fun ContentPreferencesRoute(
    viewerId: String,
    onBack: () -> Unit,
    viewModel: ContentPreferencesViewModel = viewModel(key = "content-prefs-$viewerId") {
        ContentPreferencesViewModel(viewerId)
    },
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    ContentPreferencesScreen(
        state = state,
        onBack = onBack,
        onRefresh = viewModel::load,
        onToggleInterest = viewModel::toggleInterest,
        onAddCustomInterest = viewModel::addCustomInterest,
        onRemoveCustomInterest = viewModel::removeCustomInterest,
        onSetToggle = viewModel::setToggle,
        onSetFilterStrength = viewModel::setFilterStrength,
        onToggleHiddenCategory = viewModel::toggleHiddenCategory,
        onRestore = viewModel::restore,
        onDismissMessage = viewModel::clearMessage,
    )
}

@Composable
fun ContentPreferencesScreen(
    state: ContentPreferencesUiState,
    onBack: () -> Unit,
    onRefresh: () -> Unit,
    onToggleInterest: (String) -> Unit,
    onAddCustomInterest: (String) -> Unit,
    onRemoveCustomInterest: (String) -> Unit,
    onSetToggle: (String, Boolean) -> Unit,
    onSetFilterStrength: (String) -> Unit,
    onToggleHiddenCategory: (String) -> Unit,
    onRestore: (ContentFeedbackRecord) -> Unit,
    onDismissMessage: () -> Unit,
) {
    var customInterest by remember { mutableStateOf("") }
    val prefs = state.preferences
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(
            title = "Content Preferences / تفضيلات المحتوى",
            onBack = onBack,
            actions = { TextButton(onClick = onRefresh) { Text("Refresh") } },
        )
        ErrorBanner(state.message, onDismiss = onDismissMessage)
        if (state.isLoading && prefs == null) LoadingRow("Loading content preferences…")
        if (state.isBusy) LoadingRow("Saving…")
        if (prefs != null) {
            LazyColumn(Modifier.fillMaxSize()) {
                item {
                    InfoBanner(
                        "Control what you see in your feed. Preferences are shared between Web and " +
                            "Android. Safety rules and moderation always apply and cannot be turned off.",
                    )
                }
                item {
                    PreferencesCard("Interests") {
                        Text(
                            "Choose topics you want to see more of.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Row(
                            modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            ContentPreferencesCatalog.interestOptions.forEach { option ->
                                val active = option.key in prefs.interests
                                OutlinedButton(onClick = { onToggleInterest(option.key) }) {
                                    Text(
                                        (if (active) "✓ " else "") + option.label,
                                        maxLines = 1,
                                        softWrap = false,
                                        style = MaterialTheme.typography.labelSmall,
                                    )
                                }
                            }
                        }
                        Text(
                            "Custom interests",
                            style = MaterialTheme.typography.labelLarge,
                            fontWeight = FontWeight.SemiBold,
                        )
                        if (prefs.customInterests.isEmpty()) {
                            Text("No custom interests yet.", style = MaterialTheme.typography.bodySmall)
                        } else {
                            Row(
                                modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                prefs.customInterests.forEach { item ->
                                    OutlinedButton(onClick = { onRemoveCustomInterest(item) }) {
                                        Text("$item  ×", maxLines = 1, softWrap = false)
                                    }
                                }
                            }
                        }
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            OutlinedTextField(
                                value = customInterest,
                                onValueChange = { customInterest = it.take(40) },
                                label = { Text("Add a custom interest") },
                                singleLine = true,
                                modifier = Modifier.weight(1f),
                            )
                            OutlinedButton(onClick = {
                                onAddCustomInterest(customInterest)
                                customInterest = ""
                            }) { Text("Add") }
                        }
                    }
                }
                item {
                    PreferencesCard("Recommendation Settings") {
                        Text(
                            "Tell Chatty what you want to see more of.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        LabeledCheckbox("Prioritize educational content", prefs.preferEducational) {
                            onSetToggle("prefer_educational", it)
                        }
                        LabeledCheckbox("Prioritize useful and informative posts", prefs.preferInformative) {
                            onSetToggle("prefer_informative", it)
                        }
                        LabeledCheckbox("Show more technology and science content", prefs.preferTechScience) {
                            onSetToggle("prefer_tech_science", it)
                        }
                        LabeledCheckbox("Show more posts from followed Pages and Groups", prefs.preferFollowedSources) {
                            onSetToggle("prefer_followed_sources", it)
                        }
                        LabeledCheckbox("Discover new creators", prefs.discoverNewCreators) {
                            onSetToggle("discover_new_creators", it)
                        }
                        LabeledCheckbox("Show more diverse topics", prefs.preferDiversity) {
                            onSetToggle("prefer_diversity", it)
                        }
                        LabeledCheckbox("Show recommendation explanations", prefs.showExplanations) {
                            onSetToggle("show_explanations", it)
                        }
                    }
                }
                item {
                    PreferencesCard("Content Filtering") {
                        Text(
                            "Reduce content you personally do not want to see. This never deletes content " +
                                "for other people and never overrides platform safety moderation.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Text("Filtering strength", style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.SemiBold)
                        Row(
                            modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            ContentPreferencesCatalog.filterStrengthOptions.forEach { option ->
                                val active = prefs.filterStrength == option.key
                                OutlinedButton(onClick = { onSetFilterStrength(option.key) }) {
                                    Text(
                                        (if (active) "● " else "") + option.label,
                                        maxLines = 1,
                                        softWrap = false,
                                    )
                                }
                            }
                        }
                        Text(
                            ContentPreferencesCatalog.filterStrengthOptions
                                .firstOrNull { it.key == prefs.filterStrength }?.description.orEmpty(),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Text("Hide unwanted content", style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.SemiBold)
                        ContentPreferencesCatalog.hiddenCategoryOptions.forEach { option ->
                            LabeledCheckbox(option.label, option.key in prefs.hiddenCategories) {
                                onToggleHiddenCategory(option.key)
                            }
                        }
                    }
                }
                item {
                    val hiddenAccounts = state.feedback.filter { it.feedback == "hide_author" }
                    val hiddenTopics = state.feedback.filter { it.feedback == "hide_topic" }
                    PreferencesCard("Hidden Accounts and Topics") {
                        Text(
                            "Review accounts and topics you hid from recommendations. Undo any choice at any time.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Text("Hidden accounts (${hiddenAccounts.size})", fontWeight = FontWeight.SemiBold)
                        if (hiddenAccounts.isEmpty()) {
                            Text("No hidden accounts.", style = MaterialTheme.typography.bodySmall)
                        }
                        hiddenAccounts.forEach { item ->
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.SpaceBetween,
                            ) {
                                Text(
                                    "${item.authorDisplayName ?: "Account"} @${item.authorUsername.orEmpty()}",
                                    style = MaterialTheme.typography.bodySmall,
                                    modifier = Modifier.weight(1f),
                                )
                                TextButton(onClick = { onRestore(item) }) { Text("Undo") }
                            }
                        }
                        Text("Hidden topics (${hiddenTopics.size})", fontWeight = FontWeight.SemiBold)
                        if (hiddenTopics.isEmpty()) {
                            Text("No hidden topics.", style = MaterialTheme.typography.bodySmall)
                        } else {
                            Row(
                                modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                hiddenTopics.forEach { item ->
                                    OutlinedButton(onClick = { onRestore(item) }) {
                                        Text("#${item.topic}  Undo", maxLines = 1, softWrap = false)
                                    }
                                }
                            }
                        }
                    }
                }
                item {
                    val history = state.feedback.filter {
                        it.feedback == "not_interested" || it.feedback == "show_less" || it.feedback == "hide_post"
                    }
                    PreferencesCard("Recommendation Feedback") {
                        Text(
                            "Your recent feedback choices. Undo a choice to let similar posts return.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        if (history.isEmpty()) {
                            Text(
                                "No recommendation feedback yet. Use the feedback actions on any post in your feed.",
                                style = MaterialTheme.typography.bodySmall,
                            )
                        }
                        history.forEach { item ->
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.SpaceBetween,
                            ) {
                                Column(Modifier.weight(1f)) {
                                    Text(
                                        ContentPreferencesCatalog.feedbackLabels[item.feedback] ?: item.feedback,
                                        style = MaterialTheme.typography.labelMedium,
                                    )
                                    item.postPreview?.takeIf { it.isNotBlank() }?.let { preview ->
                                        Text(
                                            preview,
                                            style = MaterialTheme.typography.bodySmall,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            maxLines = 2,
                                        )
                                    }
                                }
                                TextButton(onClick = { onRestore(item) }) { Text("Undo") }
                            }
                        }
                        Button(onClick = onBack) { Text("Back to Settings") }
                    }
                }
            }
        }
    }
}

@Composable
private fun PreferencesCard(title: String, content: @Composable () -> Unit) {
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
