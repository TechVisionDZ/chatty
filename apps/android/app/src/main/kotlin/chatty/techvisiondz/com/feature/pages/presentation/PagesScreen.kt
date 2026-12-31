package chatty.techvisiondz.com.feature.pages.presentation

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
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.PageSummary
import chatty.techvisiondz.com.core.ui.Avatar
import chatty.techvisiondz.com.core.ui.EmptyState
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.LabeledCheckbox
import chatty.techvisiondz.com.core.ui.ScreenHeader
import chatty.techvisiondz.com.core.ui.VerifiedBadge
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.launch

@Composable
fun PagesRoute(viewerId: String, onOpenPage: (String) -> Unit, onBack: (() -> Unit)? = null) {
    val repo = remember { ChattyRepository() }
    var pages by remember { mutableStateOf(emptyList<PageSummary>()) }
    var query by remember { mutableStateOf("") }
    var showCreate by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var loading by remember { mutableStateOf(true) }
    val scope = rememberCoroutineScope()

    fun load() {
        scope.launch {
            loading = true
            runCatching { repo.fetchPages(query.ifBlank { null }) }
                .onSuccess {
                    pages = it
                    error = null
                }
                .onFailure { error = it.userMessage() }
            loading = false
        }
    }

    LaunchedEffect(query) { load() }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "Pages", onBack = onBack)
        OutlinedTextField(
            value = query,
            onValueChange = { query = it },
            label = { Text("Search pages") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth().padding(12.dp),
        )
        Button(
            onClick = { showCreate = true },
            modifier = Modifier.padding(horizontal = 12.dp),
        ) { Text("Create page") }
        ErrorBanner(error)
        if (!loading && pages.isEmpty()) {
            EmptyState("No pages found. Create the first page.")
        }
        LazyColumn(
            Modifier.fillMaxSize().padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            items(pages, key = { it.id }) { page ->
                Row(
                    modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Avatar(name = page.name, url = page.avatarUrl, size = 44.dp)
                    Column(Modifier.weight(1f)) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            Text(
                                page.name,
                                fontWeight = FontWeight.SemiBold,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f, fill = false),
                            )
                            if (page.isOwnerPage || page.verified) {
                                VerifiedBadge(isOwner = page.isOwnerPage)
                            }
                        }
                        Text(
                            "@${page.username} · ${page.followersCount} followers" +
                                (page.category?.let { " · $it" } ?: ""),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    TextButton(onClick = { onOpenPage(page.id) }) { Text("Open") }
                }
            }
        }
    }

    if (showCreate) {
        var name by remember { mutableStateOf("") }
        var username by remember { mutableStateOf("") }
        var description by remember { mutableStateOf("") }
        var category by remember { mutableStateOf("") }
        var website by remember { mutableStateOf("") }
        var contact by remember { mutableStateOf("") }
        var isPrivate by remember { mutableStateOf(false) }
        var busy by remember { mutableStateOf(false) }
        AlertDialog(
            onDismissRequest = { showCreate = false },
            confirmButton = {
                Button(
                    enabled = !busy && name.isNotBlank() && username.trim().length >= 3,
                    onClick = {
                        busy = true
                        scope.launch {
                            runCatching {
                                repo.createPage(
                                    name = name.trim(),
                                    username = username.trim().lowercase(),
                                    description = description.ifBlank { null },
                                    category = category.ifBlank { null },
                                    website = website.ifBlank { null },
                                    contactInfo = contact.ifBlank { null },
                                    isPrivate = isPrivate,
                                )
                            }.onSuccess { id ->
                                showCreate = false
                                if (id != null) onOpenPage(id)
                                load()
                            }.onFailure { error = it.userMessage() }
                            busy = false
                        }
                    },
                ) { Text(if (busy) "Creating…" else "Create") }
            },
            dismissButton = { TextButton(onClick = { showCreate = false }) { Text("Cancel") } },
            title = { Text("Create page") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(value = name, onValueChange = { name = it.take(80) }, label = { Text("Page name") }, singleLine = true)
                    OutlinedTextField(value = username, onValueChange = { username = it.lowercase().filter { c -> c.isLetterOrDigit() || c == '_' || c == '.' }.take(40) }, label = { Text("Username") }, singleLine = true)
                    OutlinedTextField(value = category, onValueChange = { category = it.take(60) }, label = { Text("Category") }, singleLine = true)
                    OutlinedTextField(value = description, onValueChange = { description = it.take(1000) }, label = { Text("Description") })
                    OutlinedTextField(value = website, onValueChange = { website = it.take(200) }, label = { Text("Website") }, singleLine = true)
                    OutlinedTextField(value = contact, onValueChange = { contact = it.take(200) }, label = { Text("Contact info") }, singleLine = true)
                    LabeledCheckbox("Private page", isPrivate) { isPrivate = it }
                }
            },
        )
    }
}
