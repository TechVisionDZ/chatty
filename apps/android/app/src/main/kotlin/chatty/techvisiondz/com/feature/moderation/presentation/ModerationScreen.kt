package chatty.techvisiondz.com.feature.moderation.presentation

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.ModerationReport
import chatty.techvisiondz.com.core.ui.EmptyState
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.LoadingRow
import chatty.techvisiondz.com.core.ui.ScreenHeader
import chatty.techvisiondz.com.core.util.formatRelative
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class ModerationUiState(
    val status: String = "open",
    val reports: List<ModerationReport> = emptyList(),
    val isLoading: Boolean = true,
    val message: String? = null,
)

class ModerationViewModel(
    private val repo: ChattyRepository = ChattyRepository(),
) : ViewModel() {
    private val _uiState = MutableStateFlow(ModerationUiState())
    val uiState: StateFlow<ModerationUiState> = _uiState.asStateFlow()

    init {
        load("open")
    }

    fun load(status: String) {
        _uiState.update { it.copy(status = status, isLoading = true) }
        viewModelScope.launch {
            runCatching { repo.listModerationReports(status, 100) }
                .onSuccess { reports -> _uiState.update { it.copy(reports = reports, isLoading = false, message = null) } }
                .onFailure { cause -> _uiState.update { it.copy(isLoading = false, message = cause.userMessage()) } }
        }
    }

    private fun act(block: suspend () -> Unit) {
        viewModelScope.launch {
            runCatching { block() }
                .onSuccess {
                    _uiState.update { it.copy(message = "Moderation action applied.") }
                    load(_uiState.value.status)
                }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun resolve(report: ModerationReport, resolution: String) = act {
        repo.resolveReport(report.id, resolution, null)
    }

    fun updateStatus(report: ModerationReport, status: String) = act {
        repo.updateReportStatus(report.id, status)
    }

    fun hideContent(report: ModerationReport, hidden: Boolean) = act {
        repo.setContentHidden(report.targetType, report.targetId, hidden, "Report: ${report.reason}")
    }

    fun suspendAuthor(report: ModerationReport, suspended: Boolean) = act {
        val authorId = report.targetAuthorId ?: throw IllegalStateException("This report has no target author.")
        repo.setUserSuspension(authorId, suspended, "Report: ${report.reason}")
    }

    fun revealAnonymousAuthor(report: ModerationReport) {
        viewModelScope.launch {
            runCatching { repo.revealAnonymousAuthor(report.targetId) }
                .onSuccess { author ->
                    _uiState.update {
                        it.copy(
                            message = if (author == null) "No anonymous author was revealed for this post."
                            else "Anonymous author: ${author.displayName} (@${author.username})",
                        )
                    }
                }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }
}

@Composable
fun ModerationRoute(
    onBack: () -> Unit,
    viewModel: ModerationViewModel = viewModel(key = "moderation") { ModerationViewModel() },
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    ModerationScreen(
        state = state,
        onBack = onBack,
        onLoad = viewModel::load,
        onResolve = viewModel::resolve,
        onUpdateStatus = viewModel::updateStatus,
        onHideContent = viewModel::hideContent,
        onSuspendAuthor = viewModel::suspendAuthor,
        onRevealAnonymousAuthor = viewModel::revealAnonymousAuthor,
    )
}

@Composable
fun ModerationScreen(
    state: ModerationUiState,
    onBack: () -> Unit,
    onLoad: (String) -> Unit,
    onResolve: (ModerationReport, String) -> Unit,
    onUpdateStatus: (ModerationReport, String) -> Unit = { _, _ -> },
    onHideContent: (ModerationReport, Boolean) -> Unit,
    onSuspendAuthor: (ModerationReport, Boolean) -> Unit,
    onRevealAnonymousAuthor: (ModerationReport) -> Unit = {},
) {
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "Moderation queue", onBack = onBack, actions = {
            TextButton(onClick = { onLoad(state.status) }) { Text("Refresh") }
        })
        ErrorBanner(state.message)
        Row(
            modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 12.dp, vertical = 4.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            listOf(
                "open" to "Open",
                "pending" to "Pending",
                "under_review" to "Under review",
                "resolved" to "Resolved",
                "dismissed" to "Dismissed",
                "rejected" to "Rejected",
            ).forEach { (key, label) ->
                OutlinedButton(onClick = { onLoad(key) }) {
                    Text(if (state.status == key) "● $label" else label, style = MaterialTheme.typography.labelSmall)
                }
            }
        }
        if (state.isLoading) LoadingRow("Loading reports…")
        LazyColumn(Modifier.fillMaxSize()) {
            if (!state.isLoading && state.reports.isEmpty()) {
                item { EmptyState("No reports in this queue.") }
            }
            items(state.reports, key = { it.id }) { report ->
                Card(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp),
                    colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
                ) {
                    Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(
                            "${report.targetType} · ${report.reason} · ${report.status}",
                            fontWeight = FontWeight.SemiBold,
                        )
                        Text("Reported ${formatRelative(report.createdAt)}", style = MaterialTheme.typography.labelSmall)
                        report.targetPreview?.takeIf { it.isNotBlank() }?.let {
                            Text(it, style = MaterialTheme.typography.bodySmall, maxLines = 4)
                        }
                        report.details?.takeIf { it.isNotBlank() }?.let {
                            Text("Details: $it", style = MaterialTheme.typography.bodySmall)
                        }
                        report.targetAuthorUsername?.let {
                            Text("Author: @$it", style = MaterialTheme.typography.labelSmall)
                        }
                        Row(
                            modifier = Modifier.horizontalScroll(rememberScrollState()),
                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            if (report.status in listOf("open", "pending")) {
                                TextButton(onClick = { onUpdateStatus(report, "under_review") }) { Text("Start review") }
                            }
                            if (report.status in listOf("open", "pending", "under_review")) {
                                TextButton(onClick = { onResolve(report, "dismissed") }) { Text("Dismiss") }
                                TextButton(onClick = { onResolve(report, "resolved_no_action") }) { Text("Resolve") }
                                TextButton(onClick = { onResolve(report, "content_removed") }) { Text("Remove") }
                                TextButton(onClick = { onUpdateStatus(report, "rejected") }) { Text("Reject") }
                            }
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                            TextButton(onClick = { onHideContent(report, true) }) { Text("Hide content") }
                            TextButton(onClick = { onHideContent(report, false) }) { Text("Unhide content") }
                            if (report.targetAuthorId != null) {
                                TextButton(onClick = { onSuspendAuthor(report, true) }) { Text("Suspend author") }
                                TextButton(onClick = { onSuspendAuthor(report, false) }) { Text("Unsuspend") }
                            }
                            if (report.targetType == "post") {
                                TextButton(onClick = { onRevealAnonymousAuthor(report) }) { Text("Reveal author") }
                            }
                        }
                    }
                }
            }
        }
    }
}
