package chatty.techvisiondz.com.feature.settings.presentation

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.ui.ScreenHeader
import kotlinx.coroutines.launch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ReportProblemScreen(currentUserId: String, onBack: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val repository = remember { ChattyRepository() }

    var category by remember { mutableStateOf("bug") }
    var subject by remember { mutableStateOf("") }
    var description by remember { mutableStateOf("") }
    var selectedUri by remember { mutableStateOf<Uri?>(null) }
    var busy by remember { mutableStateOf(false) }
    var notice by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }

    var categoryExpanded by remember { mutableStateOf(false) }
    val categories = listOf(
        "bug" to "Bug / Technical Issue",
        "account" to "Account Problem",
        "security" to "Security Concern",
        "abuse" to "Abuse or Inappropriate Content",
        "feature" to "Feature Request",
        "other" to "Other"
    )

    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) {
            val size = context.contentResolver.openInputStream(uri)?.use { it.available() } ?: 0
            if (size > 5 * 1024 * 1024) {
                error = "Screenshot file size must not exceed 5 MB."
                selectedUri = null
            } else {
                error = null
                selectedUri = uri
            }
        }
    }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "Report a Problem", onBack = onBack)
        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Text(
                "Send bug reports, security concerns, abuse reports or feedback directly to our support team (chatty@techvisiondz.com).",
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )

            if (notice != null) {
                Surface(
                    color = MaterialTheme.colorScheme.primaryContainer,
                    shape = MaterialTheme.shapes.medium,
                ) {
                    Text(
                        notice!!,
                        modifier = Modifier.padding(12.dp),
                        color = MaterialTheme.colorScheme.onPrimaryContainer,
                        style = MaterialTheme.typography.bodyMedium,
                    )
                }
            }

            if (error != null) {
                Surface(
                    color = MaterialTheme.colorScheme.errorContainer,
                    shape = MaterialTheme.shapes.medium,
                ) {
                    Text(
                        error!!,
                        modifier = Modifier.padding(12.dp),
                        color = MaterialTheme.colorScheme.onErrorContainer,
                        style = MaterialTheme.typography.bodyMedium,
                    )
                }
            }

            ExposedDropdownMenuBox(
                expanded = categoryExpanded,
                onExpandedChange = { categoryExpanded = !categoryExpanded },
            ) {
                OutlinedTextField(
                    value = categories.find { it.first == category }?.second ?: "Bug / Technical Issue",
                    onValueChange = {},
                    readOnly = true,
                    label = { Text("Report Category") },
                    trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(expanded = categoryExpanded) },
                    modifier = Modifier.fillMaxWidth().menuAnchor(),
                )
                ExposedDropdownMenu(
                    expanded = categoryExpanded,
                    onDismissRequest = { categoryExpanded = false },
                ) {
                    categories.forEach { (key, label) ->
                        DropdownMenuItem(
                            text = { Text(label) },
                            onClick = {
                                category = key
                                categoryExpanded = false
                            },
                        )
                    }
                }
            }

            OutlinedTextField(
                value = subject,
                onValueChange = { subject = it.take(200) },
                label = { Text("Subject *") },
                placeholder = { Text("Brief summary of the issue") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )

            OutlinedTextField(
                value = description,
                onValueChange = { description = it.take(5000) },
                label = { Text("Detailed Description *") },
                placeholder = { Text("Please explain what happened or what you experienced...") },
                minLines = 4,
                modifier = Modifier.fillMaxWidth(),
            )

            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Screenshot (optional, max 5 MB)", style = MaterialTheme.typography.labelMedium)
                OutlinedButton(onClick = { launcher.launch("image/*") }) {
                    Text(if (selectedUri == null) "Attach Screenshot" else "Change Screenshot")
                }
                if (selectedUri != null) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(selectedUri?.lastPathSegment ?: "Attached image", style = MaterialTheme.typography.bodySmall)
                        TextButton(onClick = { selectedUri = null }) {
                            Text("Remove", color = MaterialTheme.colorScheme.error)
                        }
                    }
                }
            }

            Button(
                onClick = {
                    if (subject.trim().length < 3) {
                        error = "Subject must be between 3 and 200 characters."
                        return@Button
                    }
                    if (description.trim().length < 10) {
                        error = "Description must be at least 10 characters."
                        return@Button
                    }
                    scope.launch {
                        busy = true
                        error = null
                        notice = null
                        try {
                            var screenshotUrl: String? = null
                            if (selectedUri != null) {
                                val bytes = context.contentResolver.openInputStream(selectedUri!!)?.use { it.readBytes() }
                                if (bytes != null) {
                                    screenshotUrl = repository.uploadReportScreenshot(currentUserId, bytes, "screenshot.png")
                                }
                            }
                            repository.submitUserReport(
                                category = category,
                                subject = subject,
                                description = description,
                                screenshotUrl = screenshotUrl,
                            )
                            notice = "Report submitted successfully! Delivered to support (chatty@techvisiondz.com)."
                            subject = ""
                            description = ""
                            selectedUri = null
                        } catch (e: Exception) {
                            error = e.localizedMessage ?: "Failed to submit report."
                        } finally {
                            busy = false
                        }
                    }
                },
                enabled = !busy && subject.isNotBlank() && description.length >= 10,
                modifier = Modifier.fillMaxWidth().height(50.dp),
            ) {
                if (busy) {
                    CircularProgressIndicator(modifier = Modifier.size(24.dp), color = MaterialTheme.colorScheme.onPrimary)
                } else {
                    Text("Submit Report")
                }
            }
        }
    }
}
