package chatty.techvisiondz.com.feature.friends.presentation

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
import androidx.compose.material3.Button
import androidx.compose.material3.Card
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
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.FriendRequestRow
import chatty.techvisiondz.com.core.model.SearchUserRow
import chatty.techvisiondz.com.core.model.SocialUser
import chatty.techvisiondz.com.core.ui.EmptyState
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.InfoBanner
import chatty.techvisiondz.com.core.ui.LoadingRow
import chatty.techvisiondz.com.core.ui.ScreenHeader
import chatty.techvisiondz.com.core.ui.UserRow
import chatty.techvisiondz.com.core.util.formatRelative
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.launch

@Composable
fun FriendsRoute(
    viewerId: String,
    onOpenProfile: (String) -> Unit = {},
    onBack: (() -> Unit)? = null,
) {
    val repo = remember { ChattyRepository() }
    val scope = rememberCoroutineScope()
    var friends by remember { mutableStateOf<List<SocialUser>>(emptyList()) }
    var requests by remember { mutableStateOf<List<FriendRequestRow>>(emptyList()) }
    var hidden by remember { mutableStateOf<List<SocialUser>>(emptyList()) }
    var tab by remember { mutableStateOf("friends") }
    var loading by remember { mutableStateOf(true) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var notice by remember { mutableStateOf<String?>(null) }
    var query by remember { mutableStateOf("") }
    var searching by remember { mutableStateOf(false) }
    var results by remember { mutableStateOf<List<SearchUserRow>>(emptyList()) }

    fun load() {
        scope.launch {
            loading = true
            runCatching {
                val nextFriends = repo.listFriends()
                val nextRequests = repo.listFriendRequests()
                val nextHidden = repo.listHiddenUsers()
                Triple(nextFriends, nextRequests, nextHidden)
            }.onSuccess { (f, r, h) ->
                friends = f; requests = r; hidden = h
                error = null
            }.onFailure { error = it.userMessage() }
            loading = false
        }
    }

    fun act(block: suspend () -> Unit, success: String? = null) {
        if (busy) return
        busy = true
        error = null
        notice = null
        scope.launch {
            runCatching { block() }
                .onSuccess {
                    if (success != null) notice = success
                    load()
                }
                .onFailure { error = it.userMessage() }
            busy = false
        }
    }

    LaunchedEffect(viewerId) { load() }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "Friends", onBack = onBack, actions = {
            TextButton(onClick = { load() }) { Text("Refresh") }
        })
        ErrorBanner(error)
        InfoBanner(notice)

        Card(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp)) {
            Column(Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text("Find people", fontWeight = FontWeight.SemiBold)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    OutlinedTextField(
                        value = query,
                        onValueChange = { query = it.take(80) },
                        label = { Text("Username or display name") },
                        singleLine = true,
                        modifier = Modifier.weight(1f),
                    )
                    Button(
                        modifier = Modifier.padding(start = 8.dp),
                        enabled = query.isNotBlank() && !searching,
                        onClick = {
                            searching = true
                            error = null
                            scope.launch {
                                runCatching { repo.searchUsers(query.trim(), 15) }
                                    .onSuccess { rows -> results = rows.filter { it.id != viewerId } }
                                    .onFailure { error = it.userMessage() }
                                searching = false
                            }
                        },
                    ) { Text(if (searching) "..." else "Search") }
                }
                if (searching) LoadingRow("Searching...")
                results.forEach { user ->
                    UserRow(
                        name = user.displayName,
                        username = user.username,
                        avatarUrl = user.avatarUrl,
                        onClick = { onOpenProfile(user.id) },
                        trailing = {
                            TextButton(
                                enabled = !busy,
                                onClick = {
                                    act(
                                        block = {
                                            repo.sendFriendRequest(user.id)
                                            results = results.filterNot { it.id == user.id }
                                        },
                                        success = "Friend request sent to @${user.username}.",
                                    )
                                },
                            ) { Text("Add friend") }
                        },
                    )
                }
            }
        }

        Row(
            modifier = Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 12.dp, vertical = 4.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            OutlinedButton(onClick = { tab = "friends" }) {
                Text(if (tab == "friends") "Selected: Friends (${friends.size})" else "Friends (${friends.size})", style = MaterialTheme.typography.labelSmall)
            }
            OutlinedButton(onClick = { tab = "requests" }) {
                Text(if (tab == "requests") "Selected: Requests (${requests.size})" else "Requests (${requests.size})", style = MaterialTheme.typography.labelSmall)
            }
            OutlinedButton(onClick = { tab = "hidden" }) {
                Text(if (tab == "hidden") "Selected: Hidden (${hidden.size})" else "Hidden (${hidden.size})", style = MaterialTheme.typography.labelSmall)
            }
        }

        if (loading && friends.isEmpty() && requests.isEmpty() && hidden.isEmpty()) LoadingRow("Loading friends...")
        LazyColumn(Modifier.fillMaxSize()) {
            when (tab) {
                "requests" -> {
                    if (!loading && requests.isEmpty()) item { EmptyState("No pending friend requests.") }
                    items(requests, key = { "req-${it.id}" }) { request ->
                        UserRow(
                            name = request.displayName,
                            username = request.username,
                            avatarUrl = request.avatarUrl,
                            onClick = { onOpenProfile(request.requesterId) },
                            trailing = {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    TextButton(
                                        enabled = !busy,
                                        onClick = {
                                            act({ repo.respondFriendRequest(request.id, true) }, "Friend request accepted.")
                                        },
                                    ) { Text("Accept") }
                                    TextButton(
                                        enabled = !busy,
                                        onClick = {
                                            act({ repo.respondFriendRequest(request.id, false) }, "Friend request declined.")
                                        },
                                    ) { Text("Decline") }
                                }
                            },
                        )
                        Text(
                            "Requested ${formatRelative(request.createdAt)}",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(horizontal = 16.dp),
                        )
                    }
                }
                "hidden" -> {
                    if (!loading && hidden.isEmpty()) item { EmptyState("You have not hidden any accounts. Use Hide on a profile to hide someone.") }
                    items(hidden, key = { "hid-${it.id}" }) { user ->
                        UserRow(
                            name = user.displayName,
                            username = user.username,
                            avatarUrl = user.avatarUrl,
                            onClick = { onOpenProfile(user.id) },
                            trailing = {
                                TextButton(
                                    enabled = !busy,
                                    onClick = { act({ repo.unhideUser(user.id) }, "Account unhidden.") },
                                ) { Text("Unhide") }
                            },
                        )
                    }
                }
                else -> {
                    if (!loading && friends.isEmpty()) item { EmptyState("No friends yet. Search for people above or visit their profile.") }
                    items(friends, key = { "fr-${it.id}" }) { user ->
                        UserRow(
                            name = user.displayName,
                            username = user.username,
                            avatarUrl = user.avatarUrl,
                            onClick = { onOpenProfile(user.id) },
                            trailing = {
                                TextButton(
                                    enabled = !busy,
                                    onClick = { act({ repo.removeFriend(user.id) }, "Friend removed.") },
                                ) { Text("Remove") }
                            },
                        )
                    }
                }
            }
        }
    }
}
