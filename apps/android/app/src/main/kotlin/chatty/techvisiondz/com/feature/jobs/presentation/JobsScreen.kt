package chatty.techvisiondz.com.feature.jobs.presentation

import android.content.Intent
import android.net.Uri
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
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.JobApplication
import chatty.techvisiondz.com.core.model.JobListing
import chatty.techvisiondz.com.core.ui.Avatar
import chatty.techvisiondz.com.core.ui.EmptyState
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.InfoBanner
import chatty.techvisiondz.com.core.ui.LabeledCheckbox
import chatty.techvisiondz.com.core.ui.LoadingRow
import chatty.techvisiondz.com.core.ui.ReportDialog
import chatty.techvisiondz.com.core.ui.ScreenHeader
import chatty.techvisiondz.com.core.ui.ShareToChatDialog
import chatty.techvisiondz.com.core.util.formatRelative
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.launch
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

private val JobCategories = listOf(
    "Technology", "Engineering", "Sales & Marketing", "Customer Support",
    "Finance & Accounting", "Education", "Healthcare", "Construction & Trades",
    "Hospitality & Tourism", "Transport & Logistics", "Creative & Design", "Other",
)
private val EmploymentTypes = listOf(
    "full_time" to "Full time", "part_time" to "Part time", "contract" to "Contract",
    "temporary" to "Temporary", "internship" to "Internship", "volunteer" to "Volunteer", "other" to "Other",
)
private val JobStatuses = listOf("open", "closed", "filled", "expired")
private val ApplicationStatuses = listOf("reviewed", "shortlisted", "rejected", "hired")

@Composable
fun JobsRoute(
    viewerId: String,
    focusJobId: String? = null,
    onOpenProfile: (String) -> Unit = {},
    onOpenConversation: (String, String) -> Unit = { _, _ -> },
    onBack: (() -> Unit)? = null,
) {
    val repo = remember { ChattyRepository() }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current

    var jobs by remember { mutableStateOf<List<JobListing>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var notice by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }

    var query by remember { mutableStateOf("") }
    var category by remember { mutableStateOf("") }
    var country by remember { mutableStateOf("") }
    var employmentType by remember { mutableStateOf("") }
    var statusFilter by remember { mutableStateOf("") }

    var createOpen by remember { mutableStateOf(false) }
    var title by remember { mutableStateOf("") }
    var companyName by remember { mutableStateOf("") }
    var description by remember { mutableStateOf("") }
    var createCategory by remember { mutableStateOf(JobCategories.first()) }
    var createCountry by remember { mutableStateOf("") }
    var city by remember { mutableStateOf("") }
    var createType by remember { mutableStateOf("full_time") }
    var salaryMin by remember { mutableStateOf("") }
    var salaryMax by remember { mutableStateOf("") }
    var currency by remember { mutableStateOf("USD") }
    var requirements by remember { mutableStateOf("") }
    var contactEmail by remember { mutableStateOf("") }
    var contactPhone by remember { mutableStateOf("") }
    var applyUrl by remember { mutableStateOf("") }
    var instructions by remember { mutableStateOf("") }
    var allowChattyApply by remember { mutableStateOf(true) }
    var expiresAt by remember { mutableStateOf("") }

    var detail by remember { mutableStateOf<JobListing?>(null) }
    var editStatus by remember { mutableStateOf("open") }
    var applications by remember { mutableStateOf<List<JobApplication>>(emptyList()) }
    var applyOpen by remember { mutableStateOf(false) }
    var coverLetter by remember { mutableStateOf("") }
    var resumeUrl by remember { mutableStateOf("") }
    var reportFor by remember { mutableStateOf<JobListing?>(null) }
    var editOpen by remember { mutableStateOf(false) }
    var editTitle by remember { mutableStateOf("") }
    var editCompany by remember { mutableStateOf("") }
    var editDescription by remember { mutableStateOf("") }
    var editCategory by remember { mutableStateOf(JobCategories.first()) }
    var editSalaryMin by remember { mutableStateOf("") }
    var editSalaryMax by remember { mutableStateOf("") }
    var editCountry by remember { mutableStateOf("") }
    var editCity by remember { mutableStateOf("") }
    var shareFor by remember { mutableStateOf<JobListing?>(null) }

    fun load() {
        scope.launch {
            loading = true
            runCatching {
                repo.fetchJobs(
                    query = query.ifBlank { null },
                    category = category.ifBlank { null },
                    country = country.ifBlank { null },
                    employmentType = employmentType.ifBlank { null },
                    status = statusFilter.ifBlank { null },
                    limit = 40,
                )
            }.onSuccess { jobs = it; error = null }.onFailure { error = it.userMessage() }
            loading = false
        }
    }

    fun openDetail(job: JobListing) {
        detail = job
        editStatus = job.status
        applications = emptyList()
        scope.launch {
            runCatching { repo.fetchJob(job.id) }.onSuccess { fresh ->
                if (fresh != null) {
                    detail = fresh
                    editStatus = fresh.status
                }
            }
            if (job.employerId == viewerId) {
                runCatching { repo.listJobApplications(job.id) }.onSuccess { applications = it }
            }
        }
    }

    LaunchedEffect(viewerId) { load() }

    LaunchedEffect(focusJobId, viewerId) {
        if (!focusJobId.isNullOrBlank()) {
            runCatching { repo.fetchJob(focusJobId) }.onSuccess { job ->
                if (job != null) openDetail(job) else error = "Job is unavailable or was removed."
            }.onFailure { error = it.userMessage() }
        }
    }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "Jobs", onBack = onBack, actions = {
            TextButton(onClick = { createOpen = true }) { Text("Post") }
            TextButton(onClick = { load() }) { Text("Refresh") }
        })
        ErrorBanner(error)
        InfoBanner(notice)
        Card(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp)) {
            Column(Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                OutlinedTextField(value = query, onValueChange = { query = it }, label = { Text("Search jobs or companies") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                OutlinedTextField(value = country, onValueChange = { country = it.take(80) }, label = { Text("Country") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    OutlinedButton(onClick = { category = "" }) { Text(if (category.isBlank()) "All categories" else "All") }
                    JobCategories.forEach { item ->
                        OutlinedButton(onClick = { category = if (category == item) "" else item }) {
                            Text(if (category == item) "Selected: ${item.take(14)}" else item.take(16), style = MaterialTheme.typography.labelSmall)
                        }
                    }
                }
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    OutlinedButton(onClick = { employmentType = "" }) { Text(if (employmentType.isBlank()) "Any type" else "Any") }
                    EmploymentTypes.forEach { (value, label) ->
                        OutlinedButton(onClick = { employmentType = if (employmentType == value) "" else value }) {
                            Text(if (employmentType == value) "Selected: $label" else label, style = MaterialTheme.typography.labelSmall)
                        }
                    }
                }
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    OutlinedButton(onClick = { statusFilter = "" }) { Text(if (statusFilter.isBlank()) "Any status" else "Any") }
                    JobStatuses.forEach { item ->
                        OutlinedButton(onClick = { statusFilter = if (statusFilter == item) "" else item }) {
                            Text(if (statusFilter == item) "Selected: $item" else item, style = MaterialTheme.typography.labelSmall)
                        }
                    }
                }
                Button(onClick = { load() }, enabled = !loading) { Text(if (loading) "Searching..." else "Search") }
            }
        }
        if (loading && jobs.isEmpty()) LoadingRow("Loading jobs...")
        LazyColumn(Modifier.fillMaxSize()) {
            if (!loading && jobs.isEmpty()) item { EmptyState("No jobs found. Try adjusting filters or post the first job!") }
            items(jobs, key = { it.id }) { job ->
                Card(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp),
                    colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
                ) {
                    Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(job.title, fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.titleSmall)
                        Text(job.companyName, style = MaterialTheme.typography.bodyMedium)
                        Text(
                            "${job.category} - ${job.employmentType.replace('_', ' ')}" +
                                (job.country?.let { " - $it" } ?: "") +
                                (job.city?.let { ", $it" } ?: ""),
                            style = MaterialTheme.typography.labelSmall,
                        )
                        Text(formatSalary(job), style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.Medium)
                        Text(
                            "${job.employerDisplayName} - ${job.status.replace('_', ' ')} - ${formatRelative(job.createdAt)}",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        if (job.myApplicationStatus != null) {
                            Text("Your application: ${job.myApplicationStatus}", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.primary)
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            OutlinedButton(onClick = { openDetail(job) }) { Text("View details") }
                            if (job.employerId != viewerId) {
                                TextButton(onClick = {
                                    scope.launch {
                                        runCatching { repo.getOrCreateDirectConversation(job.employerId) }
                                            .onSuccess { conversationId ->
                                                detail = null
                                                onOpenConversation(conversationId, job.employerDisplayName)
                                            }
                                            .onFailure { error = it.userMessage() }
                                    }
                                }) { Text("Message employer") }
                            }
                        }
                    }
                }
            }
        }
    }

    if (createOpen) {
        AlertDialog(
            onDismissRequest = { if (!busy) createOpen = false },
            title = { Text("Post a job") },
            text = {
                Column(
                    modifier = Modifier.verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    OutlinedTextField(value = title, onValueChange = { title = it.take(150) }, label = { Text("Job title") }, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(value = companyName, onValueChange = { companyName = it.take(150) }, label = { Text("Company name") }, modifier = Modifier.fillMaxWidth())
                    Text("Category", style = MaterialTheme.typography.labelMedium)
                    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        JobCategories.forEach { item ->
                            OutlinedButton(onClick = { createCategory = item }) {
                                Text(if (createCategory == item) "Selected: ${item.take(14)}" else item.take(16), style = MaterialTheme.typography.labelSmall, maxLines = 1)
                            }
                        }
                    }
                    OutlinedTextField(value = description, onValueChange = { description = it.take(8000) }, label = { Text("Description") }, modifier = Modifier.fillMaxWidth(), maxLines = 4)
                    OutlinedTextField(value = createCountry, onValueChange = { createCountry = it.take(80) }, label = { Text("Country") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
                    OutlinedTextField(value = city, onValueChange = { city = it.take(100) }, label = { Text("City") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
                    Text("Employment type", style = MaterialTheme.typography.labelMedium)
                    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        EmploymentTypes.forEach { (value, label) ->
                            OutlinedButton(onClick = { createType = value }) {
                                Text(if (createType == value) "Selected: $label" else label, style = MaterialTheme.typography.labelSmall, maxLines = 1)
                            }
                        }
                    }
                    OutlinedTextField(value = salaryMin, onValueChange = { salaryMin = it.filter { c -> c.isDigit() || c == '.' } }, label = { Text("Salary min (optional)") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
                    OutlinedTextField(value = salaryMax, onValueChange = { salaryMax = it.filter { c -> c.isDigit() || c == '.' } }, label = { Text("Salary max (optional)") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
                    OutlinedTextField(value = currency, onValueChange = { currency = it.filter { c -> c.isLetter() }.uppercase().take(3) }, label = { Text("Currency (3 letters)") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
                    OutlinedTextField(value = requirements, onValueChange = { requirements = it.take(4000) }, label = { Text("Requirements (optional)") }, modifier = Modifier.fillMaxWidth(), maxLines = 3)
                    OutlinedTextField(value = contactEmail, onValueChange = { contactEmail = it.take(120) }, label = { Text("Contact email (optional)") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
                    OutlinedTextField(value = contactPhone, onValueChange = { contactPhone = it.take(30) }, label = { Text("Contact phone (optional)") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
                    OutlinedTextField(value = applyUrl, onValueChange = { applyUrl = it.take(500) }, label = { Text("External apply URL (optional)") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
                    OutlinedTextField(value = instructions, onValueChange = { instructions = it.take(4000) }, label = { Text("Application instructions (optional)") }, modifier = Modifier.fillMaxWidth(), maxLines = 3)
                    OutlinedTextField(value = expiresAt, onValueChange = { expiresAt = it.take(30) }, label = { Text("Expires at - YYYY-MM-DD (optional)") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
                    LabeledCheckbox("Accept applications through Chatty", allowChattyApply) { allowChattyApply = it }
                }
            },
            confirmButton = {
                Button(
                    enabled = !busy && title.isNotBlank() && companyName.isNotBlank() && description.isNotBlank() && currency.length == 3,
                    onClick = {
                        scope.launch {
                            busy = true
                            error = null
                            runCatching {
                                repo.createJob(
                                    employerId = viewerId,
                                    title = title,
                                    companyName = companyName,
                                    description = description,
                                    category = createCategory,
                                    country = createCountry.ifBlank { null },
                                    city = city.ifBlank { null },
                                    employmentType = createType,
                                    salaryMin = salaryMin.toDoubleOrNull(),
                                    salaryMax = salaryMax.toDoubleOrNull(),
                                    currency = currency,
                                    requirements = requirements.ifBlank { null },
                                    contactEmail = contactEmail.ifBlank { null },
                                    contactPhone = contactPhone.ifBlank { null },
                                    applyUrl = applyUrl.ifBlank { null },
                                    applicationInstructions = instructions.ifBlank { null },
                                    allowChattyApply = allowChattyApply,
                                    expiresAt = expiresAt.ifBlank { null },
                                )
                            }.onSuccess {
                                createOpen = false
                                title = ""; companyName = ""; description = ""; createCountry = ""; city = ""
                                salaryMin = ""; salaryMax = ""; currency = "USD"; requirements = ""
                                contactEmail = ""; contactPhone = ""; applyUrl = ""; instructions = ""; expiresAt = ""
                                notice = "Job posted."
                                load()
                            }.onFailure { error = it.userMessage() }
                            busy = false
                        }
                    },
                ) { Text(if (busy) "Posting..." else "Publish job") }
            },
            dismissButton = { TextButton(onClick = { createOpen = false }, enabled = !busy) { Text("Cancel") } },
        )
    }

    detail?.let { job ->
        AlertDialog(
            onDismissRequest = { detail = null; applyOpen = false },
            title = { Text(job.title) },
            text = {
                Column(
                    modifier = Modifier.verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(job.companyName, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
                    Text(
                        "${job.category} - ${job.employmentType.replace('_', ' ')}" +
                            (job.country?.let { " - $it" } ?: "") +
                            (job.city?.let { ", $it" } ?: ""),
                        style = MaterialTheme.typography.labelSmall,
                    )
                    Text(formatSalary(job), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
                    Text(job.description, style = MaterialTheme.typography.bodySmall)
                    job.requirements?.takeIf { it.isNotBlank() }?.let {
                        Text("Requirements", style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold)
                        Text(it, style = MaterialTheme.typography.bodySmall)
                    }
                    job.applicationInstructions?.takeIf { it.isNotBlank() }?.let {
                        Text("Application instructions", style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold)
                        Text(it, style = MaterialTheme.typography.bodySmall)
                    }
                    Text("Status: ${job.status.replace('_', ' ')}", style = MaterialTheme.typography.bodySmall)
                    job.expiresAt?.let { Text("Expires: ${it.take(10)}", style = MaterialTheme.typography.bodySmall) }
                    job.contactEmail?.takeIf { it.isNotBlank() }?.let { Text("Email: $it", style = MaterialTheme.typography.bodySmall) }
                    job.contactPhone?.takeIf { it.isNotBlank() }?.let { Text("Phone: $it", style = MaterialTheme.typography.bodySmall) }
                    job.applyUrl?.takeIf { it.isNotBlank() }?.let { url ->
                        TextButton(onClick = {
                            runCatching {
                                context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                            }
                        }) { Text("Open apply link: ${url.take(40)}") }
                    }
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Avatar(job.employerDisplayName, job.employerAvatarUrl, size = 32.dp)
                        TextButton(onClick = { detail = null; onOpenProfile(job.employerId) }) {
                            Text(job.employerDisplayName + if (job.employerVerified) " (verified)" else "")
                        }
                    }
                    if (job.employerId != viewerId) {
                        if (job.myApplicationId != null) {
                            Text("Application status: ${job.myApplicationStatus ?: "submitted"}", style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold)
                            if (job.myApplicationStatus != "withdrawn") {
                                OutlinedButton(enabled = !busy, onClick = {
                                    scope.launch {
                                        busy = true
                                        runCatching { repo.withdrawJobApplication(job.myApplicationId) }
                                            .onSuccess {
                                                notice = "Application withdrawn."
                                                repo.fetchJob(job.id)?.let { detail = it }
                                            }
                                            .onFailure { error = it.userMessage() }
                                        busy = false
                                    }
                                }) { Text("Withdraw application") }
                            }
                        } else if (job.allowChattyApply && job.status == "open") {
                            Button(onClick = { applyOpen = true }) { Text("Apply on Chatty") }
                        }
                    }
                    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        if (job.employerId != viewerId) {
                            OutlinedButton(onClick = {
                                scope.launch {
                                    runCatching { repo.getOrCreateDirectConversation(job.employerId) }
                                        .onSuccess { conversationId ->
                                            detail = null
                                            onOpenConversation(conversationId, job.employerDisplayName)
                                        }
                                        .onFailure { error = it.userMessage() }
                                }
                            }) { Text("Message employer") }
                            OutlinedButton(onClick = { reportFor = job }) { Text("Report") }
                        }
                        OutlinedButton(onClick = { shareFor = job }) { Text("Share to chat") }
                    }
                    if (job.employerId == viewerId) {
                        Text("Manage job", style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold)
                        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                            JobStatuses.filter { it != "expired" }.forEach { item ->
                                OutlinedButton(onClick = { editStatus = item }) {
                                    Text(if (editStatus == item) "Selected: $item" else item, style = MaterialTheme.typography.labelSmall)
                                }
                            }
                        }
                        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            OutlinedButton(enabled = !busy, onClick = {
                                editTitle = job.title
                                editCompany = job.companyName
                                editDescription = job.description
                                editCategory = job.category.takeIf { it in JobCategories } ?: JobCategories.first()
                                editSalaryMin = job.salaryMin?.toString().orEmpty()
                                editSalaryMax = job.salaryMax?.toString().orEmpty()
                                editCountry = job.country.orEmpty()
                                editCity = job.city.orEmpty()
                                editOpen = true
                            }) { Text("Edit job") }
                            OutlinedButton(enabled = !busy, onClick = {
                                scope.launch {
                                    busy = true
                                    runCatching { repo.updateJob(job.id, buildJsonObject { put("status", editStatus) }) }
                                        .onSuccess {
                                            notice = "Job status updated."
                                            detail = job.copy(status = editStatus)
                                            load()
                                        }.onFailure { error = it.userMessage() }
                                    busy = false
                                }
                            }) { Text("Update status") }
                            OutlinedButton(enabled = !busy, onClick = {
                                scope.launch {
                                    busy = true
                                    runCatching { repo.deleteJob(job.id) }
                                        .onSuccess {
                                            detail = null
                                            notice = "Job deleted."
                                            load()
                                        }.onFailure { error = it.userMessage() }
                                    busy = false
                                }
                            }) { Text("Delete job") }
                        }
                        Text("Applications (${applications.size})", style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold)
                        if (applications.isEmpty()) Text("No applications yet.", style = MaterialTheme.typography.bodySmall)
                        applications.forEach { application ->
                            Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant)) {
                                Column(Modifier.fillMaxWidth().padding(8.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                        Avatar(application.displayName, application.avatarUrl, size = 28.dp)
                                        Column(Modifier.weight(1f)) {
                                            Text(application.displayName, fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.bodySmall)
                                            Text("@${application.username} - ${formatRelative(application.createdAt)}", style = MaterialTheme.typography.labelSmall)
                                        }
                                        Text(application.status, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.primary)
                                    }
                                    application.coverLetter?.takeIf { it.isNotBlank() }?.let { Text(it, style = MaterialTheme.typography.bodySmall) }
                                    application.resumeUrl?.takeIf { it.isNotBlank() }?.let { url ->
                                        TextButton(onClick = {
                                            runCatching {
                                                context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                                            }
                                        }) { Text("View resume") }
                                    }
                                    if (application.status != "withdrawn") {
                                        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                                            ApplicationStatuses.forEach { next ->
                                                OutlinedButton(
                                                    enabled = !busy && application.status != next,
                                                    onClick = {
                                                        scope.launch {
                                                            busy = true
                                                            runCatching { repo.updateJobApplicationStatus(application.id, next) }
                                                                .onSuccess {
                                                                    notice = "Application status updated."
                                                                    applications = repo.listJobApplications(job.id)
                                                                }.onFailure { error = it.userMessage() }
                                                            busy = false
                                                        }
                                                    },
                                                ) { Text(next, style = MaterialTheme.typography.labelSmall) }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            },
            confirmButton = { TextButton(onClick = { detail = null; applyOpen = false }) { Text("Close") } },
        )
    }

    val editingJob = detail
    if (editOpen && editingJob != null) {
        AlertDialog(
            onDismissRequest = { editOpen = false },
            title = { Text("Edit job") },
            text = {
                Column(
                    modifier = Modifier.verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    OutlinedTextField(value = editTitle, onValueChange = { editTitle = it }, label = { Text("Job title") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(value = editCompany, onValueChange = { editCompany = it }, label = { Text("Company name") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(value = editDescription, onValueChange = { editDescription = it }, label = { Text("Description") }, modifier = Modifier.fillMaxWidth())
                    Text("Category", style = MaterialTheme.typography.labelMedium)
                    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        JobCategories.forEach { item ->
                            OutlinedButton(onClick = { editCategory = item }) {
                                Text(if (editCategory == item) "● $item" else item, style = MaterialTheme.typography.labelSmall, maxLines = 1, softWrap = false)
                            }
                        }
                    }
                    OutlinedTextField(value = editSalaryMin, onValueChange = { editSalaryMin = it }, label = { Text("Salary min") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(value = editSalaryMax, onValueChange = { editSalaryMax = it }, label = { Text("Salary max") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(value = editCountry, onValueChange = { editCountry = it }, label = { Text("Country") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(value = editCity, onValueChange = { editCity = it }, label = { Text("City") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                }
            },
            confirmButton = {
                Button(enabled = !busy, onClick = {
                    if (editTitle.isBlank() || editCompany.isBlank() || editDescription.isBlank()) {
                        error = "Enter a title, company name and description."
                        return@Button
                    }
                    val minSalary = editSalaryMin.toDoubleOrNull()
                    val maxSalary = editSalaryMax.toDoubleOrNull()
                    if (minSalary != null && maxSalary != null && maxSalary < minSalary) {
                        error = "Maximum salary must be at least the minimum salary."
                        return@Button
                    }
                    scope.launch {
                        busy = true
                        runCatching {
                            repo.updateJob(
                                editingJob.id,
                                buildJsonObject {
                                    put("title", editTitle.trim())
                                    put("company_name", editCompany.trim())
                                    put("description", editDescription.trim())
                                    put("category", editCategory)
                                    if (minSalary != null) put("salary_min", minSalary)
                                    if (maxSalary != null) put("salary_max", maxSalary)
                                    if (editCountry.isNotBlank()) put("country", editCountry.trim())
                                    if (editCity.isNotBlank()) put("city", editCity.trim())
                                },
                            )
                        }.onSuccess {
                            editOpen = false
                            notice = "Job updated."
                            detail = editingJob.copy(
                                title = editTitle.trim(),
                                companyName = editCompany.trim(),
                                description = editDescription.trim(),
                                category = editCategory,
                                salaryMin = minSalary,
                                salaryMax = maxSalary,
                                country = editCountry.trim().ifBlank { null },
                                city = editCity.trim().ifBlank { null },
                            )
                            load()
                        }.onFailure { error = it.userMessage() }
                        busy = false
                    }
                }) { Text("Save changes") }
            },
            dismissButton = { TextButton(onClick = { editOpen = false }) { Text("Cancel") } },
        )
    }

    if (applyOpen && detail != null) {
        val job = detail!!
        AlertDialog(
            onDismissRequest = { if (!busy) applyOpen = false },
            title = { Text("Apply to ${job.title}") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(value = coverLetter, onValueChange = { coverLetter = it.take(5000) }, label = { Text("Cover letter (optional)") }, modifier = Modifier.fillMaxWidth(), maxLines = 5)
                    OutlinedTextField(value = resumeUrl, onValueChange = { resumeUrl = it.take(500) }, label = { Text("Resume URL (optional)") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
                }
            },
            confirmButton = {
                Button(enabled = !busy, onClick = {
                    scope.launch {
                        busy = true
                        error = null
                        runCatching { repo.applyToJob(job.id, coverLetter.ifBlank { null }, resumeUrl.ifBlank { null }) }
                            .onSuccess {
                                applyOpen = false
                                coverLetter = ""
                                resumeUrl = ""
                                notice = "Application submitted."
                                repo.fetchJob(job.id)?.let { detail = it } ?: load()
                            }.onFailure { error = it.userMessage() }
                        busy = false
                    }
                }) { Text(if (busy) "Submitting..." else "Submit application") }
            },
            dismissButton = { TextButton(onClick = { applyOpen = false }, enabled = !busy) { Text("Cancel") } },
        )
    }

    shareFor?.let { job ->
        ShareToChatDialog(
            viewerId = viewerId,
            sharedType = "job",
            sharedId = job.id,
            onDismiss = { shareFor = null },
            onShared = { title -> notice = "Shared job to $title." },
        )
    }

    reportFor?.let { job ->
        ReportDialog(
            targetLabel = "job",
            onDismiss = { reportFor = null },
            onSubmit = { reason, details ->
                scope.launch {
                    runCatching { repo.reportContent("job", job.id, reason, details.ifBlank { null }) }
                        .onSuccess { notice = "Report submitted." }
                        .onFailure { error = it.userMessage() }
                }
                reportFor = null
            },
        )
    }
}

private fun formatSalary(job: JobListing): String {
    if (job.salaryMin == null && job.salaryMax == null) return "Salary not specified"
    val cur = job.currency ?: "USD"
    val min = job.salaryMin?.let { if (it % 1.0 == 0.0) it.toLong().toString() else String.format("%.2f", it) } ?: "?"
    val max = job.salaryMax?.let { if (it % 1.0 == 0.0) it.toLong().toString() else String.format("%.2f", it) } ?: "?"
    return "$cur $min - $max"
}
