package chatty.techvisiondz.com.feature.pages.presentation

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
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
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.PageSummary
import chatty.techvisiondz.com.core.ui.EmptyState
import chatty.techvisiondz.com.core.ui.ScreenHeader
import kotlinx.coroutines.launch

@Composable
fun PagesRoute(viewerId: String, onOpenPage: (String) -> Unit, onBack: (() -> Unit)? = null) {
    val repo = remember { ChattyRepository() }
    var pages by remember { mutableStateOf(emptyList<PageSummary>()) }
    var query by remember { mutableStateOf("") }
    var showCreate by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    fun load() {
        scope.launch {
            pages = repo.fetchPages(query.ifBlank { null })
        }
    }

    LaunchedEffect(query) { load() }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "Pages", onBack = onBack)
        OutlinedTextField(
            value = query,
            onValueChange = { query = it },
            label = { Text("Search pages") },
            modifier = Modifier.fillMaxWidth().padding(12.dp),
        )
        Button(onClick = { showCreate = true }, modifier = Modifier.padding(horizontal = 12.dp)) { Text("Create page") }
        if (pages.isEmpty()) {
            EmptyState("No pages found.")
        } else {
            LazyColumn(Modifier.fillMaxSize().padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                items(pages, key = { it.id }) { page ->
                    OutlinedButton(onClick = { onOpenPage(page.id) }, modifier = Modifier.fillMaxWidth()) {
                        Text("${page.name} ${if (page.isOwnerPage) "🟡" else if (page.verified) "🔵" else ""}")
                    }
                }
            }
        }
    }

    if (showCreate) {
        var name by remember { mutableStateOf("") }
        var username by remember { mutableStateOf("") }
        var description by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { showCreate = false },
            confirmButton = {
                Button(onClick = {
                    scope.launch {
                        val id = repo.createPage(name, username, description.ifBlank { null }, null)
                        if (id != null) onOpenPage(id)
                        showCreate = false
                        load()
                    }
                }) { Text("Create") }
            },
            dismissButton = { TextButton(onClick = { showCreate = false }) { Text("Cancel") } },
            title = { Text("Create page") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(value = name, onValueChange = { name = it }, label = { Text("Name") })
                    OutlinedTextField(value = username, onValueChange = { username = it }, label = { Text("Username") })
                    OutlinedTextField(value = description, onValueChange = { description = it }, label = { Text("Description") })
                }
            },
        )
    }
}