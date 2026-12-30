package chatty.techvisiondz.com.feature.communities.presentation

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
import chatty.techvisiondz.com.core.model.Community
import chatty.techvisiondz.com.core.model.CommunityInvitation
import chatty.techvisiondz.com.core.ui.EmptyState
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

data class CommunitiesUiState(
    val query: String = "",
    val communities: List<Community> = emptyList(),
    val myCommunities: List<Community> = emptyList(),
    val invitations: List<CommunityInvitation> = emptyList(),
    val isLoading: Boolean = false,
    val message: String? = null,
)

class CommunitiesViewModel(
    private val viewerId: String,
    private val repo: ChattyRepository = ChattyRepository(),
) : ViewModel() {
    private val _uiState = MutableStateFlow(CommunitiesUiState(isLoading = true))
    val uiState: StateFlow<CommunitiesUiState> = _uiState.asStateFlow()

    init {
        refresh()
    }

    fun refresh() {
        _uiState.update { it.copy(isLoading = true) }
        viewModelScope.launch {
            runCatching {
                val list = repo.searchCommunities(_uiState.value.query)
                val mine = repo.fetchMyCommunities(viewerId)
                val invitations = repo.fetchMyInvitations(viewerId)
                Triple(list, mine, invitations)
            }.onSuccess { (list, mine, invitations) ->
                _uiState.update {
                    it.copy(
                        communities = list.map { c -> c.copy(isMember = mine.any { m -> m.id == c.id } || c.isMember) },
                        myCommunities = mine,
                        invitations = invitations,
                        isLoading = false,
                        message = null,
                    )
                }
            }.onFailure { cause ->
                _uiState.update { it.copy(isLoading = false, message = cause.userMessage()) }
            }
        }
    }

    fun updateQuery(value: String) = _uiState.update { it.copy(query = value) }

    fun search() {
        _uiState.update { it.copy(isLoading = true, message = null) }
        viewModelScope.launch {
            runCatching { repo.searchCommunities(_uiState.value.query) }
                .onSuccess { list ->
                    val mine = _uiState.value.myCommunities.map { it.id }.toSet()
                    _uiState.update { it.copy(communities = list.map { c -> c.copy(isMember = c.id in mine || c.isMember) }, isLoading = false) }
                }
                .onFailure { cause -> _uiState.update { it.copy(isLoading = false, message = cause.userMessage()) } }
        }
    }

    fun createCommunity(slug: String, name: String, description: String?, isPrivate: Boolean, onCreated: (String) -> Unit) {
        viewModelScope.launch {
            runCatching { repo.createCommunity(slug, name, description, isPrivate) }
                .onSuccess { id ->
                    refresh()
                    onCreated(id)
                }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun toggleMembership(community: Community) {
        viewModelScope.launch {
            runCatching {
                if (community.isMember) repo.leaveCommunity(community.id) else repo.joinCommunity(community.id)
            }.onSuccess { status ->
                refresh()
                if (!community.isMember && status == "pending") {
                    _uiState.update { it.copy(message = "Join request sent to ${community.name}.") }
                }
            }.onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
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
fun CommunitiesRoute(
    viewerId: String,
    onOpenCommunity: (String) -> Unit,
    viewModel: CommunitiesViewModel = viewModel(key = "communities-$viewerId") { CommunitiesViewModel(viewerId) },
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    CommunitiesScreen(
        state = state,
        viewerId = viewerId,
        onQueryChange = viewModel::updateQuery,
        onSearch = viewModel::search,
        onRefresh = viewModel::refresh,
        onCreate = viewModel::createCommunity,
        onOpenCommunity = onOpenCommunity,
        onToggleMembership = viewModel::toggleMembership,
        onRespondInvitation = viewModel::respondInvitation,
    )
}

@Composable
fun CommunitiesScreen(
    state: CommunitiesUiState,
    viewerId: String,
    onQueryChange: (String) -> Unit,
    onSearch: () -> Unit,
    onRefresh: () -> Unit,
    onCreate: (String, String, String?, Boolean, (String) -> Unit) -> Unit,
    onOpenCommunity: (String) -> Unit,
    onToggleMembership: (Community) -> Unit,
    onRespondInvitation: (CommunityInvitation, Boolean) -> Unit,
) {
    var showCreate by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "Communities", actions = {
            TextButton(onClick = { showCreate = true }) { Text("Create") }
            TextButton(onClick = onRefresh) { Text("Refresh") }
        })
        ErrorBanner(state.message)
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
                value = state.query,
                onValueChange = onQueryChange,
                label = { Text("Search public communities") },
                modifier = Modifier.weight(1f),
                singleLine = true,
            )
            Button(onClick = onSearch, modifier = Modifier.padding(start = 8.dp)) { Text("Search") }
        }
        if (state.isLoading) LoadingRow("Loading communities…")
        LazyColumn(Modifier.fillMaxSize()) {
            if (state.invitations.isNotEmpty()) {
                item {
                    Card(
                        modifier = Modifier.fillMaxWidth().padding(12.dp),
                        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant),
                    ) {
                        Column(Modifier.padding(10.dp)) {
                            Text("Invitations", fontWeight = FontWeight.SemiBold)
                            state.invitations.forEach { invitation ->
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Text("${invitation.inviterName} invited you to ${invitation.communityName}", modifier = Modifier.weight(1f), style = MaterialTheme.typography.bodySmall)
                                    TextButton(onClick = { onRespondInvitation(invitation, true) }) { Text("Accept") }
                                    TextButton(onClick = { onRespondInvitation(invitation, false) }) { Text("Decline") }
                                }
                            }
                        }
                    }
                }
            }
            if (state.myCommunities.isNotEmpty()) {
                item { Text("My communities", fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp)) }
                items(state.myCommunities, key = { "mine-${it.id}" }) { community ->
                    UserRow(
                        name = community.name,
                        username = community.slug,
                        avatarUrl = community.avatarUrl,
                        onClick = { onOpenCommunity(community.id) },
                    )
                }
            }
            item { Text("Discover", fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp)) }
            if (!state.isLoading && state.communities.isEmpty()) {
                item { EmptyState("No communities found. Create the first one.") }
            }
            items(state.communities, key = { "c-${it.id}" }) { community ->
                UserRow(
                    name = community.name,
                    username = "${community.slug} · ${community.membersCount} members" + if (community.isPrivate) " · private" else "",
                    avatarUrl = community.avatarUrl,
                    onClick = { onOpenCommunity(community.id) },
                    trailing = {
                        OutlinedButton(onClick = { onToggleMembership(community) }) {
                            Text(if (community.isMember) "Leave" else if (community.isPrivate) "Request" else "Join")
                        }
                    },
                )
            }
        }
    }

    if (showCreate) {
        var slug by remember { mutableStateOf("") }
        var name by remember { mutableStateOf("") }
        var description by remember { mutableStateOf("") }
        var isPrivate by remember { mutableStateOf(false) }
        AlertDialog(
            onDismissRequest = { showCreate = false },
            title = { Text("Create community") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(value = slug, onValueChange = { slug = it.lowercase().filter { c -> c.isLetterOrDigit() || c == '_' }.take(40) }, label = { Text("Slug (a-z, 0-9, _)") }, singleLine = true)
                    OutlinedTextField(value = name, onValueChange = { name = it.take(80) }, label = { Text("Name") }, singleLine = true)
                    OutlinedTextField(value = description, onValueChange = { description = it.take(1000) }, label = { Text("Description") })
                    LabeledCheckbox("Private community", isPrivate) { isPrivate = it }
                }
            },
            confirmButton = {
                Button(
                    onClick = {
                        onCreate(slug, name, description.takeIf { it.isNotBlank() }, isPrivate) { id ->
                            showCreate = false
                            onOpenCommunity(id)
                        }
                    },
                    enabled = slug.length >= 3 && name.length >= 2,
                ) { Text("Create") }
            },
            dismissButton = { TextButton(onClick = { showCreate = false }) { Text("Cancel") } },
        )
    }
}
